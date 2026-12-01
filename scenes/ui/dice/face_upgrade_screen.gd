class_name FaceUpgradeScreen
extends CanvasLayer

## A face upgrade, chosen by the player: pick a die, one of its faces, then what to add - one more of the face's main
## symbol or an effect (DieType.upgrade_options) - and UPGRADE, or LEAVE IT. The face before and after, and the die's
## rarity if it changes, show before confirming. Every die can be dragged to turn it or clicked for all six faces.
## Runs while the game is paused (chest upgrades pause it mid-move).
## Use: await screen.present("Level clear reward") - upgrades a die in the run's pool, true if one was upgraded.
## [method choose] only picks, for other dice (permanent upgrades): Vector3i(die index, face, Symbol.Type) or [constant NONE].
## Either can be limited to some effects (a run's free starting upgrades: CharacterData.starting_effects).

signal _finished

const NONE: Vector3i = Vector3i(-1, -1, -1)
const TITLE_COLOR: Color = Color(1.0, 0.82, 0.35)
const HIGHLIGHT: Color = Color(1.0, 0.82, 0.35)
const DIM_TEXT: Color = Color(0.65, 0.65, 0.7)
const POOL_COLUMNS: int = 5
const POOL_VIEW: float = 88.0
const FACE_BUTTON: float = 78.0
const PREVIEW_TILE: float = 70.0
## Room kept for the face and option rows, so the screen doesn't jump as they appear
const DETAILS_HEIGHT: float = 290.0
const SCREEN_MARGIN: float = 40.0

var _content: VBoxContainer
var _grid: GridContainer
var _details: VBoxContainer
var _confirm_button: Button
var _types: Array[DieType] = []
var _die: int = -1
var _face: int = -1
var _symbol: int = -1
var _choice: Vector3i = NONE
## Symbol.Types that may be added; empty for any
var _effects: Array[int] = []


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
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 10)
	center.add_child(_content)
	InputMode.register_menu(self)
	ButtonPrompt.footer(self, ButtonPrompt.standard("PROMPT_SELECT", ""))


## One face upgrade for a die in the run's pool, from [source], adding only [effects] if any are given. Returns true
## unless it was left.
func present(source: String, effects: Array[int] = []) -> bool:
	var run := SaveManager.run_data
	var choice := await choose(run.pool_types(), tr("UPGRADE_TITLE"), source, effects)
	if choice == NONE:
		return false
	run.upgrade_die(choice.x, choice.y, choice.z as Symbol.Type)
	return true


## True if some face of [type] can take an upgrade (only adding [effects], if any are given).
static func can_upgrade(type: DieType, effects: Array[int] = []) -> bool:
	for i in type.faces.size():
		if not upgrade_choices(type, i, effects).is_empty():
			return true
	return false


## Upgrades face [face] of [type] could take (DieType.upgrade_options), only [effects] if any are given.
static func upgrade_choices(type: DieType, face: int, effects: Array[int] = []) -> Array[Symbol.Type]:
	var result: Array[Symbol.Type] = []
	for symbol in type.upgrade_options(face):
		if effects.is_empty() or int(symbol) in effects:
			result.append(symbol)
	return result


## Localised name of [symbol] as upgrade options show it ("Crit").
static func symbol_name(symbol: Symbol.Type) -> String:
	return TranslationServer.translate(HelpText.SYMBOL_NAMES[symbol]).strip_edges().trim_suffix("+").strip_edges()


## Lets the player pick an upgrade for one of [types], adding only [effects] if any are given. Returns
## Vector3i(index in [types], face index, Symbol.Type), or [constant NONE] if it was left.
func choose(types: Array[DieType], title: String, source: String, effects: Array[int] = []) -> Vector3i:
	_types = types
	_effects = effects
	_die = -1
	_face = -1
	_symbol = -1
	_choice = NONE
	for child in _content.get_children():
		child.queue_free()

	var title_label := _label(title, 72, TITLE_COLOR)
	_content.add_child(title_label)
	_content.add_child(_label(source, 28, Color(0.7, 0.7, 0.75)))
	_content.add_child(_label(tr("UPGRADE_PICK_DIE"), 26, Color.WHITE))
	_grid = DieCard.grid(types, POOL_COLUMNS, POOL_VIEW, tr("UPGRADE_CHOOSE"))
	_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_content.add_child(_grid)
	for i in _grid.get_child_count():
		var card: DieCard = _grid.get_child(i)
		card.button.disabled = not can_upgrade(types[i], effects)
		card.button_pressed.connect(_choose_die.bind(i))

	_details = VBoxContainer.new()
	_details.add_theme_constant_override("separation", 10)
	_details.custom_minimum_size.y = DETAILS_HEIGHT
	_content.add_child(_details)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 20)
	_confirm_button = _button(tr("BTN_UPGRADE"), _confirm)
	buttons.add_child(_confirm_button)
	buttons.add_child(_button(tr("BTN_LEAVE_IT"), _finished.emit))
	_content.add_child(buttons)
	_refresh_details()

	visible = true
	_content.scale = Vector2.ONE
	_content.modulate.a = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	# Scaled down about its centre if it doesn't fit
	var available := _content.get_viewport_rect().size.y - 2.0 * SCREEN_MARGIN
	_content.pivot_offset = _content.size / 2.0
	var fit := minf(1.0, available / _content.size.y)
	_content.scale = Vector2.ONE * fit * 0.8
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_content, "modulate:a", 1.0, Anim.t(0.2))
	tween.tween_property(_content, "scale", Vector2.ONE * fit, Anim.t(0.45)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	title_label.pivot_offset = title_label.size / 2.0
	title_label.scale = Vector2.ONE * 0.3
	create_tween().tween_property(title_label, "scale", Vector2.ONE, Anim.t(0.6)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	await _finished
	var out := create_tween().set_parallel(true)
	out.tween_property(_content, "modulate:a", 0.0, Anim.t(0.2))
	out.tween_property(_content, "scale", Vector2.ONE * fit * 0.85, Anim.t(0.2)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await out.finished
	visible = false
	for child in _content.get_children():
		child.queue_free()
	return _choice


# ===========================================================================================================================================
# Choosing
# ===========================================================================================================================================


func _choose_die(index: int) -> void:
	_die = index
	_face = -1
	_symbol = -1
	for i in _grid.get_child_count():
		var card: DieCard = _grid.get_child(i)
		card.selected = i == _die
	_refresh_details()


func _choose_face(index: int) -> void:
	_face = index
	_symbol = -1
	_refresh_details()


func _choose_symbol(symbol: Symbol.Type) -> void:
	_symbol = symbol
	_refresh_details()


func _confirm() -> void:
	if _die == -1 or _face == -1 or _symbol == -1:
		return
	_choice = Vector3i(_die, _face, _symbol)
	_finished.emit()


## The chosen die's faces, the chosen face's options, and the face before and after the chosen option.
func _refresh_details() -> void:
	for child in _details.get_children():
		_details.remove_child(child)
		child.queue_free()
	_confirm_button.disabled = _symbol == -1
	if _die == -1:
		_details.add_child(_label(tr("UPGRADE_HINT") % DieFace.MAX_SYMBOLS, 24, DIM_TEXT))
		return
	var type := _types[_die]
	_details.add_child(_label(tr("UPGRADE_PICK_FACE"), 26, Color.WHITE))
	var faces := _row(10)
	for i in type.faces.size():
		var face := type.faces[i]
		var button := _face_button(face, i == _face)
		button.disabled = upgrade_choices(type, i, _effects).is_empty()
		if button.disabled:
			button.modulate.a = 0.4
		button.pressed.connect(_choose_face.bind(i))
		faces.add_child(button)
	_details.add_child(faces)
	if _face == -1:
		return

	var chosen := type.faces[_face]
	var options := _row(12)
	for symbol in upgrade_choices(type, _face, _effects):
		var option := _button(_option_text(chosen, symbol), _choose_symbol.bind(symbol), 26)
		_mark(option, symbol == _symbol)
		options.add_child(option)
	_details.add_child(options)
	if _symbol == -1:
		return

	var after := type.with_upgrades([Vector2i(_face, _symbol)])
	var preview := _row(16)
	preview.add_child(DieInspector.face_tile(chosen, type.rarity, PREVIEW_TILE))
	preview.add_child(_label("→", 40, Color.WHITE))
	preview.add_child(DieInspector.face_tile(after.faces[_face], after.rarity, PREVIEW_TILE))
	if after.rarity != type.rarity:
		var rarity := _label(tr("UPGRADE_RARITY_UP") % [Rarity.display_name(type.rarity), Rarity.display_name(after.rarity)],
			26, Rarity.COLORS[after.rarity].lightened(0.2))
		preview.add_child(rarity)
	_details.add_child(preview)


## "+1 Attack" for more of a symbol the face has, "Add Crit" for a new effect.
func _option_text(face: DieFace, symbol: Symbol.Type) -> String:
	return tr("UPGRADE_OPTION_MORE" if face.has(symbol) else "UPGRADE_OPTION_ADD") % symbol_name(symbol)


# ===========================================================================================================================================
# Widgets
# ===========================================================================================================================================


func _face_button(face: DieFace, selected: bool) -> Button:
	var button := Button.new()
	button.icon = DieFaceTextures.get_textures(face)[0]
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.custom_minimum_size = Vector2.ONE * FACE_BUTTON
	Tooltip.set_info(button, HelpText.face_summary(face), HelpText.face_rows(face))
	_mark(button, selected)
	return button


## Gives a chosen button the highlight border.
func _mark(button: Button, selected: bool) -> void:
	if not selected:
		return
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.22, 0.2, 0.14)
	style.border_color = HIGHLIGHT
	style.set_border_width_all(4)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(6)
	for state in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, style)


func _row(separation: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", separation)
	return row


func _button(text: String, action: Callable, font_size: int = 31) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(maxf(160.0, font_size * 6.0), 54)
	button.add_theme_font_size_override("font_size", font_size)
	button.pressed.connect(action)
	return button


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
