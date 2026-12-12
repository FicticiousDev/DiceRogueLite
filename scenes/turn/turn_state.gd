class_name TurnState
extends RefCounted

## Simulated state while planning. Rebuilt from the start of the turn and run through the planned actions
## in order whenever the plan changes. Each party member has its own tile, movement and attack count; [member actor]
## is the member the next simulated action is for, and the per-member properties ([member player_tile],
## [member moved], [member moved_since_attack], [member attacks]) read and write that member's.

## Party member the per-member properties refer to
var actor: Player
## Simulated tile of each living party member
var tiles: Dictionary[Player, int] = {}
var player_tile: int:
	get: return tiles.get(actor, -1)
	set(value): tiles[actor] = value
## Pool indices spent by planned actions
var used_dice: Array[int] = []
var enemy_hp: Dictionary[Enemy, int] = {}
var enemy_shield: Dictionary[Enemy, int] = {}
var enemy_defence: Dictionary[Enemy, int] = {}
## Enemies attacked this turn (they don't act in the enemy turn)
var attacked: Array[Enemy] = []
## One entry per strike an enemy makes back during the plan; each uses up one of its attacks in the enemy turn
var retaliated: Array[Enemy] = []
## Active ability uses left (ability id -> uses; a charge active has 1 while charged)
var uses: Dictionary = {}
## Effects lasting the rest of the turn (see Ability.grants_boosts)
var boosts: Array[StringName] = []
## Enemies the plan sets on fire
var burning: Array[Enemy] = []
## Inactive enemies the plan wakes by entering their room or hitting one of them, and guarding enemies it hits, which
## then leave their room (TurnController._simulate_wake)
var woken: Array[Enemy] = []
var released: Array[Enemy] = []
## Enemies that are stunned (no actions until the next round) / poisoned
var stunned: Array[Enemy] = []
var poisoned: Array[Enemy] = []
## Attacks planned so far this turn, per member
var attacks_by: Dictionary[Player, int] = {}
var attacks: int:
	get: return attacks_by.get(actor, 0)
	set(value): attacks_by[actor] = value
## Tiles each member has moved this turn, and since their last attack (TurnController momentum and standing firm)
var moved_by: Dictionary[Player, int] = {}
var moved_since_attack_by: Dictionary[Player, int] = {}
var moved: int:
	get: return moved_by.get(actor, 0)
	set(value): moved_by[actor] = value
var moved_since_attack: int:
	get: return moved_since_attack_by.get(actor, 0)
	set(value): moved_since_attack_by[actor] = value


## [party]: the living members (their tiles as they stand); the first is the actor until it's set.
func _init(party: Array[Player] = [], enemies: Array[Enemy] = []) -> void:
	for member in party:
		tiles[member] = member.tile_id
	actor = party[0] if party.size() > 0 else null
	for enemy in enemies:
		enemy_hp[enemy] = enemy.hp
		enemy_shield[enemy] = enemy.shield
		enemy_defence[enemy] = enemy.defence
		if enemy.stunned:
			stunned.append(enemy)
		if enemy.poisoned:
			poisoned.append(enemy)
		if enemy.burn > 0:
			burning.append(enemy)


func copy() -> TurnState:
	var state := TurnState.new()
	state.actor = actor
	state.tiles = tiles.duplicate()
	state.used_dice = used_dice.duplicate()
	state.enemy_hp = enemy_hp.duplicate()
	state.enemy_shield = enemy_shield.duplicate()
	state.enemy_defence = enemy_defence.duplicate()
	state.attacked = attacked.duplicate()
	state.retaliated = retaliated.duplicate()
	state.uses = uses.duplicate()
	state.stunned = stunned.duplicate()
	state.poisoned = poisoned.duplicate()
	state.attacks_by = attacks_by.duplicate()
	state.moved_by = moved_by.duplicate()
	state.moved_since_attack_by = moved_since_attack_by.duplicate()
	state.boosts = boosts.duplicate()
	state.burning = burning.duplicate()
	state.woken = woken.duplicate()
	state.released = released.duplicate()
	return state


## Damage to [enemy]: defence takes it first (armour piercing bypasses it), then the ice shield ([shield_multiplier]
## per point), health the rest.
func hurt(enemy: Enemy, amount: int, shield_multiplier: int = 1) -> void:
	var defence: int = enemy_defence.get(enemy, 0)
	var shield: int = enemy_shield.get(enemy, 0)
	var past := Enemy.past_defence(defence, amount, shield_multiplier)
	enemy_defence[enemy] = defence - Enemy.defence_loss(defence, amount, shield_multiplier)
	enemy_shield[enemy] = shield - Enemy.shield_loss(shield, past, shield_multiplier)
	enemy_hp[enemy] -= Enemy.through_shield(shield, past, shield_multiplier)


func is_alive(enemy: Enemy) -> bool:
	return enemy_hp.get(enemy, 0) > 0


## Enemies killed by planned attacks, so movement can pass through their tiles.
func dead_enemies() -> Array[BoardPiece]:
	var dead: Array[BoardPiece] = []
	for enemy in enemy_hp:
		if enemy_hp[enemy] <= 0:
			dead.append(enemy)
	return dead


## The actor moved [tiles] tiles.
func add_moved(tiles: int) -> void:
	moved += tiles
	moved_since_attack += tiles


## Tiles taken by party members other than [member] (where the plan has them), for movement searches.
func other_tiles(member: Player) -> Array[int]:
	var taken: Array[int] = []
	for other in tiles:
		if other != member:
			taken.append(tiles[other])
	return taken
