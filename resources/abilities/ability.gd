class_name Ability
extends Resource

## Base for character abilities, equipment and later enemy abilities. Passives are always on; actives are used when
## the player chooses - a limited number of times per level ([member uses_per_level], items), or whenever they're
## charged ([member charge_cost], characters). The turn system runs every ability (character and equipped items, see
## TurnController.abilities) through each hook; actives only take effect when [use_active] is set.
## A new ability is a subclass overriding the hooks it needs; items and characters list them as sub-resources.

## How an active ability is used
enum Use { ATTACK, BLOCK, ACTION, MOVE }

## Button icons for actives are found by id: ICON_DIR/<id>.png, else the placeholder
const ICON_DIR: String = "res://assets/ui/icons/abilities/"
const ICON_PLACEHOLDER: String = "res://icon.png"

@export var id: StringName
## Localised name and description. The keys are ABILITY_<ID>_NAME / ABILITY_<ID>_DESC (localisation/strings.csv).
## Descriptions read "Prefix: effect" (see AbilityAction.describe), so translations must keep the ": " separator
var display_name: String:
	get: return tr("ABILITY_%s_NAME" % String(id).to_upper())
var description: String:
	get: return tr("ABILITY_%s_DESC" % String(id).to_upper())
@export var active: bool = false
## Every active has a button beside the dice row (AbilityBar). ATTACK: armed while planning, applies to the next
## attack the player plans. BLOCK: pressed while the block prompt is up, when the player is hit. ACTION: added to the
## turn plan as its own step and played out with the plan ([method perform]). MOVE: armed while planning, then a tile
## is chosen (see DashAbility).
@export var use: Use = Use.ATTACK
## For actives: uses per level (when [member charge_cost] is 0)
@export var uses_per_level: int = 0
## For actives: charge needed to use it again once used. Every completed turn adds 1 charge, plus 1 per symbol left
## unused on the dice (TurnController.charge_gain). Charged when a level starts. 0: limited by [member uses_per_level]
## instead
@export var charge_cost: int = 0


## The ability's button icon (see [constant ICON_DIR]).
func get_icon() -> Texture2D:
	var path := ICON_DIR + String(id) + ".png"
	return load(path) if ResourceLoader.exists(path) else load(ICON_PLACEHOLDER)


## A rolled die once the row forms. Returns true if it changed the result (the face is redrawn).
func modify_result(_result: DieResult) -> bool:
	return false


## The player's attack, before damage is read. [use_active] is true if the player spent this active on it.
func modify_attack(_ctx: AttackContext, _use_active: bool) -> void:
	pass


## An attack on the player, after the enemy's roll.
func modify_incoming_attack(_ctx: AttackContext) -> void:
	pass


## A player movement search, before it runs.
func modify_move(_ctx: MoveContext) -> void:
	pass


## Re-rolls added to the ones every turn starts with (TurnController.REROLLS_PER_TURN).
func extra_rerolls() -> int:
	return 0


## True if the player always strikes before enemies that attack first.
func strikes_first() -> bool:
	return false


## Extra dice rolled with the pool every turn (e.g. a fixed defence 1 die from armour).
func extra_dice() -> Array[DieType]:
	return []


## True if the player can't be given [status] (&"stun" or &"poison").
func prevents_status(_status: StringName) -> bool:
	return false


## ACTION actives: plays the ability out for the player. Awaitable.
func perform(_turn: TurnController) -> void:
	pass


## ACTION actives: false while there's nothing to use it on (a resurrection with nobody fallen).
func can_perform(_turn: TurnController) -> bool:
	return true


## True if the member always dodges the first attack aimed at them each round.
func dodges_first_attack() -> bool:
	return false


## ACTION actives: true if it removes a stun - offered when the player would lose a turn to one.
func cures_stun() -> bool:
	return false


## How much the player heals at the end of a round in which they took [param damage_taken] damage.
func round_heal(_damage_taken: int) -> int:
	return 0


## Added to the attack range of every ranged enemy (never below 1).
func enemy_range_change() -> int:
	return 0


## Multiplies the chance of every enemy attack missing the player.
func miss_chance_multiplier() -> float:
	return 1.0


## Added to the momentum bonus (TurnController.MOMENTUM_BONUS: an attack straight after enough movement hits harder).
func momentum_bonus_change() -> int:
	return 0


## Added to the tiles of movement momentum needs (TurnController.MOMENTUM_TILES).
func momentum_tiles_change() -> int:
	return 0


## Added to the standing-firm bonus (TurnController.STEADY_BONUS: extra defence against hits while the player has
## barely moved this turn).
func steady_bonus_change() -> int:
	return 0


## BLOCK actives: true if the hit is sent on to enemies next to the player rather than just blocked (RedirectAbility).
func redirects() -> bool:
	return false


## ACTION and MOVE actives: effects that last the rest of the turn once used: &"pierce" (every attack ignores
## defence) or &"crit" (the next attack crits its highest die).
func grants_boosts() -> Array[StringName]:
	return []
