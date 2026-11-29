class_name WardBehaviour
extends BossBehaviour

## Shields its allies: each turn it moves to the tile within its move that is next to the most other enemies (closest
## to the player on a tie, staying put if that's as good), gives each enemy next to it [member amount] ice shield (up to
## [member cap]), then attacks if it can reach the player. With no allies left it fights like any enemy.

@export var amount: int = 2
@export var cap: int = 3


func take_turn(turn: TurnController, enemy: Enemy) -> void:
	var gone: Array[BoardPiece] = []
	var taken: Array[int] = []
	var allies := _allies(turn.board, enemy, gone)
	if allies.is_empty():
		await turn.standard_enemy_turn(enemy)
		return
	var path := plan(turn.board, enemy, turn.player.tile_id, allies, gone, taken)
	if path.size() > 0:
		await enemy.move_along(path)
	var warded := false
	for ally in _allies(turn.board, enemy, gone):
		if Hex.distance(Hex.coords(ally.tile_id), Hex.coords(enemy.tile_id)) == 1 and ally.add_shield(amount, cap) > 0:
			warded = true
	if warded:
		enemy.popup(tr("POPUP_WARD"), Color(0.6, 0.85, 1.0))
		await turn.get_tree().create_timer(Anim.t(0.4)).timeout
	await turn.enemy_strikes(enemy)


func forecast(turn: TurnController, enemy: Enemy, intent: EnemyIntent) -> void:
	var allies := _allies(turn.board, enemy, intent.ignored)
	if allies.is_empty():
		turn.forecast_standard(enemy, intent)
		return
	intent.path = plan(turn.board, enemy, intent.target, allies, intent.ignored, intent.blocked)
	intent.strikes = intent.attacks if enemy.data.has_attack() and enemy.can_hit(intent.target, intent.end_tile()) else 0
	var near := allies.filter(func(ally: Enemy): return Hex.distance(Hex.coords(ally.tile_id), Hex.coords(intent.end_tile())) == 1)
	if near.size() > 0:
		intent.note = tr("INTENT_NOTE_WARDS") % amount


## Tiles to move through to the spot next to the most of [allies], ties to the one nearest [target], then the least
## movement. Empty to stay put.
func plan(board: Board, enemy: Enemy, target: int, allies: Array[Enemy], ignored: Array[BoardPiece], blocked: Array[int]) -> Array[int]:
	var ctx := MoveContext.new(enemy.tile_id, enemy.data.move, board.move_cost, enemy)
	ctx.ignored = ignored
	ctx.blocked = blocked
	var options := board.find_reachable(ctx)
	options.append(enemy.tile_id)
	var target_cell := Hex.coords(target)
	var best := enemy.tile_id
	var best_score := -INF
	for tile_id in options:
		var cell := Hex.coords(tile_id)
		var next_to := allies.filter(func(ally: Enemy): return Hex.distance(Hex.coords(ally.tile_id), cell) == 1).size()
		var cost: int = ctx.costs.get(tile_id, 0)
		var score: float = next_to * 100.0 - Hex.distance(cell, target_cell) - cost * 0.1
		if score > best_score or (score == best_score and tile_id < best):
			best = tile_id
			best_score = score
	if best == enemy.tile_id:
		var stay: Array[int] = []
		return stay
	return ctx.path_to(best)


## Other living enemies on the board, leaving out [ignored] (pieces gone by the time it acts, in a forecast).
static func _allies(board: Board, enemy: Enemy, ignored: Array[BoardPiece]) -> Array[Enemy]:
	var allies: Array[Enemy] = []
	for other in board.get_enemies():
		if other != enemy and not other.is_dead() and not ignored.has(other):
			allies.append(other)
	return allies
