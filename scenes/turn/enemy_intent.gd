class_name EnemyIntent
extends RefCounted

## What an enemy is expected to do in the coming enemy turn if the plan plays out as it stands (see
## TurnController.forecast_enemy_turn); bosses fill it in through BossBehaviour.forecast. A forecast, not a promise:
## misses, crits, knockbacks and the player's blocks aren't predicted.

enum Skip { NONE, STUNNED, RESTING }

var enemy: Enemy
## The plan's simulated end state (health, statuses, strikes back)
var plan: TurnState
## The board as the enemy will find it on its turn: the player's tile, pieces gone from where they stand now (dead, or
## moved by an enemy acting earlier), and tiles taken by pieces that will have moved there. Shared by every intent of
## one forecast
var target: int
var ignored: Array[BoardPiece] = []
var blocked: Array[int] = []

var skip: Skip = Skip.NONE
## Attacks it has for its turn (after strikes back), and the damage of each before crits and blocks
var attacks: int = 0
var damage: int = 0
## Tiles it moves through (excluding its own); [member blinks]: it gets there without walking (a dive, a teleport)
var path: Array[int] = []
var blinks: bool = false
## Attacks it is expected to make on the player
var strikes: int = 0
## Tiles an area attack hits (a charge, a flame burst, an avalanche) and its damage to whatever stands there
var area: Array[int] = []
var area_damage: int = 0
## Localised name of a special move for the turn plan (INTENT_NOTE_* key, translated), or ""
var note: String = ""


func _init(piece: Enemy, sim: TurnState, player_tile: int, gone: Array[BoardPiece], taken: Array[int]) -> void:
	enemy = piece
	plan = sim
	target = player_tile
	ignored = gone
	blocked = taken


## Tile it ends its move on.
func end_tile() -> int:
	return path.back() if path.size() > 0 else enemy.tile_id


## Most damage it can deal the player: every strike landing, plus its area attack if the player stands in it, each hit
## less [block] (standing firm).
func max_damage(block: int = 0) -> int:
	return strikes * maxi(damage - block, 0) + (maxi(area_damage - block, 0) if area.has(target) else 0)
