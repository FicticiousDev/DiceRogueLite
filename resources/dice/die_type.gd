class_name DieType
extends Resource

## A kind of die: the combination of symbols on its six faces.
## Face order: 0 top, 1 right, 2 front, 3 back, 4 left, 5 bottom (opposite faces sum to 5).
## Its rarity follows its power (the faces' symbols, see DieFace.POWER and Rarity.of_power), so a face upgrade can raise
## it. Upgraded dice are built from their type by [method with_upgrades].

@export var id: StringName
## Localised name. The key is DIE_<ID>_NAME (localisation/strings.csv); code-made dice (extra dice from items) set their own
var display_name: String:
	get: return _name_override if _name_override != "" else tr("DIE_%s_NAME" % String(id).to_upper())
	set(value): _name_override = value
var _name_override: String = ""
## Worked out from the faces' power. Setting it fixes it (code-made dice from items, the debug showcase dice)
var rarity: Rarity.Tier:
	get: return (_rarity as Rarity.Tier) if _rarity >= 0 else Rarity.of_power(power())
	set(value): _rarity = value
var _rarity: int = -1
@export var faces: Array[DieFace] = []
## Can be awarded as loot (bosses, chests, shops). Starting dice are not.
@export var loot: bool = false
## Can drop from the start; otherwise only once unlocked by a Mystery piece (ProgressionData.unlocked_dice)
@export var starts_unlocked: bool = true
## Face upgrades applied to this copy ([method with_upgrades]); 0 for the type itself
var upgrades: int = 0
## Name without the upgrade count, so upgrading a copy again counts on from it
var _base_name: String = ""


## The faces' power added up: about 10 for a plain die (attack 1, 1, 1, 2, 2, 3).
func power() -> float:
	var total := 0.0
	for face in faces:
		total += face.power()
	return total


## What a face upgrade puts on a blank face: the main symbol most of the numeric faces have (-1 if none).
func blank_fill() -> int:
	var counts: Dictionary[int, int] = {}
	for face in faces:
		if face.is_numeric():
			counts[face.main_symbol()] = counts.get(face.main_symbol(), 0) + 1
	var best := -1
	for symbol in counts:
		if best == -1 or counts[symbol] > counts[best]:
			best = symbol
	return best


## Upgrades [param face_index] could take (see DieFace.upgrade_options).
func upgrade_options(face_index: int) -> Array[Symbol.Type]:
	return faces[face_index].upgrade_options(blank_fill())


## A copy with [param applied] face upgrades (Vector2i: face index, Symbol.Type added - see DieFace.upgraded), named
## with how many it has (counting any this copy already has). The type itself if there are none.
func with_upgrades(applied: Array) -> DieType:
	if applied.is_empty():
		return self
	var type := DieType.new()
	type.id = id
	type.loot = loot
	type.starts_unlocked = starts_unlocked
	for face in faces:
		type.faces.append(face.copy())
	for upgrade: Vector2i in applied:
		# Skips upgrades the face can no longer take (saved before the die's faces changed)
		if upgrade.x >= 0 and upgrade.x < type.faces.size() and upgrade.y in type.upgrade_options(upgrade.x):
			type.faces[upgrade.x] = type.faces[upgrade.x].upgraded(upgrade.y as Symbol.Type)
	type.upgrades = upgrades + applied.size()
	type._base_name = _base_name if _base_name != "" else display_name
	type.display_name = tr("DIE_UPGRADED_NAME") % [type._base_name, type.upgrades]
	return type
