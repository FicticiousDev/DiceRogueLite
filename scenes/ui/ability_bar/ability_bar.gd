class_name AbilityBar
extends CanvasLayer

## One party member's corner of the screen, level with the dice row: their portrait against the screen edge, then their
## passives, then their actives, running towards the middle ([member side] 0: bottom left, 1: bottom right). Clicking
## the portrait picks the member ([signal portrait_pressed]). Their equipped items have a row above ([EquipmentBar]).
## The turn controller fills it with [method set_member] and [method set_abilities] every refresh.

signal pressed(ability: Ability)
signal portrait_pressed

const MARGIN: float = 28.0
const GAP: float = 14.0
## A fallen member's portrait
const FADED: Color = Color(0.6, 0.6, 0.7, 0.45)

## Height of the dice row as a fraction of the screen (DiceTray.row_screen_y)
var row_y: float = 0.91
## 0: left corner, 1: right corner
var side: int = 0

var _box: HBoxContainer
var _portrait: CircleButton
var _buttons: Dictionary[Ability, CircleButton] = {}


func _ready() -> void:
	UITheme.watch(self)
	_box = HBoxContainer.new()
	_box.add_theme_constant_override("separation", int(GAP))
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	_portrait = CircleButton.create(null)
	_portrait.pressed.connect(portrait_pressed.emit)
	_box.add_child(_portrait)
	_box.resized.connect(_place)
	get_viewport().size_changed.connect(_place)
	hide_bar()


## The portrait: an entry as for [method CircleButton.apply] (the member's texture as its icon), plus "faded" for a
## fallen member.
func set_member(entry: Dictionary) -> void:
	entry.timed = false
	_portrait.apply(entry)
	_portrait.modulate = FADED if entry.get("faded", false) else Color.WHITE


## One button per entry, edge-most first. Each entry: { ability, title, rows, enabled, highlighted, pulse }, plus the
## optional keys of [method CircleButton.apply].
func set_abilities(entries: Array[Dictionary]) -> void:
	var wanted: Array[Ability] = []
	for entry in entries:
		wanted.append(entry.ability)
	for ability in _buttons.keys():
		if not wanted.has(ability):
			_buttons[ability].queue_free()
			_buttons.erase(ability)
	for i in entries.size():
		var entry := entries[i]
		var button: CircleButton = _buttons.get(entry.ability)
		if button == null:
			button = CircleButton.create(entry.ability.get_icon())
			var ability: Ability = entry.ability
			button.pressed.connect(func(): pressed.emit(ability))
			_box.add_child(button)
			button.set_progress(entry.get("progress", 1.0), false)
			_buttons[ability] = button
		button.apply(entry)
	# Portrait at the screen edge: first on the left, last on the right
	var order: Array[Control] = [_portrait]
	for entry in entries:
		order.append(_buttons[entry.ability])
	if side == 1:
		order.reverse()
	for i in order.size():
		_box.move_child(order[i], i)
	_place()


func show_bar() -> void:
	if visible:
		return
	visible = true
	_box.pivot_offset_ratio = Vector2(0.0 if side == 0 else 1.0, 0.5)
	_box.scale = Vector2.ONE * 0.6
	_box.modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_box, "scale", Vector2.ONE, Anim.t(0.35)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_box, "modulate:a", 1.0, Anim.t(0.15))


func hide_bar() -> void:
	visible = false


## Its corner, centred on the dice row.
func _place() -> void:
	var screen := get_viewport().get_visible_rect().size
	_box.size = _box.get_combined_minimum_size()
	var x := MARGIN if side == 0 else screen.x - MARGIN - _box.size.x
	_box.position = Vector2(x, screen.y * row_y - _box.size.y / 2.0)
