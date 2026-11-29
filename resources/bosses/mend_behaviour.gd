class_name MendBehaviour
extends BossBehaviour

## Has no attack and keeps as far from the player as it can: each turn it moves to the tile within its move furthest
## from them, preferring one from which a wounded ally is within [member reach] (line of sight), then heals the most
## wounded ally in reach by [member amount]. Never heals itself.

@export var amount: int = 2
@export var reach: int = 4


func take_turn(turn: TurnController, enemy: Enemy) -> void:
	var gone: Array[BoardPiece] = []
	var taken: Array[int] = []
	var path := plan(turn.board, enemy, turn.player.tile_id, gone, taken)
	if path.size() > 0:
		await enemy.move_along(path)
	var patient := patient_from(turn.board, enemy, enemy.tile_id, gone)
	if patient:
		var arc := await turn.board.show_attack_arc(enemy, patient)
		enemy.popup(tr("POPUP_HEAL"), Color(0.4, 1.0, 0.45))
		patient.heal(amount)
		await turn.get_tree().create_timer(Anim.t(0.4)).timeout
		if arc:
			arc.fade_out()


## Health as the plan leaves it decides who is wounded.
func forecast(turn: TurnController, enemy: Enemy, intent: EnemyIntent) -> void:
	intent.path = plan(turn.board, enemy, intent.target, intent.ignored, intent.blocked, intent.plan)
	var patient := patient_from(turn.board, enemy, intent.end_tile(), intent.ignored, intent.plan)
	if patient:
		intent.note = tr("INTENT_NOTE_HEALS") % [patient.data.display_name, amount]


## Tiles to move through to the spot furthest from [target] - one with a wounded ally in reach if there is any - least
## movement on ties. Empty to stay put.
func plan(board: Board, enemy: Enemy, target: int, ignored: Array[BoardPiece], blocked: Array[int], sim: TurnState = null) -> Array[int]:
	var ctx := MoveContext.new(enemy.tile_id, enemy.data.move, board.move_cost, enemy)
	ctx.ignored = ignored
	ctx.blocked = blocked
	var options := board.find_reachable(ctx)
	options.append(enemy.tile_id)
	var target_cell := Hex.coords(target)
	var best := enemy.tile_id
	var best_score := -INF
	for tile_id in options:
		var cost: int = ctx.costs.get(tile_id, 0)
		var score: float = Hex.distance(Hex.coords(tile_id), target_cell) - cost * 0.01
		if patient_from(board, enemy, tile_id, ignored, sim):
			score += 100.0
		if score > best_score or (score == best_score and tile_id < best):
			best = tile_id
			best_score = score
	if best == enemy.tile_id:
		var stay: Array[int] = []
		return stay
	return ctx.path_to(best)


## The ally (not [enemy] itself) missing the most health within [member reach] of [from_tile] with line of sight, or
## null. [sim]: health as a planned turn leaves it.
func patient_from(board: Board, enemy: Enemy, from_tile: int, ignored: Array[BoardPiece], sim: TurnState = null) -> Enemy:
	var best: Enemy = null
	var best_missing := 0
	for other in board.get_enemies():
		if other == enemy or ignored.has(other):
			continue
		var hp: int = sim.enemy_hp.get(other, other.hp) if sim else other.hp
		var missing := other.base.hp - hp
		if hp <= 0 or missing <= 0 or not board.in_attack_range(from_tile, other.tile_id, reach):
			continue
		if missing > best_missing:
			best = other
			best_missing = missing
	return best
