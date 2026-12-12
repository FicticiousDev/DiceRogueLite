class_name FaceUpgradeScreen
extends CanvasLayer

## Face upgrades, spent by the player: every die in a row, each with a button per face. Clicking a face adds one to its
## number (DieType.upgrade_options); where the face could take an effect instead, a popup lets the player swap that pick
## for one. Faces picked this time are bordered, and the dice, their names and rarities update as they go. UNDO takes
## back the last pick (only shown with more than one upgrade to spend), RESET all of them, and COMPLETE - once every
## upgrade is spent, or nothing can take more - applies them. Each has a shortcut (menu_undo, menu_reset, menu_complete).
## Every die can be dragged to turn it or clicked for all six faces. Runs while the game is paused (chests pause it).
## Use: await screen.present("Level clear reward", 2) - upgrades dice in the run's pool, true if any were upgraded.
## [method choose] only picks, for other dice: Vector3i(die index, face, Symbol.Type) per upgrade.
## [method spend_permanent] spends a character's unspent permanent upgrades on their own die.
## Either can limit the effects on offer (a run's free starting upgrades: CharacterData.starting_effects); one more of a
## face's number is always allowed.

signal _finished

const TITLE_COLOR: Color = Color(1.0, 0.82, 0.35)
const HIGHLIGHT: Color = Color(1.0, 0.82, 0.35)
const DONE_COLOR: Color = Color(0.55, 0.9, 0.5)
const DIM_TEXT: Color = Color(0.7, 0.7, 0.75)
const DIE_VIEW: float = 110.0
const COLUMN_WIDTH: float = 140.0
const FACE_BUTTON: float = 62.0
## Width of the frame around the focused face
const FOCUS_WIDTH: int = 4
const OPTION_ICON: float = 44.0
const PIP_SIZE: float = 18.0
const SCREEN_MARGIN: float = 40.0
## Room kept clear for the buttons along the bottom
const BOTTOM_ROOM: float = 110.0
## What adding one to a face's number adds (never limited by the effects on offer)
const VALUE_SYMBOLS: Array[Symbol.Type] = DieFace.COUNTED

var _content: VBoxContainer
var _counter: Label
var _pips: HBoxContainer
var _complete_button: Button
var _reset_button: Button
var _undo_button: Button
## Shortcut action -> its button
var _shortcuts: Dictionary[StringName, Button] = {}
var _popup_layer: Control
var _popup_panel: PanelContainer
var _popup_box: VBoxContainer

var _types: Array[DieType] = []
var _count: int = 1
## Symbol.Types that may be added; empty for any
var _effects: Array[int] = []
## In order: Vector3i(die index, face index, Symbol.Type)
var _picks: Array[Vector3i] = []
var _views: Array[DieView] = []
var _names: Array[Label] = []
var _column_styles: Array[StyleBoxFlat] = []
## Per die, its six face buttons. They are never disabled (so arrow keys and the gamepad can step through all of
## them); a face that can't take an upgrade is dimmed and ignores presses
var _face_buttons: Array[Array] = []
## The face button focused last, to go back to from the buttons along the bottom
var _last_face: Button
## Rarity each die is shown in, to spot changes
var _rarities: Array[int] = []


func _ready() -> void:
	UITheme.watch(self)
	layer = 52
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.04, 0.9)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.offset_bottom = -BOTTOM_ROOM * 0.5
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 12)
	center.add_child(_content)
	_build_buttons()
	_build_popup()
	InputMode.register_menu(self, _entry, Callable(), _navigate)
	InputMode.register_menu(_popup_layer, _popup_entry, _close_popup)


## Face upgrades for dice in the run's pool: [count] of them, from [source], offering only [effects] if any are given.
## Returns true if any were applied (false only if no face could take one).
func present(source: String, count: int = 1, effects: Array[int] = []) -> bool:
	var run := SaveManager.run_data
	var picks := await choose(run.pool_types(), tr("UPGRADE_TITLE"), source, count, effects)
	for pick in picks:
		run.upgrade_die(pick.x, pick.y, pick.z as Symbol.Type)
	return not picks.is_empty()


## Lets the player spend [character]'s unspent permanent upgrades (ProgressionData.unspent_permanent_upgrades) on
## their own die. True if any were spent; the caller saves.
func spend_permanent(character: CharacterData) -> bool:
	var progression := SaveManager.progression_data
	var count := progression.unspent_permanent_upgrades(character.id)
	var own := character.own_dice()
	if count <= 0 or own.is_empty():
		return false
	var types: Array[DieType] = []
	for i in own:
		types.append(character.starting_die(i, progression))
	var source := tr("UPGRADE_PERMANENT_SOURCE") % [character.display_name, count]
	var picks := await choose(types, tr("UPGRADE_PERMANENT_TITLE"), source, count)
	# Picks name dice by their place in [types]: back to starting dice indices
	for pick in picks:
		progression.add_permanent_upgrade(character.id, own[pick.x], pick.y, pick.z as Symbol.Type)
	return not picks.is_empty()


## True if some face of [type] can take an upgrade (offering only [effects], if any are given).
static func can_upgrade(type: DieType, effects: Array[int] = []) -> bool:
	for i in type.faces.size():
		if not upgrade_choices(type, i, effects).is_empty():
			return true
	return false


## Upgrades face [face] of [type] could take (DieType.upgrade_options): one more of its number first, then its
## effects - only [effects] if any are given.
static func upgrade_choices(type: DieType, face: int, effects: Array[int] = []) -> Array[Symbol.Type]:
	var result: Array[Symbol.Type] = []
	for symbol in type.upgrade_options(face):
		if symbol in VALUE_SYMBOLS or effects.is_empty() or int(symbol) in effects:
			result.append(symbol)
	return result


## Localised name of [symbol] as upgrade options show it ("Crit").
static func symbol_name(symbol: Symbol.Type) -> String:
	return TranslationServer.translate(HelpText.SYMBOL_NAMES[symbol]).strip_edges().trim_suffix("+").strip_edges()


## Lets the player spend [count] upgrades on [types], offering only [effects] if any are given. Returns the picks in
## order, Vector3i(index in [types], face index, Symbol.Type) - each on the die as the earlier ones left it. Empty
## (without showing anything) if no face can take an upgrade.
func choose(types: Array[DieType], title: String, source: String, count: int = 1, effects: Array[int] = []) -> Array[Vector3i]:
	_types = types
	_count = maxi(count, 1)
	_effects = effects
	_picks.clear()
	var result: Array[Vector3i] = []
	if not _can_upgrade_any():
		return result
	_build_content(title, source)
	_undo_button.visible = _count > 1
	_refresh(range(_types.size()))

	visible = true
	_content.scale = Vector2.ONE
	_content.modulate.a = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	# Scaled down about its centre if it doesn't fit
	var screen := _content.get_viewport_rect().size
	var fit := minf(1.0, minf((screen.y - 2.0 * SCREEN_MARGIN - BOTTOM_ROOM) / _content.size.y,
		(screen.x - 2.0 * SCREEN_MARGIN) / _content.size.x))
	_content.pivot_offset = _content.size / 2.0
	_content.scale = Vector2.ONE * fit * 0.8
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_content, "modulate:a", 1.0, Anim.t(0.2))
	tween.tween_property(_content, "scale", Vector2.ONE * fit, Anim.t(0.45)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var title_label: Label = _content.get_child(0)
	title_label.pivot_offset = title_label.size / 2.0
	title_label.scale = Vector2.ONE * 0.3
	create_tween().tween_property(title_label, "scale", Vector2.ONE, Anim.t(0.6)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var spins := create_tween()
	for view in _views:
		spins.tween_callback(view.spin_in)
		spins.tween_interval(Anim.t(0.04))

	await _finished
	_close_popup()
	var out := create_tween().set_parallel(true)
	out.tween_property(_content, "modulate:a", 0.0, Anim.t(0.2))
	out.tween_property(_content, "scale", Vector2.ONE * fit * 0.85, Anim.t(0.2)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await out.finished
	visible = false
	for child in _content.get_children():
		child.queue_free()
	_views.clear()
	_names.clear()
	_column_styles.clear()
	_face_buttons.clear()
	result.assign(_picks)
	return result


# ===========================================================================================================================================
# Picking
# ===========================================================================================================================================


func _on_face_pressed(die: int, face: int) -> void:
	if _remaining() == 0:
		return
	var options := upgrade_choices(_current(die), face, _effects)
	if options.is_empty():
		return
	_picks.append(Vector3i(die, face, options[0]))
	_refresh([die], face)
	if options.size() > 1:
		_open_popup(die, face)
	elif InputMode.is_gamepad() and _done():
		_complete_button.grab_focus()


## Swaps the last pick's symbol for [symbol] (from the popup).
func _swap_pick(symbol: Symbol.Type) -> void:
	var last := _picks[-1]
	_picks[-1] = Vector3i(last.x, last.y, symbol)
	_close_popup()
	_refresh([last.x], last.y)
	if InputMode.is_gamepad() and _done():
		_complete_button.grab_focus()


func _undo() -> void:
	if _picks.is_empty():
		return
	var last: Vector3i = _picks.pop_back()
	_refresh([last.x], last.y)


func _reset() -> void:
	var changed: Array = []
	for pick in _picks:
		if not (pick.x in changed):
			changed.append(pick.x)
	_picks.clear()
	_refresh(changed)


func _complete() -> void:
	if _done():
		_finished.emit()


## Die [die] with this screen's picks on it.
func _current(die: int) -> DieType:
	var applied: Array = []
	for pick in _picks:
		if pick.x == die:
			applied.append(Vector2i(pick.y, pick.z))
	return _types[die].with_upgrades(applied)


func _picked(die: int, face: int) -> bool:
	for pick in _picks:
		if pick.x == die and pick.y == face:
			return true
	return false


func _remaining() -> int:
	return _count - _picks.size()


func _can_upgrade_any() -> bool:
	for i in _types.size():
		if can_upgrade(_current(i), _effects):
			return true
	return false


## Every upgrade spent, or nothing left that could take one.
func _done() -> bool:
	return _remaining() == 0 or not _can_upgrade_any()


func _is_inspecting() -> bool:
	for child in get_tree().root.get_children():
		if child is DieInspector:
			return true
	return false


func _input(event: InputEvent) -> void:
	if not visible or _is_inspecting() or get_viewport().gui_get_focus_owner() is LineEdit:
		return
	for action in _shortcuts:
		if event.is_action_pressed(action):
			get_viewport().set_input_as_handled()
			var button := _shortcuts[action]
			if button.visible and not button.disabled:
				_close_popup()
				button.pressed.emit()
			return


## Gamepad focus on opening: the first face that can take an upgrade.
func _entry() -> Control:
	if _done():
		return _complete_button
	for die in _face_buttons.size():
		var type := _current(die)
		for face in type.faces.size():
			if not upgrade_choices(type, face, _effects).is_empty():
				return _face_buttons[die][face]
	return null


## Arrow keys and the gamepad step through the face buttons (never the dice models above them) as one grid - two columns
## per die, three rows - with the buttons along the bottom below it. Left and right wrap along a row; down from the bottom row goes to COMPLETE (or the nearest
## button that can be pressed), up from the buttons back to the face last focused.
func _navigate(direction: Vector2) -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	var bottom := _bottom_buttons()
	if focus in bottom:
		var index := bottom.find(focus)
		if direction.x != 0.0:
			bottom[wrapi(index + int(direction.x), 0, bottom.size())].grab_focus()
		elif direction.y < 0.0:
			(_last_face if is_instance_valid(_last_face) else _entry()).grab_focus()
		return true
	for die in _face_buttons.size():
		var face: int = _face_buttons[die].find(focus)
		if face == -1:
			continue
		var columns := _face_buttons.size() * 2
		var column := die * 2 + face % 2
		var row := int(face / 2.0)
		if direction.x != 0.0:
			column = wrapi(column + int(direction.x), 0, columns)
		elif direction.y > 0.0 and row == 2:
			if not bottom.is_empty():
				(_complete_button if _complete_button in bottom else bottom[-1]).grab_focus()
			return true
		else:
			row = clampi(row + int(direction.y), 0, 2)
		_face_buttons[int(column / 2.0)][row * 2 + column % 2].grab_focus()
		return true
	return false


## The buttons along the bottom that can take focus, left to right.
func _bottom_buttons() -> Array[Button]:
	var result: Array[Button] = []
	for button in [_undo_button, _reset_button, _complete_button]:
		if button.visible and not button.disabled:
			result.append(button)
	return result


# ===========================================================================================================================================
# Refreshing
# ===========================================================================================================================================


## Redraws dice [changed] (turning the die to [shown_face], if given, on the last of them) and every face button, the
## counter and the buttons.
func _refresh(changed: Array, shown_face: int = -1) -> void:
	for die in changed:
		_refresh_die(die, shown_face)
	for die in _types.size():
		var type := _current(die)
		for face in type.faces.size():
			_refresh_face(die, face, type)
	_refresh_counter()
	_reset_button.disabled = _picks.is_empty()
	_undo_button.disabled = _picks.is_empty()
	_complete_button.disabled = not _done()
	for button in [_reset_button, _undo_button, _complete_button]:
		button.modulate.a = 0.45 if button.disabled else 1.0


func _refresh_die(die: int, shown_face: int) -> void:
	var type := _current(die)
	var view := _views[die]
	if view.die_type != type:
		view.set_type(type)
	Tooltip.set_info(view, HelpText.die_title(type), HelpText.die_rows(type))
	var color := Rarity.COLORS[type.rarity]
	_names[die].text = type.display_name
	_names[die].add_theme_color_override("font_color", color.lightened(0.2))
	_column_styles[die].border_color = color
	if shown_face >= 0 and view.die:
		view.show_face(shown_face)
		_pop(_face_buttons[die][shown_face])
	if type.rarity != _rarities[die]:
		_rarity_changed(die, _rarities[die] as Rarity.Tier, type.rarity)
		_rarities[die] = type.rarity


func _refresh_face(die: int, face: int, type: DieType) -> void:
	var button: Button = _face_buttons[die][face]
	var shown := type.faces[face]
	button.icon = DieFaceTextures.get_textures(shown)[0]
	Tooltip.set_info(button, HelpText.face_summary(shown), HelpText.face_rows(shown))
	var available := _remaining() > 0 and not upgrade_choices(type, face, _effects).is_empty()
	var picked := _picked(die, face)
	button.modulate.a = 1.0 if available or picked else 0.35
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
	_set_face_style(button, picked, available)


func _refresh_counter() -> void:
	var remaining := _remaining()
	var color := HIGHLIGHT if remaining > 0 else DONE_COLOR
	var text := tr("UPGRADE_REMAINING") % [remaining, _count]
	if _counter.text != text and _counter.text != "":
		_pop(_counter)
	_counter.text = text
	_counter.add_theme_color_override("font_color", color)
	for i in _pips.get_child_count():
		var pip: Panel = _pips.get_child(i)
		var style: StyleBoxFlat = pip.get_theme_stylebox("panel")
		# Spent upgrades fill from the left
		var spent := i < _picks.size()
		style.bg_color = Color(color, 0.15) if spent else color
		style.border_color = color


## The die's rarity changed: "Common → Uncommon" floats up from it.
func _rarity_changed(die: int, before: Rarity.Tier, after: Rarity.Tier) -> void:
	var view := _views[die]
	var label := _label(tr("UPGRADE_RARITY_UP") % [Rarity.display_name(before), Rarity.display_name(after)], 22,
		Rarity.COLORS[after].lightened(0.25))
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 10
	view.add_child(label)
	label.size = Vector2(COLUMN_WIDTH * 1.6, 30)
	label.position = Vector2((view.size.x - label.size.x) / 2.0, 0.0)
	var tween := label.create_tween().set_parallel(true)
	tween.tween_property(label, "position:y", -36.0, Anim.t(0.9)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, Anim.t(0.4)).set_delay(Anim.t(0.9))
	tween.chain().tween_callback(label.queue_free)


# ===========================================================================================================================================
# Effect popup
# ===========================================================================================================================================


## Under the face just picked: everything it could have taken, the pick marked. Choosing one swaps the pick for it.
func _open_popup(die: int, face: int) -> void:
	var last: Vector3i = _picks.pop_back()
	var before := _current(die)
	_picks.append(last)
	for child in _popup_box.get_children():
		_popup_box.remove_child(child)
		child.queue_free()
	_popup_box.add_child(_label(tr("UPGRADE_POPUP_TITLE"), 24, DIM_TEXT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_popup_box.add_child(row)
	var base := before.faces[face]
	for symbol in upgrade_choices(before, face, _effects):
		var option := Button.new()
		option.text = _option_text(base, symbol)
		option.icon = DieFaceTextures.get_textures(base.upgraded(symbol))[0]
		option.expand_icon = true
		option.add_theme_constant_override("icon_max_width", int(OPTION_ICON))
		option.add_theme_font_size_override("font_size", 24)
		option.custom_minimum_size = Vector2(0, OPTION_ICON + 12)
		option.pressed.connect(_swap_pick.bind(symbol))
		_set_marked(option, symbol == last.z)
		row.add_child(option)

	var button: Button = _face_buttons[die][face]
	_popup_panel.modulate.a = 0.0
	_popup_layer.visible = true
	await get_tree().process_frame
	if not _popup_layer.visible:
		return
	_popup_panel.reset_size()
	# The content may be scaled to fit, so the button's corners come from its transform
	var xform := button.get_global_transform()
	var top := xform.origin
	var bottom := xform * button.size
	var screen := _popup_layer.get_viewport_rect().size
	var at := Vector2((top.x + bottom.x - _popup_panel.size.x) / 2.0, bottom.y + 8.0)
	if at.y + _popup_panel.size.y > screen.y - SCREEN_MARGIN:
		at.y = top.y - 8.0 - _popup_panel.size.y
	at.x = clampf(at.x, SCREEN_MARGIN, screen.x - SCREEN_MARGIN - _popup_panel.size.x)
	_popup_panel.position = at
	_popup_panel.pivot_offset = Vector2(_popup_panel.size.x / 2.0, 0.0)
	_popup_panel.scale = Vector2.ONE * 0.85
	var tween := _popup_panel.create_tween().set_parallel(true)
	tween.tween_property(_popup_panel, "modulate:a", 1.0, Anim.t(0.12))
	tween.tween_property(_popup_panel, "scale", Vector2.ONE, Anim.t(0.25)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _close_popup() -> void:
	if _popup_layer and _popup_layer.visible:
		_popup_layer.visible = false


## Gamepad focus in the popup: the option picked now.
func _popup_entry() -> Control:
	for row in _popup_box.get_children():
		if row is HBoxContainer:
			for option: Button in row.get_children():
				if option.has_theme_stylebox_override("normal"):
					return option
	return null


## "+1 Attack" for more of a symbol the face has, "Add Crit" for a new effect.
func _option_text(face: DieFace, symbol: Symbol.Type) -> String:
	return tr("UPGRADE_OPTION_MORE" if face.has(symbol) else "UPGRADE_OPTION_ADD") % symbol_name(symbol)


# ===========================================================================================================================================
# Building
# ===========================================================================================================================================


func _build_content(title: String, source: String) -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_views.clear()
	_names.clear()
	_column_styles.clear()
	_face_buttons.clear()
	_rarities.clear()
	_last_face = null

	_content.add_child(_label(title, 72, TITLE_COLOR))
	_content.add_child(_label(source, 28, DIM_TEXT))
	var instructions := _label(_instructions(), 26, Color.WHITE)
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instructions.custom_minimum_size.x = 900.0
	instructions.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_content.add_child(instructions)

	var counter_row := _row(14)
	_counter = _label("", 32, HIGHLIGHT)
	counter_row.add_child(_counter)
	_pips = _row(6)
	for i in _count:
		_pips.add_child(_pip())
	counter_row.add_child(_pips)
	_content.add_child(counter_row)
	_content.add_child(_gap(8.0))

	var dice := _row(16)
	dice.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in _types.size():
		dice.add_child(_column(i))
	_content.add_child(dice)


func _instructions() -> String:
	if _effects.is_empty():
		return tr("UPGRADE_INSTRUCTIONS") % DieFace.MAX_SYMBOLS
	var names: PackedStringArray = []
	for effect in _effects:
		names.append(symbol_name(effect as Symbol.Type))
	return tr("UPGRADE_INSTRUCTIONS_EFFECTS") % [", ".join(names), DieFace.MAX_SYMBOLS]


## A die: its model, its name in its rarity colour and its six faces as buttons.
func _column(die: int) -> PanelContainer:
	var type := _types[die]
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.14)
	style.border_color = Rarity.COLORS[type.rarity]
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	_column_styles.append(style)
	_rarities.append(type.rarity)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	var view := DieView.create(type, DIE_VIEW)
	view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Navigation is for the faces below; the die only turns to show the focused one
	view.focus_mode = Control.FOCUS_NONE
	Tooltip.set_info(view, HelpText.die_title(type), HelpText.die_rows(type))
	box.add_child(view)
	_views.append(view)
	var name_label := Label.new()
	name_label.text = type.display_name
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.fit_label(name_label, 22)
	name_label.add_theme_color_override("font_color", Rarity.COLORS[type.rarity].lightened(0.2))
	name_label.custom_minimum_size.x = COLUMN_WIDTH
	box.add_child(name_label)
	_names.append(name_label)

	var faces := GridContainer.new()
	faces.columns = 2
	faces.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	faces.add_theme_constant_override("h_separation", 8)
	faces.add_theme_constant_override("v_separation", 8)
	var buttons: Array[Button] = []
	for face in type.faces.size():
		var button := Button.new()
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size = Vector2.ONE * FACE_BUTTON
		button.pressed.connect(_on_face_pressed.bind(die, face))
		# Turns the die to the face under the mouse or gamepad focus
		button.mouse_entered.connect(_show_face.bind(die, face))
		button.focus_entered.connect(_show_face.bind(die, face))
		button.focus_entered.connect(func(): _last_face = button)
		faces.add_child(button)
		buttons.append(button)
	box.add_child(faces)
	_face_buttons.append(buttons)
	return panel


func _show_face(die: int, face: int) -> void:
	if die < _views.size() and _views[die].die:
		_views[die].show_face(face)


## COMPLETE, RESET and UNDO in the bottom right, and the usual prompts in the bottom left. Built once.
func _build_buttons() -> void:
	var prompts := ButtonPrompt.bar(ButtonPrompt.standard("PROMPT_SELECT", ""))
	_anchor_bottom(prompts, 0.0)
	add_child(prompts)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_undo_button = _action_button("BTN_UNDO", &"menu_undo", _undo)
	_reset_button = _action_button("BTN_RESET", &"menu_reset", _reset)
	_complete_button = _action_button("BTN_COMPLETE", &"menu_complete", _complete)
	for button in [_undo_button, _reset_button, _complete_button]:
		row.add_child(button)
	_anchor_bottom(row, 1.0)
	add_child(row)
	_shortcuts[&"menu_undo"] = _undo_button
	_shortcuts[&"menu_reset"] = _reset_button
	_shortcuts[&"menu_complete"] = _complete_button


## Anchors [control] to the bottom left ([side] 0) or bottom right ([side] 1), growing inwards.
func _anchor_bottom(control: Control, side: float) -> void:
	control.anchor_left = side
	control.anchor_right = side
	control.anchor_top = 1.0
	control.anchor_bottom = 1.0
	var margin := SCREEN_MARGIN if side == 0.0 else -SCREEN_MARGIN
	control.offset_left = margin
	control.offset_right = margin
	control.offset_top = -SCREEN_MARGIN
	control.offset_bottom = -SCREEN_MARGIN
	control.grow_horizontal = Control.GROW_DIRECTION_END if side == 0.0 else Control.GROW_DIRECTION_BEGIN
	control.grow_vertical = Control.GROW_DIRECTION_BEGIN


## A button showing [action]'s glyph for the active device and [caption] (a key), as a [ButtonPrompt].
func _action_button(caption: String, action: StringName, on_press: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(0, 64)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 20)
	for side in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 8)
	var prompt := ButtonPrompt.create([action], caption)
	prompt.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(prompt)
	button.add_child(margin)
	margin.minimum_size_changed.connect(func(): button.custom_minimum_size = margin.get_combined_minimum_size().max(Vector2(0, 64)))
	button.pressed.connect(on_press)
	return button


func _build_popup() -> void:
	_popup_layer = Control.new()
	_popup_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_popup_layer.visible = false
	# A click anywhere outside the panel keeps the pick as it is
	_popup_layer.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close_popup())
	add_child(_popup_layer)
	_popup_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.11)
	style.border_color = HIGHLIGHT
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(12)
	_popup_panel.add_theme_stylebox_override("panel", style)
	_popup_layer.add_child(_popup_panel)
	_popup_box = VBoxContainer.new()
	_popup_box.add_theme_constant_override("separation", 8)
	_popup_panel.add_child(_popup_box)


# ===========================================================================================================================================
# Widgets
# ===========================================================================================================================================


## Gives a picked popup option the highlight border, or takes it away (back to the theme's button).
func _set_marked(button: Button, marked: bool) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		if marked:
			button.add_theme_stylebox_override(state, _flat(Color(0.22, 0.2, 0.14), HIGHLIGHT, 4, 10.0))
		else:
			button.remove_theme_stylebox_override(state)


## Face buttons always use their own tight frame: the theme's button padding leaves no room for the face at this size.
## Picked faces get the highlight border. The keyboard / gamepad focus gets its own bold frame just outside the button,
## so it's plain which face is focused (the die above only turns to show it).
func _set_face_style(button: Button, picked: bool, available: bool) -> void:
	button.add_theme_stylebox_override("focus", _focus_frame())
	var background := Color(0.22, 0.2, 0.14) if picked else Color(0.17, 0.17, 0.21)
	var border := HIGHLIGHT if picked else Color(0.4, 0.4, 0.46)
	var width := 4 if picked else 2
	button.add_theme_stylebox_override("normal", _flat(background, border, width, 4.0))
	button.add_theme_stylebox_override("disabled", _flat(background, border, width, 4.0))
	button.add_theme_stylebox_override("pressed", _flat(background.darkened(0.2), border, width, 4.0))
	var hover := _flat(background.lightened(0.12), HIGHLIGHT if picked else Color(0.75, 0.75, 0.8), width, 4.0) \
		if available else _flat(background, border, width, 4.0)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("hover_pressed", hover)


## A bright frame drawn around the focused face, outside its own border.
func _focus_frame() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = Color.WHITE
	style.set_border_width_all(FOCUS_WIDTH)
	style.set_corner_radius_all(12)
	style.set_expand_margin_all(FOCUS_WIDTH + 1.0)
	return style


func _flat(background: Color, border: Color, width: int, margin: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(margin)
	return style


## A quick bounce, for whatever just changed.
func _pop(control: Control) -> void:
	control.pivot_offset = control.size / 2.0
	control.scale = Vector2.ONE * 1.2
	control.create_tween().tween_property(control, "scale", Vector2.ONE, Anim.t(0.3)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _pip() -> Panel:
	var pip := Panel.new()
	pip.custom_minimum_size = Vector2.ONE * PIP_SIZE
	pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style := StyleBoxFlat.new()
	style.set_border_width_all(2)
	style.set_corner_radius_all(int(PIP_SIZE / 2.0))
	pip.add_theme_stylebox_override("panel", style)
	return pip


func _row(separation: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", separation)
	return row


func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
