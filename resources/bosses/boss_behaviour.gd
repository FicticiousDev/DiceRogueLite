class_name BossBehaviour
extends Resource

## A boss's unique rules (set on [member EnemyData.behaviour]), also used by the biomes' specialised enemies. One
## resource is shared by every copy of the enemy, so it holds no state: anything that changes during the fight lives on
## the [Enemy]. Override only the hooks the enemy needs; the defaults are an ordinary enemy.


## The level has started: the boss (and its starting minions) are on the board.
func setup(_boss: Enemy, _board: Board) -> void:
	pass


## The boss's turn in the enemy phase, in place of the usual move and attack. Awaitable.
func take_turn(turn: TurnController, boss: Enemy) -> void:
	await turn.standard_enemy_turn(boss)


## Fills in [intent] with what the boss is expected to do in its next turn, for the planning preview. Must not change
## anything. The default forecasts an ordinary enemy's turn ([method TurnController.forecast_standard]).
func forecast(turn: TurnController, boss: Enemy, intent: EnemyIntent) -> void:
	turn.forecast_standard(boss, intent)


## The boss lost health ([hp_before] is what it had). Runs before it retaliates. Awaitable.
func on_damaged(_turn: TurnController, _boss: Enemy, _hp_before: int) -> void:
	pass


## The enemy phase is over (each round). Awaitable.
func end_of_round(_turn: TurnController, _boss: Enemy) -> void:
	pass


## The piece has just been killed, before its death plays out (it's still on its tile). Awaitable.
func on_death(_turn: TurnController, _boss: Enemy) -> void:
	pass


## What its death would set off, for the turn plan when a planned attack kills it, or "".
func death_note(_boss: Enemy) -> String:
	return ""


## How many of [data]'s health segment boundaries lie between [before] and [after] health, i.e. segments emptied
## (the last segment has no boundary after it).
static func segments_emptied(data: EnemyData, before: int, after: int) -> int:
	var count := 0
	for k in range(1, data.segments):
		var boundary := data.hp * (data.segments - k) / data.segments
		if before > boundary and after <= boundary:
			count += 1
	return count
