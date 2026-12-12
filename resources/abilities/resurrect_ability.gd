class_name ResurrectAbility
extends Ability

## Active action: brings a fallen party member back with [member health_share] of their max health, on their ghost's
## tile or the nearest free one (TurnController.resurrect).

@export var health_share: float = 0.5


func _init() -> void:
	active = true
	use = Use.ACTION


func can_perform(turn: TurnController) -> bool:
	return not turn.fallen_members().is_empty()


func perform(turn: TurnController) -> void:
	await turn.resurrect(health_share)
