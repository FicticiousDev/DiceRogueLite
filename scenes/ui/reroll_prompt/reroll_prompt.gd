class_name RerollPrompt
extends CanvasLayer

## Round re-roll button beside the dice row, just left of "enemies go first". The first press starts picking the dice to
## roll again, the next rolls them (see [method TurnController._reroll_pressed]). Its badge and ring show the re-rolls
## left this turn; it's lit while dice are being picked and greyed out whenever it can't be used.

signal pressed

## Placeholder until a re-roll icon exists
const ICON_PATH: String = "res://assets/ui/icons/reroll.png"
const PLACEHOLDER_PATH: String = "res://icon.png"
const PLACEHOLDER_TINT: Color = Color(1.0, 0.85, 0.45)
const MARGIN: float = 28.0
const GAP: float = 14.0

## Height of the dice row as a fraction of the screen (DiceTray.row_screen_y)
var row_y: float = 0.91

var _button: CircleButton
var _icon: Texture2D
var _icon_color: Color = Color.WHITE


func _ready() -> void:
	UITheme.watch(self)
	if ResourceLoader.exists(ICON_PATH):
		_icon = load(ICON_PATH)
	else:
		_icon = load(PLACEHOLDER_PATH)
		_icon_color = PLACEHOLDER_TINT
	_button = CircleButton.create(_icon)
	_button.pressed.connect(pressed.emit)
	add_child(_button)
	get_viewport().size_changed.connect(_place)
	visible = false


## Shows the button (popping in if it was hidden): [left] of [total] re-rolls left this turn, usable or greyed out,
## lit while [picking] the dice to roll.
func show_button(usable: bool, picking: bool, left: int, total: int) -> void:
	var rows: Array[Dictionary] = [InfoPanel.row(_icon, Color.WHITE, tr("TIP_REROLL"))]
	if picking:
		rows.append(InfoPanel.row(_icon, CircleButton.HIGHLIGHT, tr("TIP_REROLL_PICKING")))
	elif not usable:
		rows.append(InfoPanel.row(_icon, CircleButton.ICON_DISABLED, tr("TIP_REROLL_UNAVAILABLE")))
	_button.apply({
		"title": tr("TIP_ABILITY_TITLE") % [tr("BTN_REROLL"), tr("TIP_REROLL_LEFT") % left],
		"rows": rows,
		"badge": str(left),
		"enabled": usable or picking,
		"highlighted": picking,
		"pulse": picking,
		"progress": float(left) / total if total > 0 else 0.0,
		"icon_color": _icon_color,
	})
	if visible:
		return
	visible = true
	_place()
	_button.scale = Vector2.ONE * 0.6
	_button.modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_button, "scale", Vector2.ONE, Anim.t(0.35)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_button, "modulate:a", 1.0, Anim.t(0.15))


func hide_button() -> void:
	visible = false


## Right of the dice row, one button in from the edge (the edge one is "enemies go first", TurnOrderPrompt).
func _place() -> void:
	var screen := get_viewport().get_visible_rect().size
	var size := _button.custom_minimum_size
	_button.position = Vector2(screen.x - MARGIN - size.x * 2.0 - GAP, screen.y * row_y - size.y / 2.0)
