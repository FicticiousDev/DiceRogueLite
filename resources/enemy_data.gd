class_name EnemyData
extends Resource

## An enemy type. Stats are fixed per type.

@export var id: StringName
## Localised name. The key is ENEMY_<ID>_NAME (localisation/strings.csv)
var display_name: String:
	get: return tr("ENEMY_%s_NAME" % String(id).to_upper())
@export var texture: Texture2D = preload("res://icon.png")
@export var tint: Color = Color.WHITE
@export var hp: int = 5
@export var move: int = 2
## Damage per hit, before crits and the player's defence
@export var attack: int = 2
@export_range(0.0, 1.0) var crit_chance: float = 0.05
@export_range(0.0, 1.0) var miss_chance: float = 0.05
@export var attack_range: int = 1
## Defence: a bar of this many segments that soaks damage before the ice shield and health (armour piercing bypasses
## it), and recovers one segment at the end of each round
@export var defence: int = 0
## Strikes before the player's attack when retaliating
@export var attacks_first: bool = false
@export var gold: int = 2
## Bosses can't be insta-killed: an insta-kill face hits them for [AttackContext.BOSS_INSTA_KILL_DAMAGE] with a crit instead
@export var is_boss: bool = false
## Status effects its damaging hits give the player
@export var applies_stun: bool = false
@export var applies_poison: bool = false
## Its damaging hits freeze the player (next turn's movement halved) / set them on fire (half the damage again next turn)
@export var applies_freeze: bool = false
@export var applies_fire: bool = false
## Armour piercing on its hits: ignores this much of the player's block
@export var attack_pierce: int = 0
## A landed hit (blocked or not) drags the player this many tiles towards it
@export var pull: int = 0
## A biome's specialised enemy (its unique rules come from [member behaviour]): spawned rarer and capped per level
## like ranged ones (BiomeData.special_share / special_weight)
@export var special: bool = false

@export_group("Boss")
## Scale of the cut-out; the piece still stands on one tile
@export var size: float = 1.0
## Attacks in its own turn, each rolled and blocked separately. Retaliating is always a single attack
@export var attacks_per_turn: int = 1
## Striking back (retaliation or first strike) doesn't use up any of its attacks for its own turn
@export var free_retaliation: bool = false
## Striking back (retaliation or first strike) spends one of its [member attacks_per_turn]: once they're all used up
## this round it can't strike back any more (and has nothing left for its own turn)
@export var retaliation_needs_attack: bool = false
## Stun has no effect on it
@export var stun_immune: bool = false
## Ice shield: takes damage before health (the rest carries over), and recovers [member shield_regen] in any round the
## piece takes no damage
@export var shield: int = 0
@export var shield_regen: int = 0
## Health is split into this many segments: the bar shows the divisions and behaviours react as each one empties
@export var segments: int = 0
## What it summons (and how many it starts the level with)
@export var minion: EnemyData
@export var starting_minions: int = 0
## Unique rules
@export var behaviour: BossBehaviour
## Explains the unique rules in the enemy details, one line per row. Localised: the key is ENEMY_<ID>_DESC, left out for enemies without rules
var description: String:
	get:
		var key := "ENEMY_%s_DESC" % String(id).to_upper()
		var text := tr(key)
		return "" if text == key else text


## False for enemies with no attack of their own (healers, bombers): they never strike back or attack.
func has_attack() -> bool:
	return attack > 0
