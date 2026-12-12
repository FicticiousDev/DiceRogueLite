extends Node3D

## Root of a run. Loads the current level of the run map, populates it, places the party and hands over to the
## turn controller. Once a level is clear it folds away around the party leader's tile (the first member) and the levels
## the map leads on to are offered (ExitChoice); the tile (leader and all) takes on the chosen level's look and is
## carried to its start, where the rest of the party drops in beside it.
## The run is saved as each level begins. A new run starts on the character select, where the player picks a party of
## RunData.PARTY_SIZE characters; the whole party falling or clearing the final boss ends it with the run summary.
## Streaks and the odd die fall through the void behind the board (Backdrop).
## A run starts with eight dice: one shared set of two each of movement, defence and attack, and each member's own die
## (with its permanent face upgrades), which only ever acts for that member and never leaves the pool; then
## [member starting_upgrades] free face upgrades that may only add the members' own effects
## (CharacterData.starting_effects). Rewards are mostly face upgrades (FaceUpgradeScreen): clearing a level (shops
## aside) may award one before it folds away, and chests may hold one. Ready-made dice come from bosses, chests,
## challenge rooms and shops; the pool is capped at RunData.max_dice, and a die found with a full pool is swapped in for
## another or left (DieAward). Defeating a boss fully heals, clears statuses, raises the pool cap by
## [member boss_max_dice] and always gives face upgrades and a die - 8 dice at the start, 11 for the final biome; max
## health never grows. Items (EquipmentAward) come only from chests, bosses and challenge rooms (EquipmentLoot) and go to
## one member (a chest's to whoever opened it); a challenge room gives nothing else. Every different boss a character
## defeats earns them a permanent face upgrade for their own die, spent when the run ends
## (ProgressionData.permanent_upgrades).
## Normal levels have a goal (LevelData.goal, announced and shown by the ChallengeBanner): kill every enemy, kill the
## target (the biome's toughest enemy, tougher still and worth double gold, on the level's TARGET point) or get the
## whole party onto the exit zone - the last two often with a hard turn limit that loses the run. Their levels are split
## into rooms by doorways (Board.rooms): enemies are spread over the rooms, start inactive until the party enters their
## room, and guard it until hit (TurnController); those in the starting room engage at once. Kill-all and boss levels have a turn goal
## (LevelData.target_turns): clearing within it adds bonus gold and makes the level's chance reward certain (a face
## upgrade on normal levels, the item on boss levels).
## Shop levels have a shop and maybe a bank (Building pieces): clicking one once the level is clear opens its menu
## (ShopMenu, BankMenu), and the level is only left when the player says so (the turn plan's LEAVE LEVEL button).
## Most biomes hide a Mystery piece on one of their levels (RunMap): moving onto or through it before the level is
## clear unlocks a locked loot die or item for good, celebrated by the UnlockReveal.
## Hovering a tile names it above the dice row (TileInfo). Developer commands come from the DebugConsole.

const MAIN_MENU_SCENE: String = "res://scenes/ui/main_menu/main_menu.tscn"

const PLAYER_SCENE: PackedScene = preload("res://scenes/pieces/player.tscn")
const TOP_BAR_SCENE: PackedScene = preload("res://scenes/ui/top_bar/top_bar.tscn")
## How many of each CharacterData.SHARED_DICE the party shares
const SHARED_DIE_COPIES: int = 2
## Screen fraction kept clear for the turn plan panel
const PANEL_MARGIN: float = 0.22
## Screen fraction kept clear on the other side, for the equipment column
const EDGE_MARGIN: float = 0.07
## Challenge levels: enemies that can reach the player on the first turn
const CHALLENGE_THREATS: int = 2
const LOOT_SHARE: float = 0.2
const LOOT_SHARE_PER_DEPTH: float = 0.04
const CARRY_DURATION: float = 0.9
## Pause between clearing the final boss and the run summary
const VICTORY_DELAY: float = 1.2
## Headroom above the tiles for pieces, gates and their symbols
const FRAME_HEADROOM: float = 1.8
## Debug console replies
const DEBUG_NOT_PLANNING: String = "Only while planning a turn."
const DEBUG_NOT_READY: String = "Only while planning a turn or once the level is clear."

## Most dice the pool can hold at the start (RunData.max_dice)
@export var starting_max_dice: int = 8
## Free face upgrades at the start of a run: one more of a face's number, or one of the character's own effects
## (CharacterData.starting_effects)
@export var starting_upgrades: int = 2
## Pool cap added by each boss defeated (the final one aside - the run ends)
@export var boss_max_dice: int = 1
## Chance of a face upgrade when a normal level is cleared
@export_range(0.0, 1.0) var upgrade_chance: float = 0.65
## Chance a chest also holds a die
@export_range(0.0, 1.0) var chest_die_chance: float = 0.1
## Chance a chest holds an item instead (never two of die, item and upgrade)
@export_range(0.0, 1.0) var chest_item_chance: float = 0.1
## Chance a chest holds a face upgrade instead
@export_range(0.0, 1.0) var chest_upgrade_chance: float = 0.15
## Face upgrades for defeating a boss
@export var boss_upgrades: int = 2
## Chance a challenge room's reward is an item (at the biome's rarity or higher) rather than a die
@export_range(0.0, 1.0) var challenge_item_chance: float = 0.5
## Chance a boss also drops an item
@export_range(0.0, 1.0) var boss_item_chance: float = 0.5
## Bonus gold for meeting a level's turn goal: this plus [member turn_goal_gold_per_difficulty] × the biome's difficulty
@export var turn_goal_gold: int = 5
@export var turn_goal_gold_per_difficulty: int = 3

@onready var camera_rig: CameraRig = $CameraRig
@onready var level_root: Node3D = $Level
@onready var hud: CanvasLayer = $HUD
@onready var exit_button: TextureButton = %ExitButton
@onready var settings_button: TextureButton = %SettingsButton
@onready var action_list: ActionList = %ActionList
@onready var confirm_dialog: ConfirmDialog = $ConfirmDialog
@onready var sacrifice_dialog: SacrificeDialog = $SacrificeDialog
@onready var game_over: GameOverScreen = $GameOver
@onready var block_prompt: BlockPrompt = %BlockPrompt
@onready var character_picker: CharacterPicker = $CharacterPicker
@onready var top_bar: TopBar = %TopBar
@onready var dice_tray: DiceTray = $DiceTray
@onready var turn: TurnController = $TurnController

var board: Board
## The party's pieces, in party order (RunData.party); the first is the leader
var party: Array[Player] = []
## One health and status bar per member (the shared bar, %TopBar, holds gold and the pool)
var _member_bars: Array[TopBar] = []
var _grid_overlay: GridOverlay
var _showcase_design: int = 0
var _loading: bool = false
var _map_view: RunMapView
var _challenge: ChallengeBanner
var _enemy_details: EnemyDetails
var _award: DieAward
var _item_award: EquipmentAward
var _upgrade: FaceUpgradeScreen
var _unlock_reveal: UnlockReveal
var _unlock_toast: UnlockToast
var _attack_preview: AttackPreview
var _pool_view: DicePoolView
## Explains the hovered die's face after a short hover
var _die_tip_layer: CanvasLayer
var _die_tip: InfoPanel
var _die_tip_index: int = -1
var _die_tip_time: float = 0.0
var _shop_menu: ShopMenu
var _exit_choice: ExitChoice
var _bank_menu: BankMenu
## The open shop or bank under the mouse
var _hovered: BoardPiece
## Set once the run has ended (summary showing)
var _ended: bool = false
## A kill-target level's target, placed by _populate
var _level_target: Enemy
var _tile_info: TileInfo
## The board tile under the mouse, -1 for none (or while something covers the board)
var _info_tile: int = -1
## Debug: the console's readout (rolled dice, hovered cell and path cost) is showing
var _readout: bool = false


func _ready() -> void:
	UITheme.watch(hud)
	exit_button.pressed.connect(_on_exit_pressed)
	settings_button.pressed.connect(Settings.show_settings)
	dice_tray.camera = camera_rig.camera
	var backdrop := Backdrop.new()
	backdrop.rig = camera_rig
	camera_rig.camera.add_child(backdrop)
	turn.state_changed.connect(_on_turn_state_changed)
	top_bar.turn = turn
	_add_member_bars()
	_tile_info = TileInfo.new()
	hud.add_child(_tile_info)
	_tile_info.row_y = dice_tray.row_screen_y
	DebugConsole.set_run_handler(_on_debug_command)
	SaveManager.settings_data.changed.connect(_apply_layout)
	_apply_layout()
	_map_view = RunMapView.new()
	add_child(_map_view)
	_challenge = ChallengeBanner.new()
	add_child(_challenge)
	_enemy_details = EnemyDetails.new()
	add_child(_enemy_details)
	turn.enemy_inspected.connect(_enemy_details.open)
	_award = DieAward.new()
	add_child(_award)
	_item_award = EquipmentAward.new()
	add_child(_item_award)
	_upgrade = FaceUpgradeScreen.new()
	add_child(_upgrade)
	_unlock_reveal = UnlockReveal.new()
	add_child(_unlock_reveal)
	_unlock_toast = UnlockToast.new()
	add_child(_unlock_toast)
	_attack_preview = AttackPreview.new()
	hud.add_child(_attack_preview)
	hud.move_child(_attack_preview, 0)
	_attack_preview.anchor = action_list
	_shop_menu = ShopMenu.new()
	add_child(_shop_menu)
	_bank_menu = BankMenu.new()
	add_child(_bank_menu)
	_exit_choice = ExitChoice.new()
	add_child(_exit_choice)
	_pool_view = DicePoolView.new()
	add_child(_pool_view)
	top_bar.pool_pressed.connect(_toggle_pool_view)
	_die_tip_layer = CanvasLayer.new()
	_die_tip_layer.layer = 34
	add_child(_die_tip_layer)
	var run := SaveManager.run_data
	if run.party.size() < RunData.PARTY_SIZE or run.dice.is_empty():
		var ids := await character_picker.pick()
		if ids.is_empty():
			SceneManager.change_scene(MAIN_MENU_SCENE)
			return
		# A saved run from before parties can't be carried on
		if SaveManager.has_run():
			SaveManager.clear_run()
		_start_run(ids)
		await _starting_upgrades()
	if not SaveManager.has_run():
		run = SaveManager.run_data
		run.map = RunMap.generate()
		run.path = [0]
	load_level()


## Sets up a new run for the party [ids]: the shared dice, each member's own dice with their permanent upgrades, the
## pool cap, empty equipment slots and full health.
func _start_run(ids: Array[StringName]) -> void:
	var run := SaveManager.run_data
	run.party.clear()
	run.party_health.clear()
	run.party_max_health.clear()
	run.dice.clear()
	run.die_upgrades.clear()
	run.die_owners.clear()
	for id in ids:
		run.party.append(String(id))
	for id in CharacterData.SHARED_DICE:
		for copy in SHARED_DIE_COPIES:
			run.add_die(String(id))
	for member in run.party.size():
		var character := run.character(member)
		run.party_health.append(character.max_hp)
		run.party_max_health.append(character.max_hp)
		for i in character.own_dice():
			run.add_die(String(character.starting_dice[i]), SaveManager.progression_data.starting_upgrades(character.id, i), member)
	run.equipment.clear()
	run.equipment.resize(run.party.size() * RunData.SLOTS_PER_MEMBER)
	run.equipment.fill("")
	run.max_dice = maxi(starting_max_dice, run.dice.size())


## The new run's free face upgrades, offering only the members' own effects.
func _starting_upgrades() -> void:
	var effects: Array[int] = []
	var run := SaveManager.run_data
	for member in run.party.size():
		for effect in run.character(member).starting_effects:
			if not effects.has(effect):
				effects.append(effect)
	if effects.is_empty():
		return
	await _upgrade.present(tr("REWARD_STARTING"), starting_upgrades, effects)


## The members' health and status bars along the top, either side of the shared bar.
func _add_member_bars() -> void:
	for member in RunData.PARTY_SIZE:
		var bar: TopBar = TOP_BAR_SCENE.instantiate()
		bar.member = member
		bar.turn = turn
		hud.add_child(bar)
		hud.move_child(bar, top_bar.get_index())
		_member_bars.append(bar)


## The party leader: the piece the level folds away around and carries to the next one.
func leader() -> Player:
	return party[0] if party.size() > 0 else null


func _exit_tree() -> void:
	SaveManager.settings_data.changed.disconnect(_apply_layout)
	DebugConsole.set_run_handler(Callable())
	DebugConsole.set_readout("")


## Puts the turn plan (and the attack preview under it) on the chosen side, and centres
## the board and tray in the rest of the screen. The dice row and the tile info above it stay centred on the whole screen.
func _apply_layout() -> void:
	var left := SaveManager.settings_data.turn_plan_side == SettingsData.SIDE_LEFT
	action_list.set_side(left)
	var margin_left := PANEL_MARGIN if left else EDGE_MARGIN
	var margin_right := EDGE_MARGIN if left else PANEL_MARGIN
	camera_rig.frame_margins.x = margin_left
	camera_rig.frame_margins.z = margin_right
	var centre := (margin_left + 1.0 - margin_right) / 2.0
	dice_tray.tray_screen_point.x = centre
	if board:
		camera_rig.frame_points(_frame_points(), false)
	dice_tray.refresh_row()


# ===========================================================================================================================================
# Levels
# ===========================================================================================================================================


## Builds the run's current level, saves the run and starts the first turn. [carried] is the tile the player left the
## last level on, with the player on it: it turns into the new start tile, glides there and the new level grows out from it.
func load_level(carried: HexTile = null) -> void:
	_loading = true
	SaveManager.checkpoint_run()
	await turn.reset()
	if _grid_overlay:
		_toggle_grid_overlay()
	var run := SaveManager.run_data
	var index := RunMap.current_index(run)
	var old_board := board
	board = RunMap.level(run, index).scene.instantiate()
	board.biome = RunMap.biome(run, index)
	level_root.add_child(board)
	_populate(index)

	if carried:
		await _retile(carried)
		await _carry(carried)
		old_board.queue_free()
		leader().reparent(board.pieces_root)
		leader().tile_id = -1
		leader().place(board, Hex.id(board.player_start))
		# The rest of the party went with the old board
		party.resize(1)
	else:
		if old_board:
			old_board.queue_free()
		party.clear()
		party.append(_spawn_member(0, board.player_start))
		camera_rig.frame_points(_frame_points())
	for member in range(party.size(), run.party.size()):
		var tile_id := board.nearest_free(Hex.id(board.player_start))
		party.append(_spawn_member(member, Hex.coords(tile_id)))
	var level := RunMap.level(run, index)
	turn.clear_hint = _clear_hint(index)
	turn.setup(board, party, dice_tray, action_list, confirm_dialog, sacrifice_dialog, block_prompt, _attack_preview)
	turn.set_goal(level.level_goal(), level.turn_limit if level.has_hard_limit() else 0, _level_target)
	_challenge.start(turn, 0)
	await board.play_intro(carried != null)
	if level.type == LevelData.Type.CHALLENGE:
		await _challenge.start(turn, level.turn_limit)
	elif level.type == LevelData.Type.NORMAL:
		await _announce_goal(level, RunMap.biome(run, index))
	elif _has_turn_goal(level):
		await _challenge.start(turn, level.target_turns, ChallengeBanner.Mode.TURN_GOAL, _turn_goal_tip(level, RunMap.biome(run, index)))
	_loading = false
	turn.start_turn()


## Announces a normal level's goal and keeps it under the top bar: a kill-all level with its turn goal, the others
## with their hard turn limit (if any). Awaitable.
func _announce_goal(level: LevelData, biome: BiomeData) -> void:
	var heading := level.display_name().to_upper()
	if level.goal == LevelData.Goal.KILL_ALL and _has_turn_goal(level):
		var tip := level.goal_tip() + " " + _turn_goal_tip(level, biome)
		await _challenge.start(turn, level.target_turns, ChallengeBanner.Mode.TURN_GOAL, tip, heading, level.icon())
	else:
		var limit := level.turn_limit if level.has_hard_limit() else 0
		await _challenge.start(turn, limit, ChallengeBanner.Mode.GOAL, level.goal_tip(), heading, level.icon())


## A new piece for party member [member] on [cell].
func _spawn_member(member: int, cell: Vector2i) -> Player:
	var piece: Player = PLAYER_SCENE.instantiate()
	piece.character = SaveManager.run_data.character(member)
	piece.member = member
	piece.moved.connect(_on_player_moved.bind(piece))
	board.add_piece(piece, cell)
	return piece


## The turn plan's text once the level is clear, naming the shop / bank while they're open.
func _clear_hint(index: int) -> String:
	if RunMap.next(SaveManager.run_data, index).is_empty():
		return tr("HINT_RUN_COMPLETE")
	var shop_open := false
	var bank_open := false
	for building in board.get_buildings():
		if not building.closed:
			if building.kind == Building.Kind.SHOP:
				shop_open = true
			else:
				bank_open = true
	if shop_open and bank_open:
		return tr("HINT_CLEAR_SHOP_BANK")
	if shop_open:
		return tr("HINT_CLEAR_SHOP")
	if bank_open:
		return tr("HINT_CLEAR_BANK")
	return tr("HINT_LEVEL_CLEAR")


## What the camera fits in the free space: every tile's outline at its top, and again raised by the headroom for
## tall pieces - so the level's own shape fills the screen whatever its size.
func _frame_points() -> PackedVector3Array:
	var points := PackedVector3Array()
	for tile: HexTile in board.tiles.values():
		var top := board.to_global(board.cell_top_local(tile.coords))
		for i in 6:
			var angle := TAU * i / 6.0
			var corner := top + Vector3(sin(angle), 0.0, cos(angle)) * tile.radius
			points.append(corner)
			points.append(corner + Vector3.UP * FRAME_HEADROOM)
	return points


## Turns [carried] into the new level's start tile (its terrain, in the new biome's look), lifting or lowering the
## leader with it.
func _retile(carried: HexTile) -> void:
	var start := board.get_tile(Hex.id(board.player_start))
	var rise := start.top_height() - carried.top_height()
	if not is_zero_approx(rise):
		create_tween().tween_property(leader(), "position:y", leader().position.y + rise, Anim.t(carried.retile_duration * 0.5)).set_delay(Anim.t(carried.retile_duration * 0.3))
	await carried.retile(start.terrain, start.biome)


## Moves [carried] and the leader from where they left the old level to the new level's start while the camera follows.
func _carry(carried: HexTile) -> void:
	var start := board.to_global(board.cell_to_local(board.player_start))
	var from := carried.global_position
	var lift := leader().global_position - from
	camera_rig.glide(_frame_points(), CARRY_DURATION)
	var tween := create_tween()
	tween.tween_method(func(t: float):
		carried.global_position = from.lerp(start, t)
		leader().global_position = carried.global_position + lift, 0.0, 1.0, Anim.t(CARRY_DURATION)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


## Chooses which of the level's enemy and loot points are used - more the deeper the run and the harder the biome -
## and puts a shop / bank on their points. Seeded by the map node, so a resumed level matches (the shop's stock included).
func _populate(index: int) -> void:
	var run := SaveManager.run_data
	var rng := RandomNumberGenerator.new()
	rng.seed = int(RunMap.node(run, index).seed)
	var level := RunMap.level(run, index)
	var biome := board.biome
	var depth := run.path.size() - 1

	# Enemies per level come from the biome (BiomeData.enemy_count): a normal level rolls in that range, a boss level
	# is the boss plus its minions, a challenge level uses every enemy point. A kill-target level's target is one of them
	var enemy_cells := _shuffled(board.get_marker_cells(Board.Marker.ENEMY), rng)
	var count := rng.randi_range(biome.enemy_count.x, biome.enemy_count.y)
	_level_target = null
	if level.type == LevelData.Type.BOSS:
		_spawn_boss(biome.boss_id, enemy_cells)
		# Nothing else lives on a boss level
		enemy_cells.clear()
	if level.type == LevelData.Type.CHALLENGE:
		count = enemy_cells.size()
	if level.level_goal() == LevelData.Goal.KILL_TARGET:
		_level_target = _spawn_target(biome, enemy_cells)
		count -= 1
	if level.type == LevelData.Type.NORMAL:
		_spawn_in_rooms(biome, rng, enemy_cells, mini(count, enemy_cells.size()))
	else:
		_spawn_enemies(biome, rng, enemy_cells, mini(count, enemy_cells.size()), CHALLENGE_THREATS)

	var loot_cells := _shuffled(board.get_marker_cells(Board.Marker.LOOT), rng)
	# Chest contents are fully random each time the level is played, and kept off the level's seeded generator
	var dice_rng := RandomNumberGenerator.new()
	dice_rng.randomize()
	for cell in loot_cells.slice(0, _share_of(loot_cells.size(), LOOT_SHARE + LOOT_SHARE_PER_DEPTH * depth, true)):
		var roll := dice_rng.randf()
		var die: DieType = DiceLoot.roll(dice_rng, biome.difficulty) if roll < chest_die_chance else null
		var item: EquipmentData = EquipmentLoot.roll(dice_rng, biome.difficulty) if not die and roll < chest_die_chance + chest_item_chance else null
		var upgrade := not die and not item and roll < chest_die_chance + chest_item_chance + chest_upgrade_chance
		board.spawn_loot(rng.randi_range(2, 4) + biome.difficulty, cell, die.id if die else &"", item.id if item else &"", upgrade)

	# Shop rarity rises with each biome visited; a bank used on this level stays closed if it's resumed
	for cell in board.get_marker_cells(Board.Marker.SHOP):
		var shop := board.spawn_building(Building.Kind.SHOP, cell)
		shop.stock = ShopStock.roll(rng, biome.stage())
		shop.sold.resize(shop.stock.size())
	for cell in board.get_marker_cells(Board.Marker.BANK):
		var bank := board.spawn_building(Building.Kind.BANK, cell)
		if run.bank_used_at == index:
			bank.close(false)

	# The Mystery piece, from its own generator so the rest stays as it was
	if RunMap.has_unlock(run, index) and not SaveManager.progression_data.locked_content().is_empty():
		var mystery_rng := RandomNumberGenerator.new()
		mystery_rng.seed = rng.seed + 1
		var cells := _mystery_cells(Hex.id(board.player_start))
		if cells.size() > 0:
			board.spawn_mystery(cells[mystery_rng.randi() % cells.size()])


## Normal levels: spawns [count] of the biome's enemies on the enemy points [cells] (shuffled), leaving out points from
## the rooms with the most of them, so every room keeps its share. The point nearest the start gets a melee,
## unspecialised type; at most [member BiomeData.ranged_share] are ranged and [member BiomeData.special_share]
## specialised. Every enemy on the level (the target too) guards its room; only those in the starting room are active.
func _spawn_in_rooms(biome: BiomeData, rng: RandomNumberGenerator, cells: Array[Vector2i], count: int) -> void:
	var points: Array[Vector2i] = cells.duplicate()
	while points.size() > count:
		var per_room: Dictionary[int, int] = {}
		for cell in points:
			var room := board.room_of(Hex.id(cell))
			per_room[room] = per_room.get(room, 0) + 1
		var fullest := -1
		for room in per_room:
			if fullest == -1 or per_room[room] > per_room[fullest] or (per_room[room] == per_room[fullest] and room > fullest):
				fullest = room
		for i in points.size():
			if board.room_of(Hex.id(points[i])) == fullest:
				points.remove_at(i)
				break
	points.sort_custom(func(a: Vector2i, b: Vector2i): return Hex.distance(a, board.player_start) < Hex.distance(b, board.player_start))
	var ranged_left := ceili(count * biome.ranged_share)
	var special_left := ceili(count * biome.special_share)
	for i in points.size():
		var data := _roll_enemy(biome, rng, ranged_left > 0 and i > 0, special_left > 0 and i > 0)
		ranged_left -= 1 if data.attack_range > 1 else 0
		special_left -= 1 if data.special else 0
		board.spawn_enemy(data, points[i])
	var start_rooms := board.rooms_at(Hex.id(board.player_start))
	for enemy in board.get_enemies(true):
		enemy.room = board.room_of(enemy.tile_id)
		enemy.guarding = enemy.room != -1
		enemy.set_active(start_rooms.has(enemy.room))


## Spawns [count] of the biome's enemies on the enemy points [cells] (shuffled) so that only the first [threats] can
## reach the player's start on the first turn: those go on the points nearest the start, the nearest always a melee
## type (it walks up rather than shooting from afar). Each of the rest goes on a random point it can't reach the start
## from - failing that it is swapped for the biome's slowest type, and left out if even that can't be placed. At most
## [member BiomeData.ranged_share] of them are ranged and [member BiomeData.special_share] specialised (the nearest
## is neither). Returns the threats (active from the start on normal levels).
func _spawn_enemies(biome: BiomeData, rng: RandomNumberGenerator, cells: Array[Vector2i], count: int, threats: int) -> Array[Enemy]:
	var start := Hex.id(board.player_start)
	var near: Array[Vector2i] = cells.duplicate()
	near.sort_custom(func(a: Vector2i, b: Vector2i): return Hex.distance(a, board.player_start) < Hex.distance(b, board.player_start))
	var ranged_left := ceili(count * biome.ranged_share)
	var special_left := ceili(count * biome.special_share)
	var free: Array[Vector2i] = cells.duplicate()
	var engaged: Array[Enemy] = []
	for i in mini(threats, count):
		var data := _roll_enemy(biome, rng, ranged_left > 0 and i > 0, special_left > 0 and i > 0)
		ranged_left -= 1 if data.attack_range > 1 else 0
		special_left -= 1 if data.special else 0
		free.erase(near[i])
		engaged.append(board.spawn_enemy(data, near[i]))

	var slowest := _slowest_enemy(biome)
	for i in count - mini(threats, count):
		var data := _roll_enemy(biome, rng, ranged_left > 0, special_left > 0)
		var cell := _safe_cell(data, free, start)
		if cell == Vector2i.MAX and data != slowest:
			data = slowest
			cell = _safe_cell(data, free, start)
		if cell == Vector2i.MAX:
			continue
		ranged_left -= 1 if data.attack_range > 1 else 0
		special_left -= 1 if data.special else 0
		free.erase(cell)
		board.spawn_enemy(data, cell)
	return engaged


## The first of [cells] an enemy of type [data] couldn't reach [start] from on its first turn, or Vector2i.MAX.
func _safe_cell(data: EnemyData, cells: Array[Vector2i], start: int) -> Vector2i:
	for cell in cells:
		if not board.can_threaten(Hex.id(cell), start, data.move, data.attack_range):
			return cell
	return Vector2i.MAX


## The biome's regular, unspecialised enemy with the shortest reach (move + attack range), melee on a tie.
func _slowest_enemy(biome: BiomeData) -> EnemyData:
	var slowest: EnemyData
	for id in biome.enemy_ids:
		var data: EnemyData = Database.get_content("enemies", id)
		if data.special:
			continue
		var reach := data.move + data.attack_range
		if not slowest or reach < slowest.move + slowest.attack_range or (reach == slowest.move + slowest.attack_range and data.attack_range == 1):
			slowest = data
	return slowest


## One of the biome's regular enemies. Ranged and specialised types are [member BiomeData.ranged_weight] /
## [member BiomeData.special_weight] as likely as the others, and left out altogether if [ranged_allowed] /
## [special_allowed] is false.
func _roll_enemy(biome: BiomeData, rng: RandomNumberGenerator, ranged_allowed: bool, special_allowed: bool) -> EnemyData:
	var pool: Array[EnemyData] = []
	var weights: Array[float] = []
	var total := 0.0
	for id in biome.enemy_ids:
		var data: EnemyData = Database.get_content("enemies", id)
		var ranged := data.attack_range > 1
		if (ranged and not ranged_allowed) or (data.special and not special_allowed):
			continue
		pool.append(data)
		weights.append((biome.ranged_weight if ranged else 1.0) * (biome.special_weight if data.special else 1.0))
		total += weights[-1]
	var roll := rng.randf() * total
	for i in pool.size():
		roll -= weights[i]
		if roll < 0.0:
			return pool[i]
	return pool[-1]


## The level's target: the biome's toughest enemy ([method _toughest_enemy]) made tougher (Enemy.make_target), on the
## TARGET point - or, failing that, the enemy point farthest from the start, which [cells] then loses.
func _spawn_target(biome: BiomeData, cells: Array[Vector2i]) -> Enemy:
	var points := board.get_marker_cells(Board.Marker.TARGET)
	var cell: Vector2i
	if points.size() > 0:
		cell = points[0]
	elif cells.size() > 0:
		var farthest := 0
		for i in cells.size():
			if Hex.distance(cells[i], board.player_start) > Hex.distance(cells[farthest], board.player_start):
				farthest = i
		cell = cells.pop_at(farthest)
	else:
		return null
	var target := board.spawn_enemy(_toughest_enemy(biome), cell)
	target.make_target()
	return target


## The biome's enemy with the most health and defence (then attack), specialised ones included.
func _toughest_enemy(biome: BiomeData) -> EnemyData:
	var toughest: EnemyData
	for id in biome.enemy_ids:
		var data: EnemyData = Database.get_content("enemies", id)
		var bulk := data.hp + data.defence
		if not toughest or bulk > toughest.hp + toughest.defence or (bulk == toughest.hp + toughest.defence and data.attack > toughest.attack):
			toughest = data
	return toughest


## The biome's boss on the enemy point farthest from the start, with its starting minions on the next points.
func _spawn_boss(boss_id: StringName, cells: Array[Vector2i]) -> void:
	if cells.is_empty():
		return
	cells.sort_custom(func(a: Vector2i, b: Vector2i): return Hex.distance(a, board.player_start) > Hex.distance(b, board.player_start))
	var data: EnemyData = Database.get_content("enemies", boss_id)
	var boss := board.spawn_enemy(data, cells.pop_front())
	for cell in cells.slice(0, data.starting_minions):
		board.spawn_enemy(data.minion, cell).master = boss
	if data.behaviour:
		data.behaviour.setup(boss, board)


## Where a Mystery piece can go: free tiles the player can walk to, on the board's edge, at least half the board's
## reach (the farthest tile from the start) away from the player. Failing that, tiles next to the edge, then the
## farthest free tiles. [from] is the player's tile.
func _mystery_cells(from: int) -> Array[Vector2i]:
	# Reachable on foot: enemies move, so only obstacles and other fixed pieces block
	var reachable: Dictionary[int, int] = { from: 0 }
	var frontier: Array[int] = [from]
	while frontier.size() > 0:
		var current: int = frontier.pop_front()
		for next in board.get_neighbours(current):
			var piece := board.get_piece(next)
			if reachable.has(next) or not board.is_walkable(next) or (piece and piece.blocks_movement and not (piece is Enemy)):
				continue
			reachable[next] = reachable[current] + 1
			frontier.append(next)
	var start := Hex.coords(from)
	var reach := 0
	for tile_id in board.tiles:
		reach = maxi(reach, Hex.distance(start, Hex.coords(tile_id)))
	var looted: Array[int] = []
	for piece in board.pieces_root.get_children():
		if piece is Loot or piece is Mystery:
			looted.append(piece.tile_id)
	var free: Array[int] = []
	for tile_id in reachable:
		if tile_id != from and board.get_piece(tile_id) == null and not looted.has(tile_id):
			free.append(tile_id)

	var edge := func(tile_id: int) -> bool: return board.get_neighbours(tile_id).size() < 6
	var near_edge := func(tile_id: int) -> bool: return edge.call(tile_id) or board.get_neighbours(tile_id).any(edge)
	var far := func(tile_id: int) -> bool: return Hex.distance(start, Hex.coords(tile_id)) * 2 >= reach
	var result: Array[Vector2i] = []
	for test: Callable in [edge, near_edge]:
		for tile_id in free:
			if test.call(tile_id) and far.call(tile_id):
				result.append(Hex.coords(tile_id))
		if result.size() > 0:
			return result
	var farthest := 0
	for tile_id in free:
		farthest = maxi(farthest, Hex.distance(start, Hex.coords(tile_id)))
	for tile_id in free:
		if Hex.distance(start, Hex.coords(tile_id)) == farthest:
			result.append(Hex.coords(tile_id))
	return result


## round(total * share), clamped to the total, and at least one if [at_least_one].
static func _share_of(total: int, share: float, at_least_one: bool) -> int:
	return clampi(roundi(total * share), 1 if at_least_one and total > 0 else 0, total)


static func _shuffled(cells: Array[Vector2i], rng: RandomNumberGenerator) -> Array[Vector2i]:
	cells.sort()
	for i in range(cells.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := cells[i]
		cells[i] = cells[j]
		cells[j] = swap
	return cells


## Takes any chest or Mystery piece on a member's new tile. A die, item or face upgrade in the chest is awarded
## straight away (an item to [piece]), and a Mystery piece's unlock revealed, with the game paused mid-move.
func _on_player_moved(_from_id: int, to_id: int, piece: Player) -> void:
	var contents := board.collect_loot(to_id)
	var gold: int = contents.get("gold", 0)
	if gold > 0:
		SaveManager.run_data.add_gold(gold)
		piece.popup("+%d" % gold, Color(1, 0.82, 0.3))
	var die_id: StringName = contents.get("die", &"")
	var item_id: StringName = contents.get("item", &"")
	var upgrade: bool = contents.get("upgrade", false)
	var mystery := board.collect_mystery(to_id)
	if die_id != &"" or item_id != &"" or upgrade or mystery:
		get_tree().paused = true
		if die_id != &"":
			await _award.present(Database.get_content("dice", die_id), tr("REWARD_FOUND_IN_CHEST"), SaveManager.run_data.max_dice)
		if item_id != &"":
			await _item_award.present(Database.get_content("equipment", item_id), tr("REWARD_FOUND_IN_CHEST"), piece.member)
		if upgrade:
			await _upgrade.present(tr("REWARD_FOUND_IN_CHEST"))
		if mystery:
			await _unlock()
		get_tree().paused = false


## Unlocks a random locked die or item for good and reveals it. Saved straight away, with the level marked in both
## the run and its checkpoint, so resuming the level doesn't bring the piece back.
func _unlock() -> void:
	var progression := SaveManager.progression_data
	var locked := progression.locked_content()
	if locked.is_empty():
		return
	var content: Resource = locked.pick_random()
	progression.unlock(content)
	var index := RunMap.current_index(SaveManager.run_data)
	for run: RunData in [SaveManager.run_data, SaveManager.run_checkpoint]:
		if run:
			run.map[index]["unlock"] = false
	SaveManager.save_data()
	await _unlock_reveal.present(content)


## True if [level] has a turn goal (normal and boss levels with LevelData.target_turns set).
func _has_turn_goal(level: LevelData) -> bool:
	return level.target_turns > 0 and level.type in [LevelData.Type.NORMAL, LevelData.Type.BOSS]


## Bonus gold for meeting a turn goal in [biome].
func _turn_goal_gold(biome: BiomeData) -> int:
	return turn_goal_gold + turn_goal_gold_per_difficulty * biome.difficulty


## The turn goal banner's tooltip: the goal and its bonus.
func _turn_goal_tip(level: LevelData, biome: BiomeData) -> String:
	var key := "TIP_TURN_GOAL_BOSS" if level.type == LevelData.Type.BOSS else "TIP_TURN_GOAL"
	return tr(key) % [level.target_turns, _turn_goal_gold(biome)]


## Rewards for clearing the current level, all fully random (replaying a level can give different ones). Most are face
## upgrades; items only come from bosses and challenges (and chests), ready-made dice from bosses and challenges (and
## chests and shops):
## - normal levels: [member upgrade_chance] of a face upgrade
## - bosses: [member boss_upgrades] face upgrades, a die from the better rarity table (the boss bonus has made room) and
##   [member boss_item_chance] of an item at the biome's rarity or higher. The boss bonus (_boss_bonus) comes first
## - a turn goal met (normal and boss levels): bonus gold first, then the face upgrade (normal) or item (boss) is certain
## - a challenge beaten within its turn limit: only an item at the biome's rarity or higher
##   ([member challenge_item_chance]) or else a die from the better rarity table. Over the limit, nothing
## - shops: nothing
func _level_award() -> void:
	var run := SaveManager.run_data
	var index := RunMap.current_index(run)
	var level := RunMap.level(run, index)
	var difficulty := RunMap.biome(run, index).difficulty
	if level.type in [LevelData.Type.SHOP, LevelData.Type.SHOP_BANK]:
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var goal_met := _has_turn_goal(level) and turn.turn_number <= level.target_turns
	if goal_met:
		var gold := _turn_goal_gold(RunMap.biome(run, index))
		run.add_gold(gold)
		leader().popup(tr("POPUP_GOLD") % gold, Color(1, 0.82, 0.3))
		await get_tree().create_timer(Anim.t(0.8)).timeout
	if level.type == LevelData.Type.CHALLENGE:
		if turn.turn_number > level.turn_limit:
			return
		var item := EquipmentLoot.roll(rng, difficulty, true) if rng.randf() < challenge_item_chance else null
		if item:
			await _item_award.present(item, tr("REWARD_CHALLENGE"))
			return
		var top := DiceLoot.roll(rng, difficulty, true)
		if top:
			await _award.present(top, tr("REWARD_CHALLENGE"), run.max_dice)
		return
	if level.type != LevelData.Type.BOSS:
		if goal_met or rng.randf() < upgrade_chance:
			await _upgrades(1, tr("REWARD_TURN_GOAL" if goal_met else "REWARD_LEVEL_CLEAR"))
		return
	await _upgrades(boss_upgrades, tr("REWARD_BOSS"))
	var die := DiceLoot.roll(rng, difficulty, true)
	if die:
		await _award.present(die, tr("REWARD_BOSS"), run.max_dice)
	if goal_met or rng.randf() < boss_item_chance:
		var drop := EquipmentLoot.roll(rng, difficulty, true)
		if drop:
			await _item_award.present(drop, tr("REWARD_BOSS"))


## [count] face upgrades from [source], spent together on one screen.
func _upgrades(count: int, source: String) -> void:
	await _upgrade.present(source, count)


## End of the run: each member with permanent upgrades to spend (one per different boss they've ever defeated, see
## ProgressionData.permanent_points) spends them on their own die. [ids]: the party. Saved straight away.
func _permanent_upgrades(ids: Array[String]) -> void:
	var spent := false
	for id in ids:
		var character: CharacterData = Database.get_content("characters", StringName(id))
		if character and await _upgrade.spend_permanent(character):
			spent = true
	if spent:
		SaveManager.save_data()


func _toggle_pool_view() -> void:
	if not _award.visible and not _item_award.visible and not _upgrade.visible and not _unlock_reveal.visible and not character_picker.visible and not _menu_open():
		_pool_view.toggle()


func _menu_open() -> bool:
	return _shop_menu.visible or _bank_menu.visible


# ===========================================================================================================================================
# Exits, shops & banks
# ===========================================================================================================================================


## Highlights the open shop or bank under the mouse once the level is clear.
func _update_hover() -> void:
	var hovered: BoardPiece = null
	if turn.state == TurnController.State.LEVEL_CLEAR and not _loading and not _map_view.visible:
		var piece := board.get_piece(board.tile_at_screen(camera_rig.camera, get_viewport().get_mouse_position()))
		if piece is Building and not piece.closed:
			hovered = piece
	if hovered != _hovered:
		if is_instance_valid(_hovered):
			_hovered.set_hovered(false)
		_hovered = hovered
		if hovered:
			hovered.set_hovered(true)


## Folds the level away around the player's tile, offers the levels the map leads on to (left to right in the map's
## top-to-bottom order) and carries the tile into the chosen one.
func _leave_level() -> void:
	_loading = true
	if is_instance_valid(_hovered):
		_hovered.set_hovered(false)
	_hovered = null
	var run := SaveManager.run_data
	var tile_id := leader().tile_id
	await board.play_outro(tile_id)
	var links := RunMap.next(run, RunMap.current_index(run))
	links.sort_custom(func(a: int, b: int): return float(RunMap.node(run, a).row) < float(RunMap.node(run, b).row))
	var target := await _exit_choice.choose(links)
	run.path.append(target)
	load_level(board.get_tile(tile_id))


## Opens the building's menu; the board waits until it's closed.
func _use_building(building: Building) -> void:
	_loading = true
	building.set_hovered(false)
	_hovered = null
	if building.kind == Building.Kind.SHOP:
		await _shop(building)
	else:
		await _bank(building)
	_loading = false


## The shop menu until the player closes it. Buying shows the die or item as an award (with the swap / replace when
## the pool or slots are full), or a face upgrade's choice; the price is only paid if it's taken, and it's sold out after.
func _shop(shop: Building) -> void:
	var run := SaveManager.run_data
	while true:
		var index := await _shop_menu.choose(shop.stock, shop.sold)
		if index == -1:
			return
		var offer := shop.stock[index]
		var price := ShopStock.price(offer)
		var source := tr("SHOP_SOURCE_PRICE") % price
		var taken: bool
		if offer is DieType:
			taken = await _award.present(offer, source, SaveManager.run_data.max_dice)
		elif offer is UpgradeOffer:
			taken = await _upgrade.present(source)
		else:
			taken = await _item_award.present(offer, source)
		if taken:
			run.spend_gold(price)
			shop.sold[index] = true
			if offer is UpgradeOffer:
				run.upgrades_bought += 1
			leader().popup("-%d" % price, Color(1, 0.82, 0.3))


## One deposit or withdrawal, then the bank closes. Banked gold lives in the progression, which is saved straight
## away - so the level's checkpoint takes the same change, or quitting and resuming the level would bank it twice.
func _bank(bank: Building) -> void:
	var amount := await _bank_menu.choose()
	if amount == 0:
		return
	var index := RunMap.current_index(SaveManager.run_data)
	for run: RunData in [SaveManager.run_data, SaveManager.run_checkpoint]:
		if run:
			run.gold = maxi(run.gold - amount, 0)
			run.bank_used_at = index
	SaveManager.progression_data.gold_in_bank += amount
	SaveManager.save_data()
	bank.close()
	turn.clear_hint = _clear_hint(index)
	turn._refresh()
	bank.popup(tr("POPUP_BANKED") % amount if amount > 0 else "+%d" % -amount, Color(1, 0.82, 0.3))


func _process(delta: float) -> void:
	if not board:
		return
	_update_hover()
	_update_die_tip(delta)
	if _grid_overlay:
		_grid_overlay.show_pick(turn.hovered_tile, board.last_pick_point)
	_update_tile_info()
	_update_readout()
	_check_challenges()


## Unlocks (and announces) the reward of any challenge the run in progress has just completed. Saved straight away: an
## unlock is for good, even if the level is later resumed from its checkpoint.
func _check_challenges() -> void:
	var run := SaveManager.run_data
	if not run.progress_changed or _ended:
		return
	run.progress_changed = false
	var earned := SaveManager.progression_data.complete_challenges(run)
	if earned.size() > 0:
		SaveManager.save_data()
		_unlock_toast.announce(earned)


## True while a screen over the board takes the input.
func _overlay_open() -> bool:
	return _enemy_details.visible or _ended or _award.visible or _item_award.visible or _upgrade.visible or _unlock_reveal.visible or _menu_open()


func _unhandled_input(event: InputEvent) -> void:
	if _overlay_open():
		return
	if event.is_action_pressed("dice_pool"):
		_toggle_pool_view()
	elif _pool_view.visible:
		return
	elif event.is_action_pressed("map") and not character_picker.visible:
		_map_view.toggle()
	elif _map_view.visible:
		return
	elif event.is_action_pressed("select") and _hovered is Building:
		_use_building(_hovered)


func _on_turn_state_changed(state: TurnController.State) -> void:
	if state == TurnController.State.GAME_OVER:
		_end_run(ProgressionData.Outcome.DEFEAT)
	elif state == TurnController.State.LEVEL_CLEAR:
		var run := SaveManager.run_data
		run.levels_cleared += 1
		if RunMap.next(run, RunMap.current_index(run)).is_empty():
			_end_run(ProgressionData.Outcome.VICTORY)
			return
		# Chests left behind are lost, and the level is left once the award is dealt with
		_loading = true
		await board.clear_loot()
		if RunMap.level(run, RunMap.current_index(run)).type == LevelData.Type.BOSS:
			await _boss_bonus()
		await _level_award()
		_loading = false
		# Shops and banks stay open until the player chooses to move on
		if not board.get_buildings().is_empty():
			var cleared := board
			action_list.show_leave(true)
			await action_list.leave_pressed
			action_list.show_leave(false)
			# A debug restart while waiting builds a new level, which waits for its own press
			if board != cleared:
				return
		await _leave_level()


## Defeating a boss (the final one aside - the run ends): a full heal for the party, statuses cleared and a bigger pool
## cap.
func _boss_bonus() -> void:
	var run := SaveManager.run_data
	run.max_dice += boss_max_dice
	run.heal_party()
	for piece in party:
		piece.poisoned = false
		piece.stunned = false
		piece.frozen_next = false
		piece.burn = 0
		piece.popup(tr("POPUP_LEVEL_UP"), Color(0.5, 1.0, 0.4))
	await get_tree().create_timer(Anim.t(0.8)).timeout
	if boss_max_dice > 0:
		leader().popup(tr("POPUP_MAX_DICE") % boss_max_dice, Color(1.0, 0.82, 0.35))
		await get_tree().create_timer(Anim.t(0.8)).timeout


## Ends the run (stats into the progression, save cleared) and shows the summary over the board.
func _end_run(outcome: ProgressionData.Outcome) -> void:
	_ended = true
	if _map_view.visible:
		_map_view.toggle()
	if outcome == ProgressionData.Outcome.VICTORY:
		await get_tree().create_timer(Anim.t(VICTORY_DELAY)).timeout
	var ids: Array[String] = SaveManager.run_data.party.duplicate()
	# Recording the run adds the bosses beaten to each member's, which earns their permanent upgrades
	var finished := SaveManager.end_run(outcome)
	await _permanent_upgrades(ids)
	# Challenges only the run's end can complete (winning a run, say)
	var earned := SaveManager.progression_data.complete_challenges()
	if earned.size() > 0:
		SaveManager.save_data()
	hud.visible = false
	_challenge.visible = false
	game_over.show_screen(finished, outcome, earned, turn.out_of_turns)


func _on_exit_pressed() -> void:
	if await confirm_dialog.ask(tr("DIALOG_MAIN_MENU_TITLE"), tr("DIALOG_MAIN_MENU_MESSAGE")):
		SaveManager.save_data()
		SceneManager.change_scene(MAIN_MENU_SCENE)


## Shows what the hovered die's symbols do, next to the mouse, while it stays hovered (dice in the tray aren't Controls,
## so its [Tooltip] is placed by hand).
func _update_die_tip(delta: float) -> void:
	var index := turn.hovered_die if Tooltip.enabled() and turn.hovered_die < turn.results.size() else -1
	if index != _die_tip_index:
		_die_tip_index = index
		_die_tip_time = 0.0
		if _die_tip:
			_die_tip.queue_free()
			_die_tip = null
	if index == -1:
		return
	_die_tip_time += delta
	if _die_tip == null and _die_tip_time >= Tooltip.delay():
		var result := turn.results[index]
		_die_tip = Tooltip.panel(HelpText.die_title(result.die_type), HelpText.face_rows(result.display_face()))
		_die_tip_layer.add_child(_die_tip)
	if _die_tip:
		# Above and to the right of the mouse, kept on screen
		var mouse := get_viewport().get_mouse_position()
		var screen := get_viewport().get_visible_rect().size
		var at := mouse + Vector2(24, -_die_tip.size.y - 16)
		_die_tip.position = at.clamp(Vector2.ZERO, screen - _die_tip.size)


## Names the tile under the mouse above the dice row - not while the mouse is over a die or a panel, or something
## covers the board.
func _update_tile_info() -> void:
	_info_tile = -1
	if not (_loading or _overlay_open() or _map_view.visible or _pool_view.visible or character_picker.visible or dice_tray.rolling):
		var mouse := get_viewport().get_mouse_position()
		if get_viewport().gui_get_hovered_control() == null and dice_tray.get_die_at(mouse) == -1:
			_info_tile = board.tile_at_screen(camera_rig.camera, mouse)
	if board.has_tile(_info_tile):
		_tile_info.show_tile(board, _info_tile)
	else:
		_tile_info.clear()


# ===========================================================================================================================================
# Debug
# ===========================================================================================================================================


## Answers the DebugConsole's run commands (see DebugConsole.COMMANDS for what each does). Returns the reply; one
## starting with DebugConsole.ERROR_MARK is an error.
func _on_debug_command(command: String, args: PackedStringArray) -> String:
	if _ended:
		return _debug_error("The run is over.")
	if _overlay_open() or _map_view.visible or _pool_view.visible or character_picker.visible or not board:
		return _debug_error("Close the open screen first.")
	var run := SaveManager.run_data
	match command:
		"levelInfo":
			return _debug_level_info()
		"setLevel":
			return _debug_set_level(args)
		"setNextLevels":
			return _debug_set_next_levels(args)
		"restart":
			if not _can_debug(true):
				return _debug_error(DEBUG_NOT_READY)
			run.heal_party()
			load_level()
			return "Restarted %s." % RunMap.level(run, RunMap.current_index(run)).id
		"mystery":
			if not _can_debug():
				return _debug_error(DEBUG_NOT_PLANNING)
			return _debug_mystery()
		"listPool":
			return _debug_pool_text()
		"setDice":
			var ids := _debug_die_ids(args)
			if ids.is_empty():
				return _debug_error("Unknown die id in '%s'. 'debug: listDice' lists them." % " ".join(args))
			run.set_dice(ids)
			return _debug_pool_changed()
		"addDie":
			var ids := _debug_die_ids(args.slice(0, 1))
			var count := _debug_count(args)
			if ids.is_empty() or count < 1:
				return _debug_error("Usage: debug: addDie <die id> [count], e.g. 'debug: addDie attack 2'.")
			for i in count:
				run.add_die(ids[0])
			return _debug_pool_changed()
		"removeDie":
			var id := args[0].to_lower()
			var count := _debug_count(args)
			if count < 1:
				return _debug_error("Usage: debug: removeDie <die id> [count].")
			if not run.dice.has(id):
				return _debug_error("The player has no '%s' die." % id)
			for i in count:
				var at := -1
				for index in run.removable_dice():
					if run.dice[index] == id:
						at = index
				if run.removable_dice().size() <= 1 or at == -1:
					break
				run.remove_die(at)
			return _debug_pool_changed()
		"faceUpgrade":
			if not _can_debug(true):
				return _debug_error(DEBUG_NOT_READY)
			var count := maxi(args[0].to_int(), 1) if args.size() > 0 and args[0].is_valid_int() else 1
			_debug_face_upgrade(count)
			return "Spend %d face upgrade(s)." % count
		"reroll":
			if not _can_debug():
				return _debug_error(DEBUG_NOT_PLANNING)
			turn.debug_pool.clear()
			turn.start_turn(false)
			return "Re-rolled."
		"showcase":
			if not _can_debug():
				return _debug_error(DEBUG_NOT_PLANNING)
			return _debug_showcase()
		"heal":
			run.heal_party()
			var healths := PackedStringArray()
			for m in run.party.size():
				healths.append("%d / %d" % [run.health(m), run.max_health(m)])
			return "Health %s." % ", ".join(healths)
		"addGold":
			if not args[0].is_valid_int():
				return _debug_error("Usage: debug: addGold <amount>, e.g. 'debug: addGold 100'.")
			run.gold = maxi(run.gold + args[0].to_int(), 0)
			return "Gold %d." % run.gold
		"losOverlay":
			turn.show_los = not turn.show_los
			turn._refresh()
			return "Line of sight overlay %s." % _on_off(turn.show_los)
		"tileOverlay":
			_toggle_grid_overlay()
			return "Tile overlay %s." % _on_off(_grid_overlay != null)
		"readout":
			_readout = not _readout
			if not _readout:
				DebugConsole.set_readout("")
			return "Readout %s." % _on_off(_readout)
	return _debug_error("'%s' isn't handled by the run." % command)


static func _debug_error(text: String) -> String:
	return DebugConsole.ERROR_MARK + text


static func _on_off(on: bool) -> String:
	return "on" if on else "off"


func _can_debug(allow_cleared: bool = false) -> bool:
	var cleared := turn.state == TurnController.State.LEVEL_CLEAR
	return not _loading and (turn.state == TurnController.State.PLAN or (allow_cleared and cleared))


func _can_force_next() -> bool:
	return not _loading and not RunMap.next(SaveManager.run_data, RunMap.current_index(SaveManager.run_data)).is_empty()


## "<index> <level id> (<type>, <biome id>)" for the map node at [index].
static func _debug_node_text(run: RunData, index: int) -> String:
	var level := RunMap.level(run, index)
	return "[%d] %s (%s, %s)" % [index, level.id, DebugConsole.type_name(level.type), RunMap.biome(run, index).id]


func _debug_level_info() -> String:
	var run := SaveManager.run_data
	var index := RunMap.current_index(run)
	var lines := PackedStringArray(["Current: " + _debug_node_text(run, index)])
	var links := RunMap.next(run, index)
	if links.is_empty():
		lines.append("Next: none (the run ends here)")
	for target in links:
		lines.append("Next:    " + _debug_node_text(run, target))
	return "\n".join(lines)


## Replaces the current level (and maybe its biome) for good in this run's map and its checkpoint, and restarts it
## at full health. It still leads where the replaced level did.
func _debug_set_level(args: PackedStringArray) -> String:
	if not _can_debug(true):
		return _debug_error(DEBUG_NOT_READY)
	var run := SaveManager.run_data
	var index := RunMap.current_index(run)
	var biome := RunMap.biome(run, index)
	if args.size() > 1:
		biome = Database.get_content("biomes", StringName(args[1].to_lower()))
		if not biome:
			return _debug_error("Unknown biome '%s'. 'debug: listBiomes' lists them." % args[1])
	var level := _debug_pick_level(args[0], biome)
	if not level:
		return _debug_error("No level '%s'. 'debug: listLevels' lists the ids; types are %s." % [args[0], ", ".join(DebugConsole.type_names())])
	# A boss level id on its own brings its biome (and so its boss)
	if args.size() == 1:
		biome = _debug_boss_biome(level.id, biome)
	for data: RunData in [run, SaveManager.run_checkpoint]:
		if data:
			RunMap.node(data, index).level = String(level.id)
			RunMap.node(data, index).biome = String(biome.id)
	run.heal_party()
	load_level()
	return "This level is now " + _debug_node_text(run, index) + "."


## Replaces every level the current one leads to, for good in this run's map and its checkpoint (so it survives
## quitting). Each keeps its biome unless [code]args[1][/code] names one.
func _debug_set_next_levels(args: PackedStringArray) -> String:
	if not _can_force_next():
		return _debug_error("This level leads nowhere, or a level is loading.")
	var run := SaveManager.run_data
	var forced: BiomeData = null
	if args.size() > 1:
		forced = Database.get_content("biomes", StringName(args[1].to_lower()))
		if not forced:
			return _debug_error("Unknown biome '%s'. 'debug: listBiomes' lists them." % args[1])
	var lines := PackedStringArray()
	for target in RunMap.next(run, RunMap.current_index(run)):
		var biome := forced if forced else RunMap.biome(run, target)
		var level := _debug_pick_level(args[0], biome)
		if not level:
			return _debug_error("No level '%s'. 'debug: listLevels' lists the ids; types are %s." % [args[0], ", ".join(DebugConsole.type_names())])
		if not forced and args[0].to_lower() not in DebugConsole.LEVEL_TYPES:
			biome = _debug_boss_biome(level.id, biome)
		for data: RunData in [run, SaveManager.run_checkpoint]:
			if data:
				RunMap.node(data, target).level = String(level.id)
				RunMap.node(data, target).biome = String(biome.id)
		lines.append("Next:    " + _debug_node_text(run, target))
	return "\n".join(lines)


## The level [text] names: a level id, or a type (see DebugConsole.LEVEL_TYPES) for a random level of it sized for
## [biome] - a boss is the biome's own boss level. Null if there's none.
func _debug_pick_level(text: String, biome: BiomeData) -> LevelData:
	var key := text.to_lower()
	if key not in DebugConsole.LEVEL_TYPES:
		return Database.get_content("levels", StringName(key))
	var type: LevelData.Type = DebugConsole.LEVEL_TYPES[key]
	if type == LevelData.Type.BOSS and biome.boss_level != &"":
		return Database.get_content("levels", biome.boss_level)
	# Combat levels with no stage are retired
	var in_use := func(level: LevelData) -> bool: return level.type == type and (level.stage > 0 or type in [LevelData.Type.SHOP, LevelData.Type.SHOP_BANK])
	var levels := Database.get_all("levels").filter(in_use)
	var sized := levels.filter(func(level: LevelData): return level.stage == 0 or level.stage == biome.stage())
	if sized.size() > 0:
		return sized.pick_random()
	return levels.pick_random() if levels.size() > 0 else null


## The biome whose boss level is [level_id], or [fallback].
static func _debug_boss_biome(level_id: StringName, fallback: BiomeData) -> BiomeData:
	for biome: BiomeData in Database.get_all("biomes"):
		if biome.boss_level == level_id:
			return biome
	return fallback


## [args] as die ids, or empty if any isn't a die.
static func _debug_die_ids(args: PackedStringArray) -> Array[String]:
	var ids: Array[String] = []
	for arg in args:
		var id := arg.to_lower()
		if not Database.get_content("dice", StringName(id)):
			return []
		ids.append(id)
	return ids


## The optional count in [code]args[1][/code]: 1 if absent, 0 if it isn't a whole number.
static func _debug_count(args: PackedStringArray) -> int:
	if args.size() < 2:
		return 1
	return maxi(args[1].to_int(), 0) if args[1].is_valid_int() else 0


## Opens [count] face upgrades for the pool; re-rolls after if planning, so they show at once.
func _debug_face_upgrade(count: int) -> void:
	if await _upgrade.present("Debug", count) and _can_debug():
		turn.debug_pool.clear()
		turn.start_turn(false)


## After the dice changed: raises the pool cap to fit, and re-rolls if planning.
func _debug_pool_changed() -> String:
	var run := SaveManager.run_data
	run.max_dice = maxi(run.max_dice, run.dice.size())
	var text := _debug_pool_text()
	if _can_debug():
		turn.debug_pool.clear()
		turn.start_turn(false)
		return text + "\nRe-rolled."
	return text + "\nUsed from the next roll."


static func _debug_pool_text() -> String:
	var run := SaveManager.run_data
	var counts: Dictionary[String, int] = {}
	for id in run.dice:
		counts[id] = counts.get(id, 0) + 1
	var parts := PackedStringArray()
	for id in counts:
		parts.append(id if counts[id] == 1 else "%s x%d" % [id, counts[id]])
	return "Dice (%d / %d): %s" % [run.dice.size(), run.max_dice, ", ".join(parts)]


## Re-rolls this turn with one showcase die per rarity, alternating designs.
func _debug_showcase() -> String:
	var all := Database.get_all("dice_debug")
	all.sort_custom(func(a: DieType, b: DieType): return a.rarity < b.rarity)
	turn.debug_pool.assign(all)
	var designs := Database.get_all("die_designs")
	turn.debug_design = designs[_showcase_design % designs.size()]
	_showcase_design += 1
	turn.start_turn(false)
	return "Showcase dice in the %s design." % turn.debug_design.id


## Puts a Mystery piece on this level now (where one would go), if anything is still locked and there isn't one already.
func _debug_mystery() -> String:
	if board.pieces_root.get_children().any(func(piece: Node): return piece is Mystery):
		return _debug_error("There's a Mystery piece here already.")
	if SaveManager.progression_data.locked_content().is_empty():
		return _debug_error("Nothing is left to unlock.")
	var cells := _mystery_cells(leader().tile_id)
	if cells.is_empty():
		return _debug_error("No free tile for it.")
	board.spawn_mystery(cells.pick_random()).play_intro()
	return "Placed a Mystery piece."


func _toggle_grid_overlay() -> void:
	if _grid_overlay:
		_grid_overlay.queue_free()
		_grid_overlay = null
	else:
		_grid_overlay = GridOverlay.new()
		board.add_child(_grid_overlay)
		_grid_overlay.setup(board)


## Keeps the console's readout (rolled dice, hovered cell and path cost) current while it's on.
func _update_readout() -> void:
	if not _readout:
		return
	var lines := PackedStringArray()
	if turn.results.size() > 0:
		lines.append("Rolled: " + ", ".join(turn.results.map(func(r: DieResult): return r.describe())))
	if board.has_tile(_info_tile):
		var line := "Cell %s" % board.get_tile(_info_tile).coords
		if turn._move_ctx and turn._move_ctx.costs.has(_info_tile):
			line += "  |  path cost %d" % turn._move_ctx.costs[_info_tile]
		lines.append(line)
	DebugConsole.set_readout("\n".join(lines) if lines.size() > 0 else "Readout")
