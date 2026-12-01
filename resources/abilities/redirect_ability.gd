class_name RedirectAbility
extends Ability

## Active (block prompt): any hit on the player is sent on to up to [member targets] random enemies next to them
## instead. Each takes the hit as rolled, times [member multiplier]; their own defence applies. Only offered with an
## enemy next to the player.

@export var multiplier: int = 2
@export var targets: int = 3


func _init() -> void:
	active = true
	use = Use.BLOCK


func redirects() -> bool:
	return true
