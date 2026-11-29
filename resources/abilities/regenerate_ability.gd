class_name RegenerateAbility
extends Ability

## Passive: the player heals [member amount] at the end of each round – every round if [member always], otherwise only
## rounds they took no damage in (a heal cures poison instead).

@export var amount: int = 1
@export var always: bool = false


func round_heal(damage_taken: int) -> int:
	return amount if always or damage_taken == 0 else 0
