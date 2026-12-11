class_name RerollPrompt
extends CanvasLayer

## Centre-screen prompt at the start of the turn, once the dice are in the row: pick the dice to roll again
## (see [method TurnController._start_reroll_pick]). Its one button reads CONTINUE until a die is picked, then RE-ROLL.
## Doesn't block the mouse outside the panel, so the dice in the row can still be clicked.

signal pressed

@onready var panel: PanelContainer = %Panel
@onready var left_label: Label = %Left
@onready var button: Button = %Button

var _tween: Tween


func _ready() -> void:
	button.pressed.connect(pressed.emit)


## Pops the prompt in with [left] re-rolls left this turn and nothing picked.
func show_prompt(left: int) -> void:
	left_label.text = tr("REROLL_LEFT_ONE") if left == 1 else tr("REROLL_LEFT_MANY") % left
	set_picked(0)
	visible = true
	panel.pivot_offset = panel.size / 2.0
	panel.scale = Vector2.ONE * 0.6
	panel.modulate.a = 0.0
	_start_tween()
	_tween.tween_property(panel, "scale", Vector2.ONE, Anim.t(0.4)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(panel, "modulate:a", 1.0, Anim.t(0.2))


## [count] dice picked: CONTINUE with none, RE-ROLL (count) otherwise.
func set_picked(count: int) -> void:
	button.text = tr("BTN_REROLL_VALUE") % count if count > 0 else tr("BTN_CONTINUE")


func hide_prompt() -> void:
	_start_tween()
	_tween.tween_property(panel, "scale", Vector2.ONE * 0.7, Anim.t(0.15)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	_tween.tween_property(panel, "modulate:a", 0.0, Anim.t(0.15))
	_tween.chain().tween_callback(hide)


## Replaces any show / hide still playing, so a quick hide-then-show can't end hidden.
func _start_tween() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true)
