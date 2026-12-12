class_name LevelData
extends Resource

## A level layout. Levels belong to a biome stage (1 = the run's first biome ... 4 = the last), getting bigger each
## stage; the biome supplies the tile colours and enemies. Shops (stage 0) fit any stage.
## Normal levels have a [member goal]: reach the exit zone (Board.Marker.EXIT_ZONE), kill the target enemy
## (Board.Marker.TARGET) or kill every enemy. Reach-exit levels, and kill-target levels with [member turn_limit] set, are
## lost (and the run with them) if the goal isn't met by the end of the last allowed round.

enum Type { NORMAL, SHOP, SHOP_BANK, CHALLENGE, BOSS }
enum Goal { KILL_ALL, REACH_EXIT, KILL_TARGET }

## Symbol shown on the exit choice and the run map for each level type
const ICONS: Dictionary[Type, Texture2D] = {
	Type.NORMAL: preload("res://assets/ui/icons/levels/battle.png"),
	Type.SHOP: preload("res://assets/ui/icons/levels/shop.png"),
	Type.SHOP_BANK: preload("res://assets/ui/icons/levels/shop_bank.png"),
	Type.CHALLENGE: preload("res://assets/ui/icons/levels/challenge.png"),
	Type.BOSS: preload("res://assets/ui/icons/levels/boss.png"),
}
## Localisation keys of the level type names: wrap in tr() where shown
const NAMES: Dictionary[Type, String] = {
	Type.NORMAL: "LEVEL_BATTLE",
	Type.SHOP: "LEVEL_SHOP",
	Type.SHOP_BANK: "LEVEL_SHOP_BANK",
	Type.CHALLENGE: "LEVEL_CHALLENGE",
	Type.BOSS: "LEVEL_BOSS",
}
## Normal levels show their goal instead of the type
const GOAL_ICONS: Dictionary[Goal, Texture2D] = {
	Goal.KILL_ALL: preload("res://assets/ui/icons/levels/battle.png"),
	Goal.REACH_EXIT: preload("res://assets/ui/icons/levels/exit.png"),
	Goal.KILL_TARGET: preload("res://assets/ui/icons/levels/target.png"),
}
const GOAL_NAMES: Dictionary[Goal, String] = {
	Goal.KILL_ALL: "LEVEL_GOAL_KILL_ALL",
	Goal.REACH_EXIT: "LEVEL_GOAL_REACH_EXIT",
	Goal.KILL_TARGET: "LEVEL_GOAL_KILL_TARGET",
}
## What the goal asks, for the banner's tooltip and the level's announcement
const GOAL_TIPS: Dictionary[Goal, String] = {
	Goal.KILL_ALL: "TIP_GOAL_KILL_ALL",
	Goal.REACH_EXIT: "TIP_GOAL_REACH_EXIT",
	Goal.KILL_TARGET: "TIP_GOAL_KILL_TARGET",
}

@export var id: StringName
@export var type: Type = Type.NORMAL
## Normal levels only; every other type is won by killing every enemy (bosses and challenges) or has no fight
@export var goal: Goal = Goal.KILL_ALL
@export var scene: PackedScene
## Challenge levels: clear within this many turns for the challenge reward (0 = no limit). Reach-exit and kill-target
## levels: a hard limit - the run is lost if the goal isn't met by the end of this round (0 = no limit)
@export var turn_limit: int = 0
## Kill-all and boss levels: clear within this many turns for the turn goal bonus (0 = no goal). Set from simulated
## clears: about the median character's usual pace on the layout
@export var target_turns: int = 0
## Biome stage the layout is sized for (BiomeData.stage); 0 = any stage (shops). Combat levels with 0 are unused
@export_range(0, 4) var stage: int = 0


## The level's goal: [member goal] on normal levels, KILL_ALL for every other type.
func level_goal() -> Goal:
	return goal if type == Type.NORMAL else Goal.KILL_ALL


## True if missing [member turn_limit] loses the run (reach-exit and kill-target levels with a limit).
func has_hard_limit() -> bool:
	return type == Type.NORMAL and goal != Goal.KILL_ALL and turn_limit > 0


## Symbol for the exit choice and the run map: the goal's on normal levels, else the type's.
func icon() -> Texture2D:
	return GOAL_ICONS[goal] if type == Type.NORMAL else ICONS[type]


## Localised name for the exit choice and the run map: the goal's on normal levels, else the type's.
func display_name() -> String:
	return tr(GOAL_NAMES[goal]) if type == Type.NORMAL else tr(NAMES[type])


## What the goal asks (and its hard turn limit), for tooltips.
func goal_tip() -> String:
	var text := tr(GOAL_TIPS[level_goal()])
	if has_hard_limit():
		text += " " + tr("TIP_GOAL_TURN_LIMIT") % turn_limit
	if type == Type.NORMAL:
		text += " " + tr("TIP_GOAL_ROOMS")
	return text
