class_name EquipmentBar
extends CanvasLayer

## One party member's equipped items as a row of small round buttons in their corner, just above their portrait and
## abilities ([AbilityBar]), starting at the screen edge. Each shows the item's slot icon in its rarity colour; actives
## are pressed like ability buttons, passives only explain themselves. The turn controller fills it with
## [method set_items] every refresh; [signal equipment_changed] asks for one when the equipped items change (loot,
## shops).

signal pressed(ability: Ability)
signal equipment_changed

const MARGIN: float = 28.0
const GAP: float = 14.0
## Smaller than the ability buttons, so the row stays clear of the turn plan above it
const DIAMETER: float = 64.0

## Height of the dice row as a fraction of the screen (DiceTray.row_screen_y)
var row_y: float = 0.91
## Party member (RunData.party) whose items these are; the first is on the left, the second on the right
var member: int = 0

var _box: HBoxContainer
var _buttons: Array[CircleButton] = []
## The active each button uses (null for passives), by button
var _abilities: Array[Ability] = []
## The member's equipment as last seen, to notice changes
var _equipment_shown: Array[String] = []


func _ready() -> void:
	UITheme.watch(self)
	_box = HBoxContainer.new()
	_box.add_theme_constant_override("separation", int(GAP))
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	_box.resized.connect(_place)
	get_viewport().size_changed.connect(_place)
	_equipment_shown = _equipment()
	hide_bar()


func _process(_delta: float) -> void:
	var equipment := _equipment()
	if equipment != _equipment_shown:
		_equipment_shown = equipment
		equipment_changed.emit()


## The member's slots from the run's equipment.
func _equipment() -> Array[String]:
	var all := SaveManager.run_data.equipment
	var start := member * RunData.SLOTS_PER_MEMBER
	var slice: Array[String] = []
	slice.assign(all.slice(start, start + RunData.SLOTS_PER_MEMBER))
	return slice


## One button per entry, edge-most first. Each entry: { ability (the item's active, or null), icon, icon_color, title,
## rows, enabled, highlighted, pulse }, plus the optional keys of [method CircleButton.apply].
func set_items(entries: Array[Dictionary]) -> void:
	while _buttons.size() > entries.size():
		_buttons.pop_back().queue_free()
		_abilities.pop_back()
	while _buttons.size() < entries.size():
		var button := CircleButton.create(entries[_buttons.size()].icon, DIAMETER)
		var index := _buttons.size()
		button.pressed.connect(func():
			if _abilities[index]:
				pressed.emit(_abilities[index]))
		_box.add_child(button)
		button.set_progress(entries[index].get("progress", 1.0), false)
		_buttons.append(button)
		_abilities.append(null)
	for i in entries.size():
		_abilities[i] = entries[i].ability
		_buttons[i].apply(entries[i])
	# Edge-most first: reversed on the right
	for i in _buttons.size():
		_box.move_child(_buttons[i], i if member == 0 else _buttons.size() - 1 - i)
	_place()


func show_bar() -> void:
	if visible:
		return
	visible = true
	_place()
	_box.pivot_offset_ratio = Vector2(0.0 if member == 0 else 1.0, 1.0)
	_box.scale = Vector2.ONE * 0.6
	_box.modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_box, "scale", Vector2.ONE, Anim.t(0.35)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_box, "modulate:a", 1.0, Anim.t(0.15))


func hide_bar() -> void:
	visible = false


## Its member's corner, bottom just above the dice row's buttons.
func _place() -> void:
	var screen := get_viewport().get_visible_rect().size
	_box.size = _box.get_combined_minimum_size()
	var x := MARGIN if member == 0 else screen.x - MARGIN - _box.size.x
	var bottom := screen.y * row_y - CircleButton.DIAMETER / 2.0 - GAP
	_box.position = Vector2(x, bottom - _box.size.y)


## Height the rows take above the dice row's buttons, for panels that must stay clear of them (ActionList).
static func row_height() -> float:
	return DIAMETER + GAP
