class_name MovementBonusAbility
extends Ability

## Passive: strengthens the movement modifiers every character has - momentum (an attack straight after moving far
## enough hits harder) and standing firm (extra defence against hits while the player has barely moved this turn).

## Added to the momentum bonus, and to the tiles it needs (negative: fewer)
@export var momentum_bonus: int = 0
@export var momentum_tiles: int = 0
## Added to the standing-firm defence bonus
@export var steady_bonus: int = 0


func momentum_bonus_change() -> int:
	return momentum_bonus


func momentum_tiles_change() -> int:
	return momentum_tiles


func steady_bonus_change() -> int:
	return steady_bonus
