class_name CharacterData
extends Resource

## A playable character: look, health, attack range, passive abilities and starting dice - two each of the
## [constant SHARED_DICE] and one of its own. In a party (RunData.party) only the character's own dice come along; the
## party shares one set of the [constant SHARED_DICE] (Run.start_run). Permanent face upgrades
## (ProgressionData.permanent_upgrades) only reach a party's pool on the character's own dice.
## Each run also starts with free face upgrades (Run.starting_upgrades) that may only add [member starting_effects].

@export var id: StringName
## Localised name. The key is CHARACTER_<ID>_NAME (localisation/strings.csv)
var display_name: String:
	get: return tr("CHARACTER_%s_NAME" % String(id).to_upper())
@export var texture: Texture2D = preload("res://icon.png")
@export var tint: Color = Color.WHITE
@export var max_hp: int = 6
@export var attack_range: int = 1
## How far the character's own heal dice reach other members (HealAction); 0: they only heal the character, like every
## other heal die
@export var heal_range: int = 0
@export var abilities: Array[Ability] = []
@export var starting_dice: Array[StringName] = []
## Effects (Symbol.Type) the run's free starting face upgrades can add, on any die
@export var starting_effects: Array[int] = []
## The dice every character starts with; any other starting die is the character's own
const SHARED_DICE: Array[StringName] = [&"movement", &"defence", &"attack"]
## Position on the character select screen (lowest first)
@export var order: int = 0
## Pickable from the first run. Otherwise it needs an entry in ProgressionData.unlocked_characters
@export var starts_unlocked: bool = true


## Indices in [member starting_dice] of the character's own dice.
func own_dice() -> Array[int]:
	var result: Array[int] = []
	for i in starting_dice.size():
		if starting_dice[i] not in SHARED_DICE:
			result.append(i)
	return result


## Starting die [index], with its permanent upgrades from [progression].
func starting_die(index: int, progression: ProgressionData) -> DieType:
	var type: DieType = Database.get_content("dice", starting_dice[index])
	if type == null:
		return type
	return type.with_upgrades(progression.starting_upgrades(id, index))
