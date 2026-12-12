class_name HealAction
extends PlannedAction

## Heal [target] by the combined value of one or more heal dice (a heal cures poison instead, see
## TurnController.heal_player). Only the Healer's own heal dice reach other members, within their heal range
## (TurnController.heal_range); any other heal die heals the member using it.

var target: Player


func _init(heal_dice: Array[int], member: Player) -> void:
	dice = heal_dice.duplicate()
	target = member


func simulate(state: TurnState, turn: TurnController) -> bool:
	if target == null or not turn.heal_targets(state, dice).has(target):
		return false
	state.used_dice.append_array(dice)
	return true


func resolve(turn: TurnController) -> void:
	if target.dead:
		return
	await turn.resolve_heal(target, turn.dice_value(dice))


func describe(turn: TurnController) -> String:
	return tr("PLAN_HEAL") % [turn.dice_value(dice), target.character.display_name]


func detail(turn: TurnController) -> String:
	return turn.dice_sum_text(dice)
