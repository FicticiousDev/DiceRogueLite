class_name WarlordBehaviour
extends BossBehaviour

## Closes in like an ordinary enemy, then every attack in its own turn knocks the player [member knockback] tiles
## directly away (blocked hits too) and, while its move lasts, it steps in after them to strike again
## ([method TurnController.enemy_knockback_strikes]). A player with no room behind them is pinned and takes more. If it
## can't reach the player at all it throws a single attack from up to [member throw_range] tiles instead.


@export var knockback: int = 1
@export var throw_range: int = 3


## Closes in and attacks as usual, each hit knocking the player back; out of reach it throws once instead.
func forecast(turn: TurnController, boss: Enemy, intent: EnemyIntent) -> void:
	turn.forecast_standard(boss, intent)
	if intent.strikes > 0:
		if knockback > 0:
			intent.note = tr("INTENT_NOTE_KNOCKBACK")
	elif intent.attacks > 0 and turn.board.in_attack_range(intent.end_tile(), intent.target, maxi(throw_range - boss.range_reduction, 1)):
		intent.strikes = 1
		intent.note = tr("INTENT_NOTE_THROW")


func take_turn(turn: TurnController, boss: Enemy) -> void:
	var path := EnemyAI.find_path(boss, turn.board, turn.player.tile_id)
	var spent := 0
	for tile_id in path:
		spent += turn.board.move_cost(tile_id)
	if path.size() > 0:
		await boss.move_along(path)
	var strikes := turn.strikes_left(boss)
	if strikes == 0:
		return
	# Whoever it can reach now, if not the one it went for
	turn.aim_hittable(boss)
	var made := await turn.enemy_knockback_strikes(boss, strikes, knockback, boss.data.move - spent)
	if made == 0:
		await turn.enemy_throw(boss, throw_range)
