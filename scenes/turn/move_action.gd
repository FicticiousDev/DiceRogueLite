class_name MoveAction
extends PlannedAction

## Move the player to a tile using the combined value of one or more movement dice. If all of them have a
## teleport symbol the player blinks there instead (range by line of sight, terrain ignored); mixed with
## normal movement dice the teleport is lost. If all of them have a charge symbol instead, the player charges along a
## straight line (terrain ignored), hitting each enemy passed for [constant TurnController.CHARGE_DAMAGE]
## ([method TurnController.resolve_charge]). Knockback and pins aren't simulated: the plan keeps enemies where they
## stand.

var target: int
## Tiles walked, recalculated from the simulated start position each time the plan changes
var path: Array[int] = []
var teleport: bool = false
var charge: bool = false
## Tiles the move covers, for momentum and standing firm: the path walked or charged, or a teleport's distance
var tiles: int = 0
var _detail: String = ""


func _init(move_dice: Array[int], target_id: int) -> void:
	dice = move_dice.duplicate()
	target = target_id


func simulate(state: TurnState, turn: TurnController) -> bool:
	var ctx := turn.move_context(state, dice)
	teleport = ctx.teleport
	charge = ctx.charge
	if not turn.board.find_reachable(ctx).has(target):
		return false
	_detail = turn.move_breakdown(dice, ctx, target)
	path = ctx.path_to(target)
	tiles = Hex.distance(Hex.coords(state.player_tile), Hex.coords(target)) if teleport else path.size()
	var notes: PackedStringArray = [_detail]
	if charge:
		var damage := TurnController.CHARGE_DAMAGE
		for enemy in turn.charge_victims(path):
			if not state.is_alive(enemy):
				continue
			state.hurt(enemy, damage)
			notes.append("%s %s" % [enemy.data.display_name, tr("NOTE_KILLED") if not state.is_alive(enemy) else "-%d" % damage])
	notes.append_array(turn.movement_notes(state, tiles))
	_detail = " · ".join(notes)
	state.add_moved(tiles)
	state.player_tile = target
	state.used_dice.append_array(dice)
	return true


func resolve(turn: TurnController) -> void:
	if teleport:
		await turn.player.teleport_to(target)
		SaveManager.run_data.count(&"teleport")
	elif charge:
		await turn.resolve_charge(path)
	else:
		await turn.player.move_along(path)
	turn.note_moved(tiles)


func describe(turn: TurnController) -> String:
	var verb := tr("PLAN_TELEPORT") if teleport else tr("PLAN_CHARGE") if charge else tr("PLAN_MOVE")
	return "%s %d  →  %s" % [verb, turn.dice_value(dice), Hex.coords(target)]


func detail(_turn: TurnController) -> String:
	return _detail


func kind() -> DieFace.Category:
	return DieFace.Category.MOVE


func target_tile() -> int:
	return target
