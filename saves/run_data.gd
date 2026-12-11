extends Resource
class_name RunData

## Data relevant to the current run

## Characters played at once
const PARTY_SIZE: int = 2
## Equipment slots each party member has (see [constant SLOTS])
const SLOTS_PER_MEMBER: int = 4

## Character ids of the party, in order (member 0 is shown on the left)
@export var party: Array[String] = []
@export var gold: int = 0
## Map index of the level whose bank has been used (one transaction per visit), or -1
@export var bank_used_at: int = -1
## Face upgrades bought in shops this run: each makes the next one dearer (ShopStock.price)
@export var upgrades_bought: int = 0
## Health and max health of each party member, in party order
@export var party_health: Array[int] = []
@export var party_max_health: Array[int] = []
## Most dice the pool can hold; each boss but the last raises it (Run.boss_max_dice)
@export var max_dice: int = 7
@export var items: Array[String] = []
## Die type ids of the pool. Change it through [method add_die], [method replace_die] and [method remove_die], which keep
## [member die_upgrades] in step
@export var dice: Array[String] = []
## Face upgrades of each pool die, in pool order: Vector2i(face index, Symbol.Type added) each (DieType.with_upgrades).
## For this run only; the characters' permanent upgrades are copied in when it starts
@export var die_upgrades: Array[Array] = []
## Owner of each pool die, in pool order: the party member whose own die it is (it can never leave the pool, and its
## result only ever goes to that member), or -1 for a shared die
@export var die_owners: Array[int] = []
## Equipped item ids by slot, [constant SLOTS_PER_MEMBER] per party member in party order (see [constant SLOTS]);
## "" for an empty slot
@export var equipment: Array[String] = []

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


## The slot type of each of a member's equipment slots: 1 armour, 1 boots, 2 charms.
const SLOTS: Array[int] = [EquipmentData.Slot.ARMOUR, EquipmentData.Slot.BOOTS, EquipmentData.Slot.CHARM, EquipmentData.Slot.CHARM]


# ===========================================================================================================================================
# Party
# ===========================================================================================================================================


## Character of party member [member], or null.
func character(member: int) -> CharacterData:
	return Database.get_content("characters", StringName(party[member])) if member >= 0 and member < party.size() else null


func health(member: int) -> int:
	return party_health[member] if member < party_health.size() else 0


func max_health(member: int) -> int:
	return party_max_health[member] if member < party_max_health.size() else 0


func set_health(member: int, value: int) -> void:
	party_health[member] = clampi(value, 0, max_health(member))


## Every party member back to full health.
func heal_party() -> void:
	for member in party.size():
		party_health[member] = party_max_health[member]


## Lowest health in the party (for challenges that track being close to death).
func lowest_health() -> int:
	var lowest := 0
	for member in party_health.size():
		lowest = party_health[member] if member == 0 else mini(lowest, party_health[member])
	return lowest


# ===========================================================================================================================================
# Equipment
# ===========================================================================================================================================


## Items [member] has equipped, in slot order (empty slots skipped).
func equipped(member: int) -> Array[EquipmentData]:
	var result: Array[EquipmentData] = []
	for slot in SLOTS_PER_MEMBER:
		var item := item_in(member * SLOTS_PER_MEMBER + slot)
		if item:
			result.append(item)
	return result


## Item in slot [index] (counted across the party, see [member equipment]), or null.
func item_in(index: int) -> EquipmentData:
	return Database.get_content("equipment", equipment[index]) if index < equipment.size() and equipment[index] != "" else null


## Slots (counted across the party) of [member] that [item] can go in.
static func slots_for(item: EquipmentData, member: int) -> Array[int]:
	var result: Array[int] = []
	for i in SLOTS.size():
		if SLOTS[i] == item.slot:
			result.append(member * SLOTS_PER_MEMBER + i)
	return result


## Party member a slot (counted across the party) belongs to.
static func slot_member(index: int) -> int:
	return index / SLOTS_PER_MEMBER


## Puts [item] in slot [index] (counted across the party), replacing what was there. The slot's member's maximum
## health follows the items' bonuses; gaining a bonus also heals by it, losing one never takes health below 1.
func equip(item: EquipmentData, index: int) -> void:
	equipment.resize(maxi(equipment.size(), party.size() * SLOTS_PER_MEMBER))
	var member := slot_member(index)
	var old := item_in(index)
	if old:
		party_max_health[member] -= old.max_hp
	equipment[index] = String(item.id)
	party_max_health[member] += item.max_hp
	party_health[member] = clampi(party_health[member] + maxi(item.max_hp, 0), 1, party_max_health[member])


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


## Owner of the pool die at [index]: a party member for their own die, -1 for a shared one.
func owner_of(index: int) -> int:
	return die_owners[index] if index < die_owners.size() else -1


## True if the pool die at [index] is a party member's own die, which can never be swapped, sacrificed or removed.
func is_own_die(index: int) -> bool:
	return owner_of(index) >= 0


## Sets the pool to [ids] (all shared), with no face upgrades. Members' own dice are kept, at the front.
func set_dice(ids: Array) -> void:
	var kept: Array[Array] = []
	for i in dice.size():
		if is_own_die(i):
			kept.append([dice[i], upgrades_of(i), owner_of(i)])
	dice.clear()
	die_upgrades.clear()
	die_owners.clear()
	for entry in kept:
		add_die(entry[0], entry[1], entry[2])
	for id in ids:
		add_die(String(id))


## Adds [id] to the pool; [owner] makes it that party member's own die (-1: shared).
func add_die(id: String, upgrades: Array = [], owner: int = -1) -> void:
	_sync_upgrades()
	dice.append(id)
	die_upgrades.append(upgrades.duplicate())
	die_owners.append(owner)


## Puts [id] in place of the die at [index] (its upgrades are lost), so pool indices stay put. Members' own dice
## can't be replaced.
func replace_die(index: int, id: String) -> void:
	_sync_upgrades()
	if is_own_die(index):
		push_warning("A party member's own die can't be replaced")
		return
	dice[index] = id
	die_upgrades[index] = []


## Members' own dice can't be removed.
func remove_die(index: int) -> void:
	_sync_upgrades()
	if is_own_die(index):
		push_warning("A party member's own die can't be removed")
		return
	dice.remove_at(index)
	die_upgrades.remove_at(index)
	die_owners.remove_at(index)


## Pool indices of the dice that can leave the pool (every die but the members' own).
func removable_dice() -> Array[int]:
	var result: Array[int] = []
	for i in dice.size():
		if not is_own_die(i):
			result.append(i)
	return result


## Adds one [symbol] to face [face] of the pool die at [index].
func upgrade_die(index: int, face: int, symbol: Symbol.Type) -> void:
	_sync_upgrades()
	# A new list rather than appending, in case a checkpoint shares the old one
	die_upgrades[index] = upgrades_of(index) + [Vector2i(face, symbol)]
	dice_upgraded += 1
	progress_changed = true


## One upgrade list and owner per die.
func _sync_upgrades() -> void:
	while die_upgrades.size() < dice.size():
		die_upgrades.append([])
	if die_upgrades.size() > dice.size():
		die_upgrades.resize(dice.size())
	while die_owners.size() < dice.size():
		die_owners.append(-1)
	if die_owners.size() > dice.size():
		die_owners.resize(dice.size())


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
