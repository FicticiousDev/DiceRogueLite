extends Resource
class_name RunData

## Data relevant to the current run
@export var character_id: String
@export var gold: int = 0
## Map index of the level whose bank has been used (one transaction per visit), or -1
@export var bank_used_at: int = -1
## Face upgrades bought in shops this run: each makes the next one dearer (ShopStock.price)
@export var upgrades_bought: int = 0
@export var health: int = 6
@export var max_health: int = 6
## Most dice the pool can hold; each boss but the last raises it (Run.boss_max_dice)
@export var max_dice: int = 7
@export var items: Array[String] = []
## Die type ids of the pool. Change it through [method add_die], [method replace_die] and [method remove_die], which keep
## [member die_upgrades] in step
@export var dice: Array[String] = []
## Face upgrades of each pool die, in pool order: Vector2i(face index, Symbol.Type added) each (DieType.with_upgrades).
## For this run only; the character's permanent upgrades are copied in when it starts
@export var die_upgrades: Array[Array] = []
## Equipped item ids by slot (see [constant SLOTS]); "" for an empty slot
@export var equipment: Array[String] = ["", "", "", ""]

## The run's level graph, generated up front (see RunMap)
@export var map: Array[Dictionary] = []
## Map indices of the levels entered, in order; the last is the current level
@export var path: Array = []

## Stats for the run end summary, added to ProgressionData when the run ends. Kept here rather than in
## ProgressionData so a level resumed from its checkpoint doesn't count twice.
@export var turns: int = 0
@export var levels_cleared: int = 0
@export var enemies_defeated: int = 0
@export var bosses_defeated: int = 0
@export var gold_earned: int = 0
@export var gold_spent: int = 0
@export var damage_dealt: int = 0
@export var damage_received: int = 0
## Player attacks that crit
@export var crits: int = 0
## Enemy attacks that missed the player
@export var misses: int = 0
## Dice added to the pool (awards, chests; swaps included)
@export var dice_obtained: int = 0
## Face upgrades applied this run
@export var dice_upgraded: int = 0
## Items equipped from loot (replacements included)
@export var items_obtained: int = 0
## Counts kept for unlock challenges (UnlockChallenge.stat), by name: "stun", "ranged_kill", "boss_defeated:<boss id>"...
## Added to ProgressionData.counters when the run ends
@export var counters: Dictionary = {}

## Set whenever a count or stat a challenge may use changes, so the run can check for completed challenges
var progress_changed: bool = false


## The slot type of each equipment slot: 1 armour, 1 boots, 2 charms.
const SLOTS: Array[int] = [EquipmentData.Slot.ARMOUR, EquipmentData.Slot.BOOTS, EquipmentData.Slot.CHARM, EquipmentData.Slot.CHARM]


## Equipped items, in slot order (empty slots skipped).
func equipped() -> Array[EquipmentData]:
	var result: Array[EquipmentData] = []
	for id in equipment:
		if id != "":
			var item: EquipmentData = Database.get_content("equipment", id)
			if item:
				result.append(item)
	return result


## Item in slot [index], or null.
func item_in(index: int) -> EquipmentData:
	return Database.get_content("equipment", equipment[index]) if index < equipment.size() and equipment[index] != "" else null


## Slots [item] can go in.
static func slots_for(item: EquipmentData) -> Array[int]:
	var result: Array[int] = []
	for i in SLOTS.size():
		if SLOTS[i] == item.slot:
			result.append(i)
	return result


## Puts [item] in slot [index], replacing what was there. Maximum health follows the items' bonuses; gaining a bonus
## also heals by it, losing one never takes health below 1.
func equip(item: EquipmentData, index: int) -> void:
	equipment.resize(SLOTS.size())
	var old := item_in(index)
	if old:
		max_health -= old.max_hp
	equipment[index] = String(item.id)
	max_health += item.max_hp
	health = clampi(health + maxi(item.max_hp, 0), 1, max_health)


# ===========================================================================================================================================
# Dice pool
# ===========================================================================================================================================


## The pool die at [index] as it rolls: its type with its face upgrades.
func die_type(index: int) -> DieType:
	var type: DieType = Database.get_content("dice", StringName(dice[index]))
	return type.with_upgrades(upgrades_of(index)) if type else null


## Every pool die as it rolls, in pool order.
func pool_types() -> Array[DieType]:
	var types: Array[DieType] = []
	for i in dice.size():
		types.append(die_type(i))
	return types


## Face upgrades of the pool die at [index].
func upgrades_of(index: int) -> Array:
	return die_upgrades[index] if index < die_upgrades.size() else []


## Sets the pool to [ids], with no face upgrades.
func set_dice(ids: Array) -> void:
	dice.assign(ids)
	die_upgrades.clear()
	_sync_upgrades()


func add_die(id: String, upgrades: Array = []) -> void:
	_sync_upgrades()
	dice.append(id)
	die_upgrades.append(upgrades.duplicate())


## Puts [id] in place of the die at [index] (its upgrades are lost), so pool indices stay put.
func replace_die(index: int, id: String) -> void:
	_sync_upgrades()
	dice[index] = id
	die_upgrades[index] = []


func remove_die(index: int) -> void:
	_sync_upgrades()
	dice.remove_at(index)
	die_upgrades.remove_at(index)


## Adds one [symbol] to face [face] of the pool die at [index].
func upgrade_die(index: int, face: int, symbol: Symbol.Type) -> void:
	_sync_upgrades()
	# A new list rather than appending, in case a checkpoint shares the old one
	die_upgrades[index] = upgrades_of(index) + [Vector2i(face, symbol)]
	dice_upgraded += 1
	progress_changed = true


## One upgrade list per die (saves from before face upgrades have none).
func _sync_upgrades() -> void:
	while die_upgrades.size() < dice.size():
		die_upgrades.append([])
	if die_upgrades.size() > dice.size():
		die_upgrades.resize(dice.size())


## Adds [amount] to the counter [key] (see [member counters]).
func count(key: StringName, amount: int = 1) -> void:
	counters[String(key)] = int(counters.get(String(key), 0)) + amount
	progress_changed = true


## Adds [amount] gold, counting it as earned.
func add_gold(amount: int) -> void:
	gold += amount
	gold_earned += amount
	progress_changed = true


## Takes [amount] gold, counting it as spent (shops).
func spend_gold(amount: int) -> void:
	gold -= amount
	gold_spent += amount
