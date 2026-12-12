class_name CharacterPicker
extends CanvasLayer

## Party select at the start of a new run: the player picks RunData.PARTY_SIZE characters. The card carousel takes the
## left [constant CAROUSEL_SHARE] of the screen, scaled to fill [constant CAROUSEL_FILL] of its width (less if the
## screen is too short); the party panel on the right shows the members picked so far as the same cards (an empty one
## for each still to pick) with PLAY under them, enabled once the party is full. Both sides use the same title and
## instruction sizes ([constant TITLE_SIZE], [constant INFO_SIZE]); instructions wrap rather than shrink.
## Clicking a full-size card (or accept on the selected one) adds that character to the first empty slot; with the party
## full it starts a replacement instead: click the member to swap out, or CANCEL (or the cancel action) to drop it.
## Keyboard and gamepad work in one section at a time - the carousel or the party - framed in gold while it has the
## focus (the other's frame is dim); up / down switch sections. In the carousel left / right turn it and accept picks
## the selected card; in the party left / right pick a member and accept swaps the waiting character in (or, with the
## party full and nothing waiting, starts the run). Starting a replacement moves to the party; finishing or cancelling
## it moves back. Hovering a side with the mouse moves there too.
## One card per character (by [member CharacterData.order]): a gem
## socket per boss (BossGem, filled once the character has defeated it), its cut-out on a tile, health and range, passive and active, and its unique starting die - turnable, click it for the
## inspector - with its six faces (every character also starts with the shared dice, explained under the title).
## The cards sit in a carousel that wraps around: [constant SHOWN] at full size in the middle, and the ones beyond cascading
## away to each side, smaller, darker and tucked behind. The arrows either side (the left / right prompts of the active
## device), the left / right keys and the mouse wheel turn it one card at a time, selecting the middle card; clicking a
## card in the cascade turns it to the middle. Hovering a full-size card selects it (scales up, the cut-out hops, PLAY
## border thickened). All cards are the same size.
## Locked characters are greyed out and can't be picked; their card says how to unlock them (UnlockChallenge).
## Under PLAY, a button spends the selected character's unspent permanent upgrades on their own die, or takes them all
## back to spend again ([method _respend_upgrades], FaceUpgradeScreen.spend_permanent).
## Use: var ids: Array[StringName] = await picker.pick() - empty if the player backed out.

signal picked(ids: Array[StringName])

## Cards shown at full size
const SHOWN: int = 3
## Scale, then brightness, of a card 1, 2, 3... places beyond the full-size ones; further ones are hidden
const CASCADE_SCALES: Array[float] = [0.72, 0.52]
const CASCADE_SHADES: Array[float] = [0.6, 0.4]
## Share of a cascaded card that shows past the card in front of it
const CASCADE_REVEAL: float = 0.5
const CARD_GAP: float = 24.0
const CARD_WIDTH: float = 340.0
const PORTRAIT_HEIGHT: float = 190.0
## Space kept above and below the cards when they're scaled down to fit
const SCREEN_MARGIN: float = 40.0
const SELECTED_SCALE: float = 1.06
const HIGHLIGHT: Color = Color(1.0, 0.82, 0.35)
const HEART: Texture2D = preload("res://assets/ui/icons/heart.png")
const BOW: Texture2D = preload("res://assets/ui/icons/bow.png")
const GEM: Texture2D = preload("res://assets/ui/disc.png")
const FACE_SIZE: float = 38.0
const DIE_VIEW_SIZE: float = 84.0
## Distance of the PLAY / BACK prompts from the bottom-right corner
const PROMPT_MARGIN: float = 28.0
const GEM_GAP: int = 10
## Screen share of the carousel (from the left); the party panel takes the rest
const CAROUSEL_SHARE: float = 0.6
## Share of its side's width the carousel is scaled to fill (arrows included)
const CAROUSEL_FILL: float = 0.95
## Share of its side's width the instructions wrap at
const INFO_WIDTH: float = 0.9
## Titles and instructions, the same on both sides
const TITLE_SIZE: int = 62
const INFO_SIZE: int = 28
const INFO_COLOR: Color = Color(0.75, 0.75, 0.8)
const PANEL_SEPARATION: int = 24
const BUTTON_WIDTH: float = 360.0
## Gap between each section's frame and the screen edge / the other frame
const FRAME_MARGIN: float = 12.0

@onready var strip: Control = %Strip
@onready var content: Control = %Content
@onready var left_arrow: TextureButton = %LeftArrow
@onready var right_arrow: TextureButton = %RightArrow

## Per character: [panel, status line, panel style, cut-out]
var _cards: Dictionary[StringName, Array] = {}
## Character ids in carousel order
var _order: Array[StringName] = []
var _selected: StringName = &""
## Index of the middle card
var _centre: int = 0
## Per character: places from the middle at the last layout (negative: left), to spot cards wrapping round
var _offsets: Dictionary[StringName, int] = {}
## Places the carousel turned since the last layout (negative: left)
var _turn: int = 0
var _tween: Tween
## The party picked so far, by slot (&"" for an empty slot)
var _party: Array[StringName] = []
## A character waiting to replace a member (party full), or &""
var _replacing: StringName = &""
## Section keyboard / gamepad input goes to: 0 the carousel, 1 the party
var _section: int = 0
## The party member focused in the party section (where accept puts a waiting replacement)
var _party_focus: int = 0
## Frame around each section (carousel, party); the focused one is gold
var _frames: Array[Panel] = []
## Holds the carousel at its scaled size (the carousel itself is scaled, which layouts ignore)
var _carousel_holder: Control
var _carousel: Control
## Carousel scale, and the party cards' (no bigger, smaller if the right side is short of room)
var _scale: float = 1.0
var _party_scale: float = 1.0
## Height every card takes (the tallest card's)
var _card_height: float = 0.0
var _title: Label
var _explanation: Label
var _party_title: Label
var _party_info: Label
var _party_box: HBoxContainer
var _play_button: Button
var _cancel_button: Button
var _upgrades_button: Button
var _upgrade_screen: FaceUpgradeScreen
## Permanent upgrades are being spent: the picker ignores input
var _respending: bool = false


func _ready() -> void:
	left_arrow.pressed.connect(scroll.bind(-1))
	right_arrow.pressed.connect(scroll.bind(1))
	InputMode.register_menu(self, _entry, Callable(), _navigate)
	InputMode.device_changed.connect(_refresh_arrows)
	_refresh_arrows()
	# The carousel keeps to the left of the screen; the party panel takes the right
	var center: Control = $Center
	center.anchor_right = CAROUSEL_SHARE
	_title = $Center/Content/Heading/Title
	_explanation = $Center/Content/Heading/Explanation
	_style_heading(_title, _explanation)
	# The carousel is scaled to fit; a plain Control holds its scaled size in the layout
	_carousel = $Center/Content/Carousel
	_carousel_holder = Control.new()
	_carousel_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_carousel_holder)
	content.move_child(_carousel_holder, _carousel.get_index())
	content.remove_child(_carousel)
	_carousel_holder.add_child(_carousel)
	_add_frames()
	_add_party_panel()
	_set_info_widths()
	_add_prompts()


## A frame behind each side, drawn under the content.
func _add_frames() -> void:
	for side in 2:
		var frame := Panel.new()
		frame.anchor_left = 0.0 if side == 0 else CAROUSEL_SHARE
		frame.anchor_right = CAROUSEL_SHARE if side == 0 else 1.0
		frame.anchor_bottom = 1.0
		frame.offset_left = FRAME_MARGIN
		frame.offset_top = FRAME_MARGIN
		frame.offset_right = -FRAME_MARGIN
		frame.offset_bottom = -FRAME_MARGIN
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(frame)
		# Above the background, below everything else
		move_child(frame, 1 + side)
		_frames.append(frame)
	_show_section()


## Moves keyboard / gamepad input to section [section] (0 carousel, 1 party).
func _set_section(section: int) -> void:
	if section == _section:
		return
	_section = section
	_show_section()
	_refresh_party()


func _toggle_section() -> void:
	_set_section(1 - _section)


## Gold frame and title on the focused section, dim on the other.
func _show_section() -> void:
	for side in _frames.size():
		var active := side == _section
		var style := StyleBoxFlat.new()
		style.bg_color = Color(HIGHLIGHT, 0.05) if active else Color(1, 1, 1, 0.02)
		style.border_color = HIGHLIGHT if active else Color(0.3, 0.3, 0.35, 0.8)
		style.set_border_width_all(4 if active else 2)
		style.set_corner_radius_all(18)
		_frames[side].add_theme_stylebox_override("panel", style)
	if _title:
		_title.add_theme_color_override("font_color", HIGHLIGHT if _section == 0 else Color.WHITE)
	if _party_title:
		_party_title.add_theme_color_override("font_color", HIGHLIGHT if _section == 1 else Color.WHITE)


## Title and instruction sizes shared by both sides; the instructions wrap.
func _style_heading(title: Label, info: Label) -> void:
	title.add_theme_font_size_override("font_size", TITLE_SIZE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", INFO_SIZE)
	info.add_theme_color_override("font_color", INFO_COLOR)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## The party panel, centred in the right of the screen: a title and instructions as on the left, the members' cards side
## by side, then CANCEL (while replacing) and PLAY.
func _add_party_panel() -> void:
	var holder := CenterContainer.new()
	holder.anchor_left = CAROUSEL_SHARE
	holder.anchor_right = 1.0
	holder.anchor_bottom = 1.0
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", PANEL_SEPARATION)
	holder.add_child(box)
	var heading := VBoxContainer.new()
	heading.add_theme_constant_override("separation", 8)
	box.add_child(heading)
	_party_title = Label.new()
	_party_title.text = tr("PARTY_HEADING")
	heading.add_child(_party_title)
	_party_info = Label.new()
	heading.add_child(_party_info)
	_style_heading(_party_title, _party_info)
	_show_section()
	_party_box = HBoxContainer.new()
	_party_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_party_box.add_theme_constant_override("separation", int(CARD_GAP))
	box.add_child(_party_box)
	var buttons := VBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	_cancel_button = _panel_button(tr("BTN_CANCEL_REPLACE"), 50, 27, _cancel_replace)
	buttons.add_child(_cancel_button)
	_play_button = _panel_button(tr("BTN_PLAY"), 64, 36, _play)
	buttons.add_child(_play_button)
	_upgrades_button = _panel_button("", 50, 24, _respend_upgrades)
	buttons.add_child(_upgrades_button)
	_upgrade_screen = FaceUpgradeScreen.new()
	add_child(_upgrade_screen)


func _panel_button(text: String, height: float, font_size: int, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(BUTTON_WIDTH, height)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", font_size)
	button.pressed.connect(action)
	return button


## PLAY above BACK in the bottom-right corner, clickable.
func _add_prompts() -> void:
	var box := ButtonPrompt.bar([
		[[&"ui_accept"], "PROMPT_SELECT", _accept],
		[[&"ui_down"], "PROMPT_SWITCH_SECTION", _toggle_section],
		[[&"cancel"], "PROMPT_BACK", _back],
	], true)
	# Anchors first: setting one moves the offsets to keep the control where it was
	box.anchor_left = 1.0
	box.anchor_right = 1.0
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = -PROMPT_MARGIN
	box.offset_right = -PROMPT_MARGIN
	box.offset_top = -PROMPT_MARGIN
	box.offset_bottom = -PROMPT_MARGIN
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(box)


## The arrows show the left / right prompts of the active device.
func _refresh_arrows() -> void:
	left_arrow.texture_normal = InputMode.glyph(&"ui_left")
	right_arrow.texture_normal = InputMode.glyph(&"ui_right")


## Bumps [arrow] as the carousel turns its way.
func _pulse(arrow: Control) -> void:
	arrow.pivot_offset = arrow.size / 2.0
	var tween := create_tween()
	tween.tween_property(arrow, "scale", Vector2.ONE * 1.25, Anim.t(0.06))
	tween.tween_property(arrow, "scale", Vector2.ONE, Anim.t(0.15)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _input(event: InputEvent) -> void:
	if not visible or _respending or (event is InputEventKey and DebugConsole.is_open()):
		return
	if event is InputEventMouseMotion:
		_hover(event)
		return
	var step := 0
	# Keys only: a gamepad steps through _navigate
	if event is InputEventKey and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
		get_viewport().set_input_as_handled()
		_toggle_section()
		return
	if event is InputEventKey and event.is_action_pressed("ui_left", true):
		step = -1
	elif event is InputEventKey and event.is_action_pressed("ui_right", true):
		step = 1
	elif event is InputEventMouseButton and event.pressed and _hovering_picker():
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_LEFT:
				step = -1
			MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_RIGHT:
				step = 1
	if step != 0:
		get_viewport().set_input_as_handled()
		_step(step)


## Left / right: picks a party member in the party section, else turns the carousel.
func _step(step: int) -> void:
	if _section == 1:
		_party_focus = posmod(_party_focus + step, _party.size())
		_refresh_party()
		return
	scroll(step)
	if get_viewport().gui_get_focus_owner() != null and _card_focus():
		_card_focus().grab_focus()


## True unless the mouse is over something drawn above the picker (the die inspector, say).
func _hovering_picker() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	return hovered == null or is_ancestor_of(hovered)


## Selects the full-size card under the mouse. Checked by rect rather than mouse_entered, so the card's own buttons and
## die views don't get in the way; full-size cards don't overlap, and are drawn over the cascades.
func _hover(event: InputEventMouseMotion) -> void:
	if InputMode.is_gamepad() or not _hovering_picker():
		return
	for id in _cards:
		if _depth(_order.find(id)) == 0 and _cards[id][0].get_global_rect().has_point(event.position):
			_set_section(0)
			_select(id)
			return


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _respending:
		return
	if event.is_action_pressed("cancel"):
		get_viewport().set_input_as_handled()
		_back()
	elif event.is_action_pressed("ui_accept"):
		# Not while something drawn over the picker has the focus
		var focus := get_viewport().gui_get_focus_owner()
		if focus == null or is_ancestor_of(focus):
			get_viewport().set_input_as_handled()
			_accept()


## Accept in the party: puts the waiting character in the focused slot, or with the party full starts the run. In the
## carousel: picks the selected card if it can join, else with the party full starts the run.
func _accept() -> void:
	if _section == 1:
		if _replacing != &"":
			_replace(_party_focus)
		elif _party_full():
			_play()
	elif _selected != &"" and _can_join(_selected):
		_choose(_selected)
	elif _party_full() and _replacing == &"":
		_play()


## True if [id] is unlocked and not in the party yet.
func _can_join(id: StringName) -> bool:
	return SaveManager.progression_data.is_character_unlocked(Database.get_content("characters", id)) and not _party.has(id)


## Back: drops a replacement in progress, else leaves the picker.
func _back() -> void:
	if _replacing != &"":
		_cancel_replace()
	elif _section == 1:
		_set_section(0)
	else:
		var none: Array[StringName] = []
		picked.emit(none)


## Starts the run with the party, once it's full.
func _play() -> void:
	if _party_full() and _replacing == &"":
		picked.emit(_party.duplicate())


func _party_full() -> bool:
	return not _party.has(&"")


## Adds character [id] to the first empty slot, or with the party full starts replacing a member with it. Locked
## characters and members already in the party are ignored.
func _choose(id: StringName) -> void:
	if not _can_join(id):
		return
	var empty := _party.find(&"")
	if empty != -1:
		_party[empty] = id
		_replacing = &""
	else:
		_replacing = &"" if _replacing == id else id
		_party_focus = 0
		_set_section(1 if _replacing != &"" else 0)
	_refresh_party()


## Puts the waiting character in slot [slot].
func _replace(slot: int) -> void:
	if _replacing == &"":
		return
	_party[slot] = _replacing
	_replacing = &""
	_set_section(0)
	_refresh_party()


func _cancel_replace() -> void:
	_replacing = &""
	_set_section(0)
	_refresh_party()


## The upgrades button for the selected character: shown once they've earned permanent upgrades - SPEND while some are
## unspent and none spent, RESET (take them all back and spend them again) otherwise.
func _refresh_upgrades_button() -> void:
	if _upgrades_button == null:
		return
	var character: CharacterData = Database.get_content("characters", _selected) if _selected != &"" else null
	var progression := SaveManager.progression_data
	_upgrades_button.visible = character != null and progression.is_character_unlocked(character) \
			and progression.permanent_points(character.id) > 0
	if not _upgrades_button.visible:
		return
	var key := "BTN_SPEND_UPGRADES" if progression.permanent_upgrades_of(character.id).is_empty() else "BTN_RESET_UPGRADES"
	_upgrades_button.text = tr(key) % character.display_name.to_upper()


## Takes back the selected character's permanent upgrades and lets the player spend them all again on their own die
## (if nothing is picked, the old ones stay). Saves, and rebuilds the card.
func _respend_upgrades() -> void:
	var character: CharacterData = Database.get_content("characters", _selected) if _selected != &"" else null
	if character == null or _respending:
		return
	_respending = true
	var progression := SaveManager.progression_data
	var before: Array = progression.permanent_upgrades_of(character.id).duplicate()
	progression.reset_permanent_upgrades(character.id)
	if await _upgrade_screen.spend_permanent(character):
		SaveManager.save_data()
	elif not before.is_empty():
		progression.permanent_upgrades[String(character.id)] = before
	await _rebuild_card(character.id)
	_respending = false


## Builds [id]'s carousel card again in the same place (its die and upgrade count changed).
func _rebuild_card(id: StringName) -> void:
	if not _cards.has(id):
		return
	var old: Control = _cards[id][0]
	var index := old.get_index()
	strip.remove_child(old)
	old.queue_free()
	var panel: Control = _card(Database.get_content("characters", id))[0]
	strip.add_child(panel)
	strip.move_child(panel, index)
	await get_tree().process_frame
	_even_out()
	_selected = &""
	_set_selected(id)
	_layout(false)
	_refresh_party()


## Rebuilds the party cards, and updates the instructions, every carousel card's status line and the panel's buttons.
func _refresh_party() -> void:
	for child in _party_box.get_children():
		child.queue_free()
	for slot in _party.size():
		_party_box.add_child(_scaled(_party_card(slot), _party_scale))
	_cancel_button.visible = _replacing != &""
	_play_button.disabled = not _party_full() or _replacing != &""
	_refresh_upgrades_button()
	if _replacing != &"":
		_party_info.text = tr("PARTY_INFO_REPLACE") % Database.get_content("characters", _replacing).display_name
	elif _party_full():
		_party_info.text = tr("PARTY_INFO_READY")
	else:
		_party_info.text = tr("PARTY_INFO")
	for id in _cards:
		var status: Label = _cards[id][1]
		if _party.has(id):
			status.text = tr("BTN_IN_PARTY")
		elif id == _replacing:
			status.text = tr("BTN_CHOOSING_REPLACEMENT")
		else:
			status.text = ""


## Party slot [slot] as a card like the carousel's: the member's (marked while it can be replaced - the picked one
## highlighted), or an empty one asking for a pick.
func _party_card(slot: int) -> Control:
	var id := _party[slot]
	if id == &"":
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", _card_style(Color(0.35, 0.35, 0.4)))
		var empty := _wrapped(tr("PARTY_SLOT_EMPTY") % (slot + 1), 34)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
		panel.add_child(empty)
		return panel
	var parts := _card(Database.get_content("characters", id), false)
	var card: PanelContainer = parts[0]
	var status: Label = parts[1]
	var style: StyleBoxFlat = parts[2]
	if _replacing != &"":
		status.text = tr("BTN_REPLACE_MEMBER") % Database.get_content("characters", _replacing).display_name
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if _section == 1 and slot == _party_focus:
		style.border_color = HIGHLIGHT
		style.set_border_width_all(4)
	card.gui_input.connect(_on_party_card_input.bind(slot))
	card.mouse_entered.connect(_on_party_card_hovered.bind(slot))
	return card


## Hovering a party card moves to the party section, focusing that member.
func _on_party_card_hovered(slot: int) -> void:
	if InputMode.is_gamepad() or (_section == 1 and _party_focus == slot):
		return
	_party_focus = slot
	_section = 1
	_show_section()
	_refresh_party.call_deferred()


## A click on a party card while a replacement waits swaps that member out.
func _on_party_card_input(event: InputEvent, slot: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _replacing != &"":
		_replace(slot)


## [control] (a card) at [scale] inside a plain Control that holds the scaled size in the layout.
func _scaled(control: Control, scale: float) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(CARD_WIDTH, _card_height) * scale
	holder.add_child(control)
	control.custom_minimum_size = Vector2(CARD_WIDTH, _card_height)
	control.size = control.custom_minimum_size
	control.position = Vector2.ZERO
	control.scale = Vector2.ONE * scale
	return holder


## The card in the middle of the full-size ones.
func _middle_id() -> StringName:
	return _order[_centre]


## What the gamepad focuses: the middle card (selecting it). The accept action plays it from there (see _unhandled_input).
func _card_focus() -> Control:
	if _order.is_empty():
		return null
	var id := _middle_id()
	_select(id)
	return _cards[id][0]


func _entry() -> Control:
	return _card_focus()


## Gamepad navigation: left and right turn the carousel (or pick a party member); up and down switch sections.
func _navigate(direction: Vector2) -> bool:
	if direction.y != 0.0:
		_toggle_section()
		return true
	if direction.x != 0.0:
		_step(int(direction.x))
		var focus := _card_focus()
		if focus:
			focus.grab_focus()
	return true


func pick() -> Array[StringName]:
	for child in strip.get_children():
		child.queue_free()
	_cards.clear()
	_order.clear()
	_offsets.clear()
	_selected = &""
	_centre = 0
	_party.clear()
	_party.resize(RunData.PARTY_SIZE)
	_party.fill(&"")
	_replacing = &""
	_party_focus = 0
	_section = 0
	_show_section()
	var characters: Array[CharacterData] = []
	characters.assign(Database.get_all("characters"))
	characters.sort_custom(func(a: CharacterData, b: CharacterData): return a.order < b.order)
	for character in characters:
		strip.add_child(_card(character)[0])
		_order.append(character.id)

	# Measured once laid out, so every card can take the tallest one's height
	content.modulate.a = 0.0
	content.scale = Vector2.ONE
	_carousel.scale = Vector2.ONE
	_refresh_party()
	visible = true
	await get_tree().process_frame
	await get_tree().process_frame
	_even_out()
	await get_tree().process_frame
	left_arrow.visible = _order.size() > 1
	right_arrow.visible = _order.size() > 1
	_layout(false)
	await get_tree().process_frame
	_fit_to_screen()
	if not _order.is_empty():
		_select(_middle_id())
	_refresh_party()
	await get_tree().process_frame
	_fit_party()
	create_tween().tween_property(content, "modulate:a", 1.0, Anim.t(0.25))

	var ids: Array[StringName] = await picked
	visible = false
	return ids


## Gives every card the tallest one's height and sizes the strip to hold the full-size cards and the cascades.
func _even_out() -> void:
	var height := 0.0
	for id in _cards:
		height = maxf(height, _cards[id][0].get_combined_minimum_size().y)
	_card_height = height
	for id in _cards:
		var panel: Control = _cards[id][0]
		panel.custom_minimum_size.y = height
		panel.size = Vector2(CARD_WIDTH, height)
		panel.pivot_offset = panel.size / 2.0
	var shown := mini(SHOWN, _order.size())
	var width := shown * CARD_WIDTH + (shown - 1) * CARD_GAP
	if _order.size() > shown:
		width += 2.0 * _cascade_offset(CASCADE_SCALES.size())
	# Room for the selected card to grow
	strip.custom_minimum_size = Vector2(width, height) * Vector2(1.0, SELECTED_SCALE) + Vector2(CARD_WIDTH * (SELECTED_SCALE - 1.0), 0.0)


# ===========================================================================================================================================
# Carousel
# ===========================================================================================================================================


## Turns the carousel by [step] cards (negative: left), wrapping round, and selects the new middle card.
func scroll(step: int) -> void:
	if _order.size() < 2 or step == 0:
		return
	_pulse(left_arrow if step < 0 else right_arrow)
	scroll_to(_centre + step)


## Turns the carousel so card [index] (wrapped) is in the middle, and selects it.
func scroll_to(index: int) -> void:
	index = posmod(index, _order.size())
	if index == _centre:
		return
	_turn = _offset(index)
	_centre = index
	_set_selected(_middle_id())
	_layout(true)


## Places card [index] is from the middle card, going the shorter way round (negative: left).
func _offset(index: int) -> int:
	var low := -int(_order.size() / 2.0)
	return posmod(index - _centre - low, _order.size()) + low


## The range of offsets that are full size: [first, last].
func _full_size_range() -> Vector2i:
	var shown := mini(SHOWN, _order.size())
	var first := -int(shown / 2.0)
	return Vector2i(first, first + shown - 1)


## Where each card sits for the current turn: full-size ones side by side in the middle, the rest cascading out to
## each side, smaller, darker and further back (drawn behind, and below in input order). [animate] tweens there; a card
## wrapping round to the other side jumps there and fades in rather than sliding across.
func _layout(animate: bool) -> void:
	if _tween:
		_tween.kill()
	if animate:
		_tween = create_tween().set_parallel().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	var shown := mini(SHOWN, _order.size())
	var full := _full_size_range()
	var centre := strip.custom_minimum_size.x / 2.0
	# Nearest the middle drawn last, so it's on top and gets the clicks
	var by_depth: Array[int] = []
	for i in _order.size():
		by_depth.append(i)
	by_depth.sort_custom(func(a: int, b: int): return _depth(a) > _depth(b))
	for i in by_depth:
		var id := _order[i]
		var panel: Control = _cards[id][0]
		strip.move_child(panel, -1)
		var offset := _offset(i)
		var depth := _depth(i)
		var side := -1.0 if offset < 0 else 1.0
		var x: float
		var card_scale := 1.0
		var shade := 1.0
		if depth == 0:
			x = centre + (offset - (full.x + full.y) / 2.0) * (CARD_WIDTH + CARD_GAP)
		else:
			card_scale = CASCADE_SCALES[mini(depth, CASCADE_SCALES.size()) - 1]
			shade = CASCADE_SHADES[mini(depth, CASCADE_SHADES.size()) - 1]
			var edge := (shown * CARD_WIDTH + (shown - 1) * CARD_GAP) / 2.0
			# The visible strip of each cascaded card runs out from under the one in front
			x = centre + side * (edge + _cascade_offset(depth) - CARD_WIDTH * card_scale / 2.0)
		if id == _selected and depth == 0:
			card_scale *= SELECTED_SCALE
		var hidden := depth > CASCADE_SCALES.size()
		var target_position := Vector2(x - CARD_WIDTH / 2.0, (strip.custom_minimum_size.y - panel.size.y) / 2.0)
		var tint: Color = _base_tint(id) * Color(shade, shade, shade, 0.0 if hidden else 1.0)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE if hidden else Control.MOUSE_FILTER_STOP
		# Every card moves the other way by the turn, except those that went round the back
		var wrapped := _offsets.has(id) and offset != _offsets[id] - _turn
		_offsets[id] = offset
		if animate and wrapped:
			panel.position = target_position
			panel.scale = Vector2.ONE * card_scale
			panel.modulate = Color(tint, 0.0)
			_tween.tween_property(panel, "modulate", tint, Anim.t(0.3))
		elif animate:
			_tween.tween_property(panel, "position", target_position, Anim.t(0.3))
			_tween.tween_property(panel, "scale", Vector2.ONE * card_scale, Anim.t(0.3))
			_tween.tween_property(panel, "modulate", tint, Anim.t(0.3))
		else:
			panel.position = target_position
			panel.scale = Vector2.ONE * card_scale
			panel.modulate = tint
	_turn = 0


## How far past the full-size cards the outer edge of the cascade's [depth]th card reaches: each shows
## [constant CASCADE_REVEAL] of itself beyond the one in front.
func _cascade_offset(depth: int) -> float:
	var offset := 0.0
	for k in mini(depth, CASCADE_SCALES.size()):
		offset += CARD_WIDTH * CASCADE_SCALES[k] * CASCADE_REVEAL
	return offset


## Places from the full-size cards: 0 for one of them, 1 for the next card out, and so on.
func _depth(index: int) -> int:
	var offset := _offset(index)
	var full := _full_size_range()
	if offset < full.x:
		return full.x - offset
	return maxi(offset - full.y, 0)


## A card's colour before any cascade shading: greyed out if locked.
func _base_tint(id: StringName) -> Color:
	var character: CharacterData = Database.get_content("characters", id)
	return Color.WHITE if SaveManager.progression_data.is_character_unlocked(character) else Color(0.6, 0.6, 0.65)


## Scales the carousel to fill [constant CAROUSEL_FILL] of the left side's width, or less to fit under the heading on
## screen. The instructions wrap at [constant INFO_WIDTH] of each side.
func _fit_to_screen() -> void:
	var screen := get_viewport().get_visible_rect().size
	var left := screen.x * CAROUSEL_SHARE
	_set_info_widths()
	var natural := _carousel.get_combined_minimum_size()
	var heading: Control = _title.get_parent()
	var room := screen.y - 2.0 * SCREEN_MARGIN - heading.get_combined_minimum_size().y - content.get_theme_constant("separation")
	_scale = minf(left * CAROUSEL_FILL / natural.x, room / natural.y)
	_carousel.size = natural
	_carousel.position = Vector2.ZERO
	_carousel.scale = Vector2.ONE * _scale
	_carousel_holder.custom_minimum_size = natural * _scale
	_party_scale = _scale


## The instructions wrap at [constant INFO_WIDTH] of their side's width.
func _set_info_widths() -> void:
	var screen := get_viewport().get_visible_rect().size
	_explanation.custom_minimum_size.x = screen.x * CAROUSEL_SHARE * INFO_WIDTH
	_party_info.custom_minimum_size.x = screen.x * (1.0 - CAROUSEL_SHARE) * INFO_WIDTH


## Shrinks the party cards below the carousel's scale if the right side has too little room for them.
func _fit_party() -> void:
	var screen := get_viewport().get_visible_rect().size
	var heading: Control = _party_title.get_parent()
	var buttons: Control = _play_button.get_parent()
	var fixed := heading.get_combined_minimum_size().y + buttons.get_combined_minimum_size().y + 2.0 * PANEL_SEPARATION
	var tall := (screen.y - 2.0 * SCREEN_MARGIN - fixed) / _card_height
	var wide := (screen.x * (1.0 - CAROUSEL_SHARE) * CAROUSEL_FILL - (_party.size() - 1) * CARD_GAP) / (_party.size() * CARD_WIDTH)
	var fitted := minf(_scale, minf(tall, wide))
	if not is_equal_approx(fitted, _party_scale):
		_party_scale = fitted
		_refresh_party()


# ===========================================================================================================================================
# Cards
# ===========================================================================================================================================


## [character]'s card. In the carousel ([carousel]) it's registered in [member _cards] and takes clicks and the gamepad
## focus. Returns [panel, status line, panel style, cut-out]; the status line says whether the character is in the party.
func _card(character: CharacterData, carousel: bool = true) -> Array:
	var unlocked := SaveManager.progression_data.is_character_unlocked(character)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	if carousel:
		# Takes the gamepad focus (see _card_focus)
		panel.focus_mode = Control.FOCUS_ALL
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var style := _card_style(character.tint if unlocked else Color(0.35, 0.35, 0.4))
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	box.add_child(_boss_gems(character))
	var portrait := _portrait(character, unlocked)
	box.add_child(portrait[0])
	var name_label := _label(character.display_name, 42, HORIZONTAL_ALIGNMENT_CENTER)
	UITheme.fit_label(name_label, 42, 24)
	box.add_child(name_label)

	box.add_child(_gap(4))
	var stats := HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_CENTER
	stats.add_theme_constant_override("separation", 24)
	var hp := StatIcon.create(HEART, Color(1, 0.35, 0.35), 28, 26.0)
	hp.label.text = tr("CHARACTER_HP") % character.max_hp
	var hp_rows: Array[Dictionary] = [InfoPanel.row(HEART, Color(1, 0.35, 0.35), tr("TIP_CHARACTER_HEALTH") % character.max_hp)]
	Tooltip.set_info(hp, tr("HUD_HEALTH"), hp_rows)
	stats.add_child(hp)
	var range_stat := StatIcon.create(BOW, Color(0.95, 0.85, 0.6), 28, 26.0)
	range_stat.label.text = tr("CHARACTER_RANGE") % character.attack_range if character.attack_range > 1 else tr("CHARACTER_MELEE")
	var range_rows: Array[Dictionary] = [InfoPanel.row(BOW, Color(0.95, 0.85, 0.6), tr("TIP_ATTACK_RANGE"))]
	Tooltip.set_info(range_stat, tr("HUD_ATTACK_RANGE"), range_rows)
	stats.add_child(range_stat)
	box.add_child(stats)
	box.add_child(_gap(4))

	if unlocked:
		# Descriptions already say whether an ability is passive or once per level
		for ability in character.abilities:
			var heading := _label(ability.display_name, 27, HORIZONTAL_ALIGNMENT_LEFT)
			heading.add_theme_color_override("font_color", HIGHLIGHT)
			box.add_child(heading)
			box.add_child(_wrapped(ability.description, 17))
			box.add_child(_gap(2))
		# The character's own dice, and any shared die with permanent upgrades
		var progression := SaveManager.progression_data
		for i in character.starting_dice.size():
			if not character.own_dice().has(i) and progression.starting_upgrades(character.id, i).is_empty():
				continue
			var die := character.starting_die(i, progression)
			if die:
				box.add_child(_die_faces(die))
		if not character.starting_effects.is_empty():
			var effects: PackedStringArray = []
			for effect in character.starting_effects:
				effects.append(FaceUpgradeScreen.symbol_name(effect as Symbol.Type))
			box.add_child(_wrapped(tr("CHARACTER_STARTING_EFFECTS") % ", ".join(effects), 17))
		var points := progression.permanent_points(character.id)
		if points > 0:
			var spent := mini(progression.permanent_upgrades_of(character.id).size(), points)
			box.add_child(_wrapped(tr("CHARACTER_PERMANENT_UPGRADES") % [spent, points], 17))
	else:
		# How to unlock it, with progress so far
		var challenge := SaveManager.progression_data.challenge_for(character.id)
		var heading := _label(tr("CHARACTER_LOCKED_HEADING"), 27, HORIZONTAL_ALIGNMENT_LEFT)
		heading.add_theme_color_override("font_color", HIGHLIGHT)
		box.add_child(heading)
		if challenge:
			box.add_child(_wrapped(tr("CHARACTER_TO_UNLOCK") % challenge.description, 17))
			box.add_child(_wrapped(tr("CHARACTER_PROGRESS") % challenge.progress_text(SaveManager.progression_data), 17))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var status := _label("", 27, HORIZONTAL_ALIGNMENT_CENTER)
	status.custom_minimum_size.y = 40
	status.add_theme_color_override("font_color", HIGHLIGHT)
	box.add_child(status)
	var parts: Array = [panel, status, style, portrait[1]]
	if carousel:
		panel.gui_input.connect(_on_card_input.bind(character.id))
		_cards[character.id] = parts
	return parts


func _card_style(border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.14)
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(18)
	return style


## A socket per biome's boss, in run order, holding a gem in the biome's colour once [character] has defeated that boss.
func _boss_gems(character: CharacterData) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", GEM_GAP)
	var biomes: Array[BiomeData] = []
	biomes.assign(Database.get_all("biomes"))
	biomes.sort_custom(func(a: BiomeData, b: BiomeData): return a.order < b.order)
	for i in biomes.size():
		var biome := biomes[i]
		var boss: EnemyData = Database.get_content("enemies", biome.boss_id)
		var boss_name := boss.display_name if boss else String(biome.boss_id)
		var beaten := SaveManager.progression_data.has_defeated(character.id, biome.boss_id)
		var status := tr("CHARACTER_BOSS_DEFEATED" if beaten else "CHARACTER_BOSS_UNDEFEATED") % biome.display_name
		var rows: Array[Dictionary] = [InfoPanel.row(GEM, biome.color if beaten else BossGem.RIM_COLOR, status)]
		row.add_child(BossGem.create(biome.color, beaten, boss_name, rows, float(i) / biomes.size()))
	return row


## The character's cut-out standing on a tile, in its own small 3D world. Returns [container, cut-out].
func _portrait(character: CharacterData, unlocked: bool) -> Array:
	var container := SubViewportContainer.new()
	container.stretch = true
	container.custom_minimum_size = Vector2(0, PORTRAIT_HEIGHT)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(viewport)

	var camera := Camera3D.new()
	camera.fov = 32.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0, 1.1, 3.3), Vector3(0, 0.42, 0))
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 30, 0)
	light.shadow_enabled = true
	viewport.add_child(light)

	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.75
	mesh.bottom_radius = 0.75
	mesh.height = 0.2
	mesh.radial_segments = 6
	mesh.rings = 1
	var material := StandardMaterial3D.new()
	material.albedo_color = character.tint.darkened(0.55) if unlocked else Color(0.15, 0.15, 0.18)
	mesh.material = material
	var tile := MeshInstance3D.new()
	tile.mesh = mesh
	tile.position.y = -0.1
	viewport.add_child(tile)

	var cutout := Cutout.new()
	cutout.texture = character.texture
	# Locked characters are a dark silhouette
	cutout.tint = character.tint if unlocked else Color(0.05, 0.05, 0.07)
	cutout.height = 0.85
	viewport.add_child(cutout)
	return [container, cutout]


## [die]'s name over the die itself (drag to turn it, click for the inspector) and its six faces, each explained on hover.
func _die_faces(die: DieType) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var heading := _label(die.display_name, 27, HORIZONTAL_ALIGNMENT_LEFT)
	heading.add_theme_color_override("font_color", HIGHLIGHT)
	box.add_child(heading)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)
	row.add_child(DieView.create(die, DIE_VIEW_SIZE))
	var faces := GridContainer.new()
	faces.columns = 3
	faces.add_theme_constant_override("h_separation", 7)
	faces.add_theme_constant_override("v_separation", 7)
	faces.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(faces)
	for face in die.faces:
		faces.add_child(DieInspector.face_tile(face, die.rarity, FACE_SIZE, die.display_name))
	return box


## A click on a card in the cascade turns it to the middle; on a full-size one, picks the character for the party.
func _on_card_input(event: InputEvent, id: StringName) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var index := _order.find(id)
	if _depth(index) > 0:
		scroll_to(index)
	else:
		_select(id)
		_choose(id)


## Selects full-size card [id] and lays the carousel out for it.
func _select(id: StringName) -> void:
	if id == _selected:
		return
	_set_selected(id)
	_layout(true)


## Scales the chosen card up (in the next layout), thickens its border and hops its cut-out; the others go back to normal.
func _set_selected(id: StringName) -> void:
	if id == _selected:
		return
	_selected = id
	_refresh_upgrades_button()
	for card_id in _cards:
		var panel: PanelContainer = _cards[card_id][0]
		var style: StyleBoxFlat = _cards[card_id][2]
		var chosen := card_id == id
		style.set_border_width_all(4 if chosen else 2)
		# Brought to the front so the scaled card isn't covered by its neighbours
		panel.z_index = 1 if chosen else 0
		if chosen:
			_hop(_cards[card_id][3])


## Jumps and spins the cut-out once, squashing on take-off and landing.
func _hop(cutout: Cutout) -> void:
	var body := cutout.body
	body.rotation.y = 0.0
	create_tween().tween_property(body, "rotation:y", TAU, Anim.t(0.5)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var tween := create_tween()
	tween.tween_property(body, "scale", Vector3(1.15, 0.8, 1.0), Anim.t(0.06))
	tween.tween_property(body, "scale", Vector3(0.9, 1.15, 1.0), Anim.t(0.1))
	tween.parallel().tween_property(body, "position:y", 0.45, Anim.t(0.22)).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_property(body, "scale", Vector3.ONE, Anim.t(0.12))
	tween.parallel().tween_property(body, "position:y", 0.0, Anim.t(0.22)).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tween.tween_property(body, "scale", Vector3(1.2, 0.8, 1.0), Anim.t(0.06))
	tween.tween_property(body, "scale", Vector3.ONE, Anim.t(0.3)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _label(text: String, size: int, align: HorizontalAlignment) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", size)
	return label


func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	return gap


func _wrapped(text: String, size: int) -> Label:
	var label := _label(text, size, HORIZONTAL_ALIGNMENT_LEFT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = CARD_WIDTH - 36.0
	return label
