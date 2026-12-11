class_name TurnController
extends Node

## Runs the turn: roll the pool, apply buffs, plan a sequence of actions (move, attack), commit, resolve, then
## the enemy turn (enemies move and attack). Defence dice aren't planned: they're held for the whole turn and the
## player spends them whenever they're hit (retaliation, first strikes, enemy attacks). Planning works on a
## TurnState simulated from the start of the turn through the planned actions, rebuilt whenever the plan
## changes; actions that become invalid are dropped. Before planning, the re-roll prompt lets the player roll some of the
## dice again (Yahtzee style, [method _reroll]); heal dice heal once it's over. While planning, the player sees what each
## enemy is forecast to do once the plan has played out ([method forecast_enemy_turn]).

signal state_changed(state: State)
## The player clicked an enemy while no dice were selected
signal enemy_inspected(enemy: Enemy)
signal _block_confirmed
## Redirect: the player picked the enemy the hit goes to

enum State { IDLE, ROLL, PLAN, RESOLVE, ENEMY_TURN, LEVEL_CLEAR, GAME_OVER }

## Localisation keys of the state names shown in the turn plan header
const STATE_NAMES: Dictionary[State, String] = {
	State.IDLE: "STATE_IDLE", State.ROLL: "STATE_ROLL", State.PLAN: "STATE_PLAN", State.RESOLVE: "STATE_RESOLVE",
	State.ENEMY_TURN: "STATE_ENEMY_TURN", State.LEVEL_CLEAR: "STATE_LEVEL_CLEAR", State.GAME_OVER: "STATE_GAME_OVER",
}

const PATH_DOT_SPACING: float = 0.22
const ARROW_LENGTH: float = 0.55
## Row dice raise this far (tray units) when selected / hovered
const SELECTED_LIFT: float = 0.45
const HOVER_LIFT: float = 0.15
## Kill gold grows by this share of the enemy's gold per level entered
const GOLD_PER_DEPTH: float = 0.04
## Extra damage for a hit whose knockback has nowhere to go (a wall, an obstacle, another piece or the board's edge)
const PIN_BONUS: int = 1
const PIN_COLOR: Color = Color(1.0, 0.7, 0.4)
## Damage a player's charge deals to each enemy it passes (however many charge symbols), and the tiles it drags each
## one it knocks aside (as the Overseer's)
const CHARGE_DAMAGE: int = 1
const CHARGE_DRAG: int = 2
## Momentum: the player's first attack after moving at least this many tiles (since their last attack) deals this much
## more. Abilities can change both ([method Ability.momentum_bonus_change], [method Ability.momentum_tiles_change])
const MOMENTUM_TILES: int = 3
const MOMENTUM_BONUS: int = 1
## Standing firm: while the player has moved no more than this many tiles this turn, every hit on them is blocked by
## this much more ([method Ability.steady_bonus_change])
const STEADY_TILES: int = 0
const STEADY_BONUS: int = 1
const MOVEMENT_BONUS_COLOR: Color = Color(0.55, 0.9, 1.0)
## Popup for damage from hazardous terrain
const HAZARD_COLOR: Color = Color(1.0, 0.45, 0.3)
## Re-rolls every turn starts with; abilities can add more ([method Ability.extra_rerolls])
const REROLLS_PER_TURN: int = 1
const REROLL_PROMPT: PackedScene = preload("res://scenes/ui/reroll_prompt/reroll_prompt.tscn")
const RIPOSTE_COLOR: Color = Color(0.65, 0.6, 1.0)
## Enemy intents: paths, ghosts, arcs and damage labels
const INTENT_COLOR: Color = Color(1.0, 0.6, 0.2)
const INTENT_GHOST_TINT: Color = Color(1.0, 0.75, 0.6)
const INTENT_GHOST_FLASH: Color = Color(1.0, 0.45, 0.15, 0.25)
## How see-through the ghost of where an enemy will end up is
const INTENT_GHOST_OPACITY: float = 0.4
## Height of a forecast path above the tiles
const INTENT_PATH_LIFT: float = 0.1
const INTENT_LABEL_SIZE: int = 40
## Localisation keys saying when each kind of active can be used, for the ability buttons' tooltips
const USE_HINTS: Dictionary[Ability.Use, String] = {
	Ability.Use.ATTACK: "TIP_ABILITY_USE_ATTACK", Ability.Use.BLOCK: "TIP_ABILITY_USE_BLOCK",
	Ability.Use.ACTION: "TIP_ABILITY_USE_ACTION", Ability.Use.MOVE: "TIP_ABILITY_USE_MOVE",
}

var state: State = State.IDLE
var turn_number: int = 0
var board: Board
var player: Player
var dice_tray: DiceTray
var action_list: ActionList
var confirm_dialog: ConfirmDialog
var sacrifice_dialog: SacrificeDialog
var block_prompt: BlockPrompt
var attack_preview: AttackPreview

var results: Array[DieResult] = []
var actions: Array[PlannedAction] = []
## Pool indices currently selected for the next action
var selected: Array[int] = []
var hovered_tile: int = -1
var hovered_die: int = -1
## Debug: show line of sight from the planned position
var show_los: bool = false
## Debug: if set, the next roll uses these dice instead of the run's pool
var debug_pool: Array[DieType] = []
var debug_design: DieDesign
## Shown once the level is clear; set by the run
var clear_hint: String = tr("HINT_LEVEL_CLEAR")

## Buff dice spent automatically when the row formed
var _auto_used: Array[int] = []
## Plan simulated up to the insertion point (end of the list, or the action being edited)
var _insert_state: TurnState
var _end_state: TurnState
var _move_ctx: MoveContext
var _reachable: Array[int] = []
## Enemy tiles the selected attack dice can target
var _targets: Array[int] = []
## Damage taken this turn
var _damage_taken: int = 0
## Resolution: one entry per strike an enemy made back this turn; each uses up one of its attacks in the enemy turn
var _retaliated: Array[Enemy] = []
## Held defence dice spent blocking hits
var _spent: Array[int] = []
## Active ability uses left (ability id -> uses; a charge active has 1 while charged); planning simulates its own copy
## in TurnState.uses
var _uses: Dictionary = {}
## Charge actives that have been used and are charging again: ability id -> charge so far
var _charges: Dictionary = {}
## A die has been sacrificed this level: the last stand is offered once per level
var _sacrificed: bool = false
## Effects lasting the rest of this turn (see Ability.grants_boosts)
var _boosts: Array[StringName] = []
## Planning: the move active armed (the next tile clicked is its target)
var _dashing: DashAbility
## Resolution: an enemy is striking back (retaliation or first strike), so a redirect can be offered
var _striking_back: bool = false
## Redirect: the enemies the hit is sent on to, and how much harder it lands
var _redirect_to: Array[Enemy] = []
var _redirect_multiplier: int = 1
## The player's fire came from a boss (counts against the no-boss-damage challenge)
var _burn_from_boss: bool = false
## Planning: attack actives armed for the next attack
var _armed: Array[Ability] = []
## Player attacks resolved this turn (the first can be a crit, see AttackContext.first_attack)
var _attacks_made: int = 0
## Tiles the player has moved this turn, and since their last attack (momentum and standing firm)
var _moved: int = 0
var _moved_since_attack: int = 0
## Block prompt: the block actives offered, and the one the player chose, if any
var _block_offer: Array[Ability] = []
var _block_with: Ability
## Block prompt: the enemy whose hit the player is choosing held defence dice for, and the dice chosen
var _blocking: Enemy
var _blocking_damage: int = 0
var _block_selected: Array[int] = []
## One turn plan entry per enemy attack on the player, as [line, note]
var _enemy_log: Array[Array] = []
## Shown in place of the usual hint until the plan next changes
var _hint_note: String = ""
## The last block used a dodge face, or a riposte face
var _dodged: bool = false
var _riposte: bool = false
## Enemies hurt by a riposte, with their health and shield (x, y) before it: they react (or die) once they've finished
## acting ([method _settle_ripostes])
var _riposted: Dictionary[Enemy, Vector2i] = {}
## Enemies that attacked in a turn taken before the player's this round: they don't retaliate
var _attacked_first: Array[Enemy] = []
## True once the enemies have taken this round's turn before the player's, so there isn't another after it
var _enemies_acted: bool = false
var _order_prompt: TurnOrderPrompt
var _ability_bar: AbilityBar
var _equipment_bar: EquipmentBar
var _editing: PlannedAction
## Planned actions played out so far this turn (greyed out in the turn plan)
var _played: int = 0
var _edit_index: int = -1
var _ghost: Cutout
var _path_dots: Node3D
## Re-rolls left this turn
var _rerolls_left: int = 0
## Pool indices kept back from a re-roll: they can't be re-rolled again this turn
var _banked: Array[int] = []
## Re-roll prompt (start of the turn, before planning): picking the dice to roll again, and the ones picked
var _rerolling: bool = false
var _reroll_selected: Array[int] = []
var _reroll_prompt: RerollPrompt
## Bumped whenever the plan is re-simulated, so the enemy forecast knows to redo itself
var _plan_version: int = 0
## Enemy intents for the plan as it stands (with the hovered draft action, if any), and what they were worked out for
var _intents: Array[EnemyIntent] = []
var _intent_key: String = ""
var _intent_root: Node3D
## Standing-firm block the forecast plan leaves the player, against each hit
var _intent_steady: int = 0


func setup(run_board: Board, run_player: Player, tray: DiceTray, list: ActionList, dialog: ConfirmDialog, last_stand: SacrificeDialog, prompt: BlockPrompt, preview: AttackPreview) -> void:
	attack_preview = preview
	board = run_board
	player = run_player
	dice_tray = tray
	action_list = list
	confirm_dialog = dialog
	sacrifice_dialog = last_stand
	block_prompt = prompt
	# Active ability uses and charge are per level; setup runs for every level
	_uses = new_uses()
	_charges.clear()
	_sacrificed = false
	if not block_prompt.block_pressed.is_connected(_block_confirmed.emit):
		block_prompt.block_pressed.connect(_block_confirmed.emit)
		block_prompt.take_pressed.connect(_take_hit)
	if not action_list.play_pressed.is_connected(commit):
		action_list.play_pressed.connect(commit)
		action_list.rewind_requested.connect(rewind_to)
		action_list.edit_requested.connect(edit)
		action_list.delete_requested.connect(delete)
	if _order_prompt == null:
		_order_prompt = TurnOrderPrompt.new()
		add_child(_order_prompt)
		_order_prompt.pressed.connect(_enemies_first_pressed)
		_reroll_prompt = REROLL_PROMPT.instantiate()
		add_child(_reroll_prompt)
		_reroll_prompt.pressed.connect(_reroll_pressed)
		_ability_bar = AbilityBar.new()
		add_child(_ability_bar)
		_ability_bar.pressed.connect(_ability_pressed)
		_equipment_bar = EquipmentBar.new()
		add_child(_equipment_bar)
		_equipment_bar.pressed.connect(_ability_pressed)
		_equipment_bar.equipment_changed.connect(_refresh_controls)
		state_changed.connect(func(_s: State): _refresh_controls())
	_order_prompt.row_y = dice_tray.row_screen_y
	action_list.row_y = dice_tray.row_screen_y
	_ability_bar.row_y = dice_tray.row_screen_y
	_equipment_bar.row_y = dice_tray.row_screen_y
	_create_previews()


## Rolls the pool, offers the re-roll, applies heals and starts planning. [new_turn] false re-rolls the current turn
## (debug).
func start_turn(new_turn: bool = true) -> void:
	if new_turn:
		turn_number += 1
		SaveManager.run_data.turns += 1
		_boosts.clear()
		# Enemies set on fire last round burn now (a bomber dying in the flames can take the player with it)
		await _burn_tick()
		if _player_dead():
			await _game_over()
			return
	_sync_enemies()
	results.clear()
	_end_state = null
	actions.clear()
	selected.clear()
	_auto_used.clear()
	_spent.clear()
	_enemy_log.clear()
	_retaliated.clear()
	_attacked_first.clear()
	_enemies_acted = false
	_armed.clear()
	_editing = null
	_dashing = null
	_attacks_made = 0
	_moved = 0
	_moved_since_attack = 0
	_played = 0
	_rerolls_left = rerolls_per_turn()
	_banked.clear()
	_end_reroll_pick()
	# Levels without enemies are clear from the start
	if board.get_enemies(true).is_empty():
		_set_state(State.LEVEL_CLEAR)
		_refresh()
		return
	# Player status effects come first: poison bites, fire burns, a stun (from the enemy turn) costs the whole turn
	if player.poisoned:
		player.popup(tr("POPUP_POISON"), Color(0.5, 1.0, 0.4))
		await _hurt_player(1, "-1")
		if _player_dead():
			await _game_over()
			return
	if player.burn > 0:
		var burn := player.burn
		player.burn = 0
		player.popup(tr("POPUP_BURNING"), Color(1.0, 0.55, 0.2))
		await _hurt_player(burn, "-%d" % burn, _burn_from_boss)
		_burn_from_boss = false
		if _player_dead():
			await _game_over()
			return
	# Poison and burning don't count against the end-of-round heal (Ability.round_heal), so a quiet turn can
	# still cure the poison
	_damage_taken = 0
	# Starting on hazardous terrain hurts, past any defence (and it does count against the heal)
	var hazard := board.hazard_damage(player.tile_id) if new_turn else 0
	if hazard > 0:
		player.popup(tr("POPUP_HAZARD"), HAZARD_COLOR)
		await _hurt_player(hazard, "-%d" % hazard)
		if _player_dead():
			await _game_over()
			return
	# A freeze (from a hit in the last round) slows this turn's movement
	player.frozen = player.frozen_next
	player.frozen_next = false
	if player.stunned:
		await _offer_stun_cure()
	if _stun_blocks(player):
		_set_state(State.ENEMY_TURN)
		await get_tree().create_timer(Anim.t(0.5)).timeout
		await _finish_turn()
		return
	_set_state(State.ROLL)
	_refresh()
	results = await dice_tray.roll(_pool(), _design())
	await _apply_buffs(results)
	_set_state(State.PLAN)
	_replan()
	await _start_reroll_pick()


## Sum of the values of [dice] (pool indices), including buffs.
func dice_value(dice: Array[int]) -> int:
	var total := 0
	for i in dice:
		total += results[i].value()
	return total


## Movement search for [dice] from the simulated [sim] state; a teleport only if every die has the teleport symbol
## (or an ability makes every move one), otherwise a charge if every die has the charge symbol. Abilities can change
## costs, budget or teleport.
func move_context(sim: TurnState, dice: Array[int]) -> MoveContext:
	var ctx := MoveContext.new(sim.player_tile, dice_value(dice), board.move_cost, player)
	ctx.teleport = dice.size() > 0 and dice.all(_has_teleport)
	ctx.ignored = sim.dead_enemies()
	for ability in abilities():
		var budget := ctx.budget
		var teleport := ctx.teleport
		var cost := ctx.cost_func
		ability.modify_move(ctx)
		# Name every ability that changed the move, for the turn plan
		if ctx.budget != budget:
			ctx.notes.append("%s %+d" % [ability.display_name, ctx.budget - budget])
		elif ctx.teleport and not teleport:
			ctx.notes.append(tr("DETAIL_ABILITY_TELEPORTS") % ability.display_name)
		elif ctx.cost_func != cost:
			ctx.notes.append(ability.display_name)
	ctx.charge = not ctx.teleport and dice.size() > 0 and dice.all(_has_charge)
	# Frozen: half the movement, rounded up - teleports aren't slowed
	if player.frozen and not ctx.teleport:
		ctx.budget = ceili(ctx.budget / 2.0)
		ctx.notes.append(tr("DETAIL_FROZEN") % ctx.budget)
	return ctx


## The dice values summed, e.g. "3 + 2 = 5" (just "5" for one die), with buffs noted.
func dice_sum_text(dice: Array[int]) -> String:
	if dice.is_empty():
		return ""
	var values: PackedStringArray = []
	for i in dice:
		values.append(str(results[i].value()))
	var text := values[0] if values.size() == 1 else "%s = %d" % [" + ".join(values), dice_value(dice)]
	var buffed := 0
	for i in dice:
		buffed += results[i].applied_bonus()
	if buffed > 0:
		text += "  (" + tr("DETAIL_BUFFED") % buffed + ")"
	return text


## Second line of a movement entry in the turn plan: how the dice add up and everything that changes the move.
func move_breakdown(dice: Array[int], ctx: MoveContext, target: int = -1) -> String:
	var parts: PackedStringArray = [dice_sum_text(dice)]
	if is_teleport_lost(dice):
		parts.append(tr("NOTE_TELEPORT_LOST"))
	elif ctx.teleport:
		parts.append(tr("DETAIL_TELEPORT"))
	elif ctx.charge:
		parts.append(tr("DETAIL_CHARGE") % CHARGE_DAMAGE)
	if is_charge_lost(dice):
		parts.append(tr("NOTE_CHARGE_LOST"))
	parts.append_array(ctx.notes)
	if target != -1 and not ctx.teleport and not ctx.charge and ctx.costs.has(target):
		parts.append(tr("DETAIL_PATH_COST") % [ctx.costs[target], ctx.budget])
	return " · ".join(parts)


## How an attack adds up, for the turn plan: each die (×n where a crit or ability doubles it), flat bonuses, the total.
func attack_sum_text(ctx: AttackContext, dice: Array[int]) -> String:
	if ctx.insta_kill:
		return tr("PLAN_INSTA_KILL_SHORT")
	var values: PackedStringArray = []
	for i in ctx.parts.size():
		values.append(str(ctx.parts[i]) if ctx.part_multipliers[i] == 1 else "%d×%d" % [ctx.parts[i], ctx.part_multipliers[i]])
	var text := " + ".join(values)
	if ctx.bonus != 0:
		text += " %s %d" % ["+" if ctx.bonus > 0 else "−", absi(ctx.bonus)]
	if ctx.multiplier > 1:
		text = "(%s) ×%d" % [text, ctx.multiplier]
	if values.size() > 1 or ctx.bonus != 0 or ctx.multiplier > 1 or ctx.part_multipliers.any(func(m: int): return m > 1):
		text += " = %d" % ctx.raw()
	var notes: PackedStringArray = [text]
	var buffed := 0
	var face_crits := 0
	for i in dice:
		buffed += results[i].applied_bonus()
		face_crits += results[i].face().count(Symbol.Type.CRIT)
	if buffed > 0:
		notes.append(tr("DETAIL_BUFFED") % buffed)
	if face_crits > 0:
		notes.append(tr("NOTE_CRIT") if face_crits == 1 else "%s ×%d" % [tr("NOTE_CRIT"), face_crits])
	if ctx.penetrate > 0 and not ctx.ignore_defence:
		notes.append(tr("DETAIL_PENETRATE") % ctx.penetrate)
	if is_range_lost(dice):
		notes.append(tr("NOTE_RANGE_LOST"))
	notes.append_array(ctx.notes)
	return " · ".join(notes)


# ===========================================================================================================================================
# Abilities & attack contexts
# ===========================================================================================================================================


## Every ability in play: the character's, then each equipped item's.
func abilities() -> Array[Ability]:
	var result: Array[Ability] = []
	if player.character:
		result.append_array(player.character.abilities)
	for item in SaveManager.run_data.equipped():
		result.append_array(item.abilities)
	return result


## Every active ability (the ones the player chooses when to use), once each.
func actives() -> Array[Ability]:
	var result: Array[Ability] = []
	for ability in abilities():
		if ability.active and not result.has(ability):
			result.append(ability)
	return result


## Actives used a particular way, e.g. Ability.Use.BLOCK.
func actives_of(use: Ability.Use) -> Array[Ability]:
	return actives().filter(func(a: Ability): return a.use == use)


## Uses of every active for a fresh level: its uses per level (two copies of an item add up), or 1 for a charge active
## (charged).
func new_uses() -> Dictionary:
	var uses := {}
	for ability in abilities():
		if ability.active:
			uses[ability.id] = 1 if ability.charge_cost > 0 else uses.get(ability.id, 0) + ability.uses_per_level
	return uses


## Charge earned by the turn as planned (or played): 1 for the turn, plus 1 per symbol on the dice left unused.
func charge_gain() -> int:
	var gain := 1
	if _end_state == null:
		return gain
	for result in results:
		if is_die_available(result.index):
			gain += result.pips()
	return gain


## End of a turn: charge actives that are charging gain [method charge_gain], and are ready again once charged.
func _gain_charge() -> void:
	var gain := charge_gain()
	for id in _charges.keys():
		var ability: Ability = _active_by_id(id)
		if ability == null:
			continue
		_charges[id] += gain
		if _charges[id] >= ability.charge_cost:
			_uses[id] = 1
			_charges.erase(id)


## Charge [ability] will have at the end of the turn (while planning: counting a use planned and the charge the plan
## earns), or has now. Its cost while charged.
func charge_preview(ability: Ability) -> int:
	var planning := state == State.PLAN and _end_state != null
	if uses_preview().get(ability.id, 0) > 0:
		return ability.charge_cost
	var points: int = _charges.get(ability.id, 0) if _uses.get(ability.id, 0) <= 0 else 0
	if planning:
		points += charge_gain()
	return mini(points, ability.charge_cost)


func _active_by_id(id: StringName) -> Ability:
	for ability in actives():
		if ability.id == id:
			return ability
	return null


## Spends a use of [ability] for real; a charge active starts charging again from 0.
func _spend(ability: Ability) -> bool:
	if not spend_use(ability, _uses):
		return false
	if ability.charge_cost > 0:
		_charges[ability.id] = 0
	return true


## Attack actives from [wanted] that can still be paid for, spent for real.
func _spend_all(wanted: Array[Ability]) -> Array[Ability]:
	var spent: Array[Ability] = []
	for ability in wanted:
		if _spend(ability):
			spent.append(ability)
	return spent


## How an active stands, for buttons and the top bar: uses left of the total ("1/2"), or for a charge active
## tr("HUD_ABILITY_READY") or its charge (as [method charge_preview]).
func active_status(ability: Ability) -> String:
	var left: int = uses_preview().get(ability.id, 0)
	if ability.charge_cost <= 0:
		return "%d/%d" % [left, new_uses().get(ability.id, 0)]
	if left > 0:
		return tr("HUD_ABILITY_READY")
	return tr("HUD_ABILITY_CHARGE") % [charge_preview(ability), ability.charge_cost]


## What the player heals at the end of this round (Ability.round_heal).
func _round_heal() -> int:
	var total := 0
	for ability in abilities():
		total += ability.round_heal(_damage_taken)
	return total


## Miss chance multiplier for attacks on the player of the run [run] (its character and items).
static func miss_scale_for(run: RunData) -> float:
	var scale := 1.0
	var character: CharacterData = Database.get_content("characters", run.character_id)
	var list: Array[Ability] = []
	if character:
		list.append_array(character.abilities)
	for item in run.equipped():
		list.append_array(item.abilities)
	for ability in list:
		scale *= ability.miss_chance_multiplier()
	return scale


## Applies the player's abilities to every enemy on the board (ranged enemies' range, say). Run whenever enemies may
## have appeared (each turn, after summons).
func _sync_enemies() -> void:
	var change := 0
	for ability in abilities():
		change += ability.enemy_range_change()
	for enemy in board.get_enemies():
		if enemy.range_reduction != -change:
			enemy.range_reduction = -change
			enemy.stats_changed.emit()


## Gives actives equipped mid-level (e.g. from a chest) their uses for this level. Actives already counted keep
## what's left, so swapping an item out and back in doesn't refill it.
func _sync_uses() -> void:
	var fresh := new_uses()
	for id in fresh:
		if not _uses.has(id):
			_uses[id] = fresh[id]


## Uses left as they'll be after the plan (while planning), or as they are now.
func uses_preview() -> Dictionary:
	return _end_state.uses if state == State.PLAN and _end_state else _uses


## Spends one use of [ability] from [uses] if any are left.
static func spend_use(ability: Ability, uses: Dictionary) -> bool:
	if ability == null or uses.get(ability.id, 0) <= 0:
		return false
	uses[ability.id] -= 1
	return true


func player_strikes_first() -> bool:
	return abilities().any(func(a: Ability): return a.strikes_first())


## Momentum bonus for an attack made after [moved] tiles of movement since the player's last attack (0 if too few).
func momentum_bonus(moved: int) -> int:
	if moved < momentum_tiles():
		return 0
	var bonus := MOMENTUM_BONUS
	for ability in abilities():
		bonus += ability.momentum_bonus_change()
	return bonus


## Tiles of movement momentum needs.
func momentum_tiles() -> int:
	var tiles := MOMENTUM_TILES
	for ability in abilities():
		tiles += ability.momentum_tiles_change()
	return maxi(tiles, 1)


## Standing-firm defence bonus against a hit once the player has moved [moved] tiles this turn (0 past the limit).
func steady_bonus(moved: int) -> int:
	if moved > STEADY_TILES:
		return 0
	var bonus := STEADY_BONUS
	for ability in abilities():
		bonus += ability.steady_bonus_change()
	return bonus


## Turn plan notes for a planned move of [tiles] tiles from the simulated [state]: momentum becoming ready, standing
## firm being lost.
func movement_notes(state: TurnState, tiles: int) -> PackedStringArray:
	var notes: PackedStringArray = []
	var momentum := momentum_bonus(state.moved_since_attack + tiles)
	if momentum > 0 and momentum_bonus(state.moved_since_attack) == 0:
		notes.append(tr("DETAIL_MOMENTUM_READY") % momentum)
	if steady_bonus(state.moved) > 0 and steady_bonus(state.moved + tiles) == 0:
		notes.append(tr("DETAIL_STEADY_LOST"))
	return notes


## The player moved [tiles] tiles (a walk, teleport, charge or move active). Knockbacks and pulls don't count.
func note_moved(tiles: int) -> void:
	var was_steady := steady_bonus(_moved) > 0
	var had_momentum := momentum_bonus(_moved_since_attack) > 0
	_moved += tiles
	_moved_since_attack += tiles
	if not had_momentum and momentum_bonus(_moved_since_attack) > 0:
		player.popup(tr("POPUP_MOMENTUM"), MOVEMENT_BONUS_COLOR)
	elif was_steady and steady_bonus(_moved) == 0:
		player.popup(tr("POPUP_STEADY_LOST"), Color(0.8, 0.8, 0.85))


## Attack range with [dice]: the character's plus their range modifier. Combined dice only keep the range they all
## share (the smallest), so a die without range removes it from the whole attack.
func attack_range(dice: Array[int]) -> int:
	var bonus := -1
	for i in dice:
		var face_range := results[i].face().count(Symbol.Type.RANGE)
		bonus = face_range if bonus == -1 else mini(bonus, face_range)
	return player.attack_range + maxi(bonus, 0)


## True if some of [dice] have more range than the combined attack keeps (see [method attack_range]).
func is_range_lost(dice: Array[int]) -> bool:
	return dice.any(func(i: int): return player.attack_range + results[i].face().count(Symbol.Type.RANGE) > attack_range(dice))


## The player's attack on [enemy] with [dice]: modifier symbols, then abilities ([used]: the actives spent on it;
## [first]: it's the turn's first attack; [from_tile]: where the player attacks from, default their tile; [boosts]: the
## turn's boosts so far). [enemy] may be null to preview an attack with no target yet (no defence).
func player_attack_context(enemy: Enemy, dice: Array[int], used: Array[Ability] = [], first: bool = false, from_tile: int = -1,
		boosts: Array[StringName] = [], moved: int = 0) -> AttackContext:
	var ctx := AttackContext.new(player, enemy, 0, 0)
	ctx.first_attack = first
	if enemy:
		ctx.distance = Hex.distance(Hex.coords(player.tile_id if from_tile == -1 else from_tile), Hex.coords(enemy.tile_id))
	var crits := 0
	for i in dice:
		var face := results[i].face()
		# Each die is its own part, so a crit (and Ambush) doubles just one of them: the highest
		var part := ctx.add_part(results[i].value())
		crits += face.count(Symbol.Type.CRIT)
		if face.has(Symbol.Type.INSTA_KILL):
			ctx.insta_kill = true
			ctx.insta_kill_parts.append(part)
		ctx.stun = ctx.stun or face.has(Symbol.Type.STUN)
		ctx.poison = ctx.poison or face.has(Symbol.Type.POISON)
		ctx.penetrate += face.count(Symbol.Type.PENETRATE)
		ctx.knockback = maxi(ctx.knockback, face.count(Symbol.Type.KNOCKBACK))
	if ctx.insta_kill and enemy and enemy.data.is_boss:
		crits += ctx.resist_insta_kill()
	# Each crit doubles the highest die at that point, so several crits stack
	for crit in crits:
		ctx.crit_part(ctx.highest_part())
	if boosts.has(&"crit") and not ctx.insta_kill and ctx.parts.size() > 0:
		ctx.crit_part(ctx.highest_part())
		ctx.notes.append(tr("NOTE_CRIT"))
	if boosts.has(&"pierce") and not ctx.ignore_defence:
		ctx.ignore_defence = true
		ctx.notes.append(tr("NOTE_PIERCE"))
	for ability in abilities():
		ability.modify_attack(ctx, used.has(ability))
	var momentum := momentum_bonus(moved)
	if momentum > 0 and not ctx.insta_kill and ctx.parts.size() > 0:
		ctx.bonus += momentum
		ctx.momentum = momentum
		ctx.notes.append(tr("NOTE_MOMENTUM") % momentum)
	# Knockback with nowhere to go pins the target instead (worked out from the board as it is now)
	if ctx.knockback > 0 and enemy and not ctx.insta_kill:
		ctx.knockback_offset = away_offset(Hex.coords(player.tile_id if from_tile == -1 else from_tile), Hex.coords(enemy.tile_id))
		if not can_push(enemy, ctx.knockback_offset):
			ctx.bonus += PIN_BONUS
			ctx.knockback = 0
			ctx.notes.append(tr("NOTE_PINNED"))
	return ctx


## Attack actives from [wanted] that [uses] can still pay for, spending them.
static func spend_uses(wanted: Array[Ability], uses: Dictionary) -> Array[Ability]:
	var spent: Array[Ability] = []
	for ability in wanted:
		if spend_use(ability, uses):
			spent.append(ability)
	return spent


## True if the player can't be given [status] (&"stun" or &"poison").
func player_prevents(status: StringName) -> bool:
	return abilities().any(func(a: Ability): return a.prevents_status(status))


## Runs an attack on the player through the abilities.
func apply_incoming(ctx: AttackContext) -> void:
	for ability in abilities():
		ability.modify_incoming_attack(ctx)


## Ability button for [ability] while planning: arms / disarms an attack active, or adds an action active to the plan.
func use_active(ability: Ability) -> void:
	if state != State.PLAN:
		return
	if ability.use == Ability.Use.ATTACK:
		if _armed.has(ability):
			_armed.erase(ability)
		elif _insert_state.uses.get(ability.id, 0) > 0:
			_armed.append(ability)
		_replan()
	elif ability.use == Ability.Use.MOVE:
		if _dashing == ability:
			_dashing = null
		elif _insert_state.uses.get(ability.id, 0) > 0:
			_dashing = ability as DashAbility
			selected.clear()
		_replan()
	elif ability.use == Ability.Use.ACTION and _insert_state.uses.get(ability.id, 0) > 0:
		_finish_edit()
		actions.append(AbilityAction.new(ability))
		_replan()


## Stunned at the start of a turn: offers an unused action active that removes stun, which saves the turn.
func _offer_stun_cure() -> void:
	_sync_uses()
	for ability in actives_of(Ability.Use.ACTION):
		if ability.cures_stun() and _uses.get(ability.id, 0) > 0:
			if await confirm_dialog.ask(tr("POPUP_STUNNED"), tr("DIALOG_STUNNED_MESSAGE") % ability.display_name):
				_spend(ability)
				player.popup(ability.display_name, Color(1.0, 0.85, 0.4))
				await ability.perform(self)
			return


## Removes poison and/or stun from the player.
func cure_player(poison: bool, stun: bool) -> void:
	var cured := false
	if poison and player.poisoned:
		player.poisoned = false
		cured = true
	if stun and player.stunned:
		player.stunned = false
		cured = true
	player.popup(tr("POPUP_CURED") if cured else tr("POPUP_NO_EFFECT"), Color(0.5, 1.0, 0.4))
	await get_tree().create_timer(Anim.t(0.4)).timeout


## True if teleport dice are combined with normal movement dice, losing the teleport (not when every move teleports).
func is_teleport_lost(dice: Array[int]) -> bool:
	if _moves_teleport():
		return false
	return dice.any(_has_teleport) and not dice.all(_has_teleport)


## True if an ability makes every move a teleport.
func _moves_teleport() -> bool:
	var probe := MoveContext.new(-1, 0, Callable())
	for ability in abilities():
		ability.modify_move(probe)
	return probe.teleport


func _has_teleport(index: int) -> bool:
	return results[index].face().has(Symbol.Type.TELEPORT)


## True if charge dice are combined with movement dice without charge (or the move teleports), losing the charge.
func is_charge_lost(dice: Array[int]) -> bool:
	if not dice.any(_has_charge):
		return false
	return not dice.all(_has_charge) or _moves_teleport() or dice.all(_has_teleport)


func _has_charge(index: int) -> bool:
	return results[index].face().has(Symbol.Type.CHARGE)


func is_die_available(index: int) -> bool:
	return not _end_state.used_dice.has(index) and not _auto_used.has(index) and not _spent.has(index)


# ===========================================================================================================================================
# Input
# ===========================================================================================================================================


func _process(_delta: float) -> void:
	if not board or not (state == State.PLAN or _blocking):
		return
	var mouse := board.get_viewport().get_mouse_position()
	var die := dice_tray.get_die_at(mouse)
	var tile := -1 if die != -1 or _blocking else board.tile_at_screen(dice_tray.camera, mouse)
	if die != hovered_die or tile != hovered_tile:
		hovered_die = die
		hovered_tile = tile
		_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if _blocking:
		if event.is_action_pressed("select") and hovered_die != -1:
			_click_block_die(hovered_die)
		return
	if state != State.PLAN:
		return
	if _rerolling:
		if event.is_action_pressed("select") and hovered_die != -1:
			_click_reroll_die(hovered_die)
		elif event.is_action_pressed("cancel") and _reroll_selected.size() > 0:
			get_viewport().set_input_as_handled()
			_clear_reroll_picks()
		return
	if event.is_action_pressed("select"):
		if hovered_die != -1:
			_click_die(hovered_die)
		elif hovered_tile != -1:
			_click_tile(hovered_tile)
	elif event.is_action_pressed("cancel") and (selected.size() > 0 or _editing or _armed.size() > 0 or _dashing):
		get_viewport().set_input_as_handled()
		_cancel()


func _click_die(index: int) -> void:
	var die := dice_tray.get_die(index)
	var result := results[index]
	if not is_die_available(index) or result.category() == DieFace.Category.DEFENCE or result.face().is_blank():
		die.shake(dice_tray.camera.global_basis.x * 0.1 * dice_tray._scale)
		if result.category() == DieFace.Category.DEFENCE:
			_hint_note = tr("HINT_DEFENCE_NOT_PLANNED")
			_refresh()
		elif result.face().is_blank():
			_hint_note = tr("HINT_BLANK_FACE")
			_refresh()
		return
	_dashing = null
	if selected.has(index):
		selected.erase(index)
	else:
		# Only dice of one kind combine into an action; picking another kind starts a new selection
		if selected.size() > 0 and results[selected[0]].category() != result.category():
			selected.clear()
		selected.append(index)
	_replan()


func _click_tile(tile_id: int) -> void:
	if _dashing:
		if _reachable.has(tile_id):
			var dash := DashAction.new(_dashing, tile_id)
			_dashing = null
			if _editing:
				_finish_edit()
			actions.append(dash)
			_replan()
		return
	if selected.is_empty():
		var piece := board.get_piece(tile_id)
		if piece is Enemy:
			enemy_inspected.emit(piece)
		return
	var action: PlannedAction
	match _selected_category():
		DieFace.Category.MOVE:
			if _reachable.has(tile_id):
				action = MoveAction.new(selected, tile_id)
		DieFace.Category.ATTACK:
			if _targets.has(tile_id):
				action = AttackAction.new(selected, board.get_piece(tile_id), _armed)
	if action == null:
		return
	var index := _edit_index if _editing else actions.size()
	if action is AttackAction:
		_armed.clear()
		attack_preview.fly_to(action_list, index)
	selected.clear()
	if _editing:
		actions.insert(_edit_index, action)
		_editing = null
	else:
		actions.append(action)
	_replan()


func _cancel() -> void:
	selected.clear()
	_armed.clear()
	_dashing = null
	if _editing:
		actions.insert(_edit_index, _editing)
		_editing = null
	_replan()


# ===========================================================================================================================================
# Action list
# ===========================================================================================================================================


## Keeps actions up to and including [index].
func rewind_to(index: int) -> void:
	if state != State.PLAN or _rerolling:
		return
	_finish_edit()
	actions.resize(index + 1)
	selected.clear()
	_replan()


## Takes the action out and re-selects its dice; picking a target puts it back in the same slot.
func edit(index: int) -> void:
	if state != State.PLAN or _rerolling:
		return
	_finish_edit()
	# Actions without dice (ability actions) have nothing to re-pick
	if actions[index].dice.is_empty():
		return
	_edit_index = index
	_editing = actions[index]
	actions.remove_at(index)
	selected = _editing.dice.duplicate()
	_replan()


func delete(index: int) -> void:
	if state != State.PLAN or _rerolling:
		return
	_finish_edit()
	actions.remove_at(index)
	selected.clear()
	_replan()


## Restores an edit in progress before another list operation.
func _finish_edit() -> void:
	if _editing:
		actions.insert(_edit_index, _editing)
		_editing = null


# ===========================================================================================================================================
# Commit & resolve
# ===========================================================================================================================================


func commit() -> void:
	if state != State.PLAN or _rerolling:
		return
	_finish_edit()
	selected.clear()
	_replan()
	if SaveManager.settings_data.confirm_unused_dice and _unused_non_defence() > 0:
		var count := _unused_non_defence()
		if not await confirm_dialog.ask(tr("DIALOG_UNUSED_DICE_TITLE"), tr("DIALOG_UNUSED_DICE_ONE") if count == 1 else tr("DIALOG_UNUSED_DICE_MANY") % count, &"confirm_unused_dice"):
			return
	await _resolve()


func _unused_non_defence() -> int:
	var count := 0
	for result in results:
		if is_die_available(result.index) and result.category() != DieFace.Category.DEFENCE and not result.face().is_blank():
			count += 1
	return count


func _resolve() -> void:
	_set_state(State.RESOLVE)
	_refresh()
	_retaliated.clear()
	_played = 0
	for action in actions:
		# Stunned during the plan (e.g. by a retaliation): the rest of it is lost
		if _stun_blocks(player):
			await get_tree().create_timer(Anim.t(0.4)).timeout
		else:
			await action.resolve(self)
			await _settle_ripostes()
			if _player_dead():
				await _game_over()
				return
		_played += 1
		_refresh_list()
	await _finish_turn()


## After the player's actions (or a stunned turn): level clear check, enemy turn, end-of-turn healing (only with an
## ability that heals rounds without damage), next turn.
func _finish_turn() -> void:
	# A stun lasts until the end of the stunned piece's own turn, a freeze until the end of the turn it slowed
	player.stunned = false
	player.frozen = false
	if board.get_enemies(true).is_empty():
		await _clear_level()
		return
	# Unused defence dice are held for the enemy turn; everything else is discarded (all of it if the enemies already
	# had their turn this round)
	var discarded: Array[int] = []
	for result in results:
		if _enemies_acted or not _held_dice().has(result.index):
			discarded.append(result.index)
	await dice_tray.discard(discarded)
	_set_state(State.ENEMY_TURN)
	_refresh()
	if _enemies_acted:
		await _end_round()
	else:
		await _enemy_turn()
	if _player_dead():
		await _game_over()
		return
	# The last enemies fell in their own turn (a riposte, poison, hazards)
	if board.get_enemies(true).is_empty():
		await _clear_level()
		return
	# Held defence dice are only counted now, once the enemies can no longer spend them
	_gain_charge()
	_refresh_controls()
	await dice_tray.clear()
	var heal := _round_heal()
	if heal > 0:
		await heal_player(heal)
	start_turn()


## The last enemy is gone: the player's frozen / burning state ends, poison is cured and health is fully restored.
func _clear_level() -> void:
	player.frozen_next = false
	player.burn = 0
	board.clear_warnings()
	await dice_tray.clear()
	await _restore_player()
	_set_state(State.LEVEL_CLEAR)
	_refresh()


## Restores [amount] HP (up to max). If poisoned, the heal cures the poison instead.
func heal_player(amount: int) -> void:
	var run := SaveManager.run_data
	if player.poisoned:
		# Curing poison takes the place of the heal
		player.poisoned = false
		player.popup(tr("POPUP_CURED"), Color(0.5, 1.0, 0.4))
	elif run.health < run.max_health:
		var healed := mini(amount, run.max_health - run.health)
		run.health += healed
		run.count(&"healed", healed)
		player.popup("+%d" % amount, Color(0.4, 1.0, 0.45))
	else:
		return
	await get_tree().create_timer(Anim.t(0.4)).timeout


## Full health and no poison (level clear). Counts as healing.
func _restore_player() -> void:
	var run := SaveManager.run_data
	var healed := run.max_health - run.health
	if not player.poisoned and healed <= 0:
		return
	if player.poisoned:
		player.poisoned = false
		player.popup(tr("POPUP_CURED"), Color(0.5, 1.0, 0.4))
	if healed > 0:
		run.health = run.max_health
		run.count(&"healed", healed)
		player.popup("+%d" % healed, Color(0.4, 1.0, 0.45))
	await get_tree().create_timer(Anim.t(0.4)).timeout


## Unblocked damage to the player, offering a last stand if it would kill them. Returns true if it landed. [from_boss]:
## the damage came from a boss (tracked for an unlock challenge).
func _hurt_player(damage: int, text: String, from_boss: bool = false) -> bool:
	_damage_taken += damage
	if damage >= SaveManager.run_data.health and await _last_stand():
		player.popup(tr("POPUP_SACRIFICED"), Color(1.0, 0.6, 0.3))
		return false
	if from_boss:
		SaveManager.run_data.count(&"boss_damage", damage)
	player.hurt()
	player.popup(text, Color(1, 0.3, 0.25))
	var run := SaveManager.run_data
	run.health = maxi(run.health - damage, 0)
	run.damage_received += damage
	return true


func _player_dead() -> bool:
	return SaveManager.run_data.health <= 0


func _game_over() -> void:
	await dice_tray.clear()
	_set_state(State.GAME_OVER)
	_refresh()


## True (with a popup) if [piece] is stunned and so can't act. A stun lasts until the end of the piece's own turn:
## an enemy stunned in the player's turn doesn't strike first, retaliate, move or attack until the next round; a
## player stunned mid-plan loses the rest of it, and one stunned in the enemy turn loses their next turn.
func _stun_blocks(piece: BoardPiece) -> bool:
	if not piece.stunned:
		return false
	piece.popup(tr("POPUP_STUNNED"), Color(1.0, 0.8, 0.3))
	return true


## Player attacks [enemy]; it strikes first if it always attacks first, otherwise retaliates straight after if it
## survives. Either way the player may block with held defence dice.
func resolve_attack(enemy: Enemy, dice: Array[int], wanted: Array[Ability]) -> void:
	if not is_instance_valid(enemy) or enemy.is_dead():
		return
	# The target can have gone out of reach since the plan was made (a boss teleporting away or diving)
	if enemy.submerged or not board.in_attack_range(player.tile_id, enemy.tile_id, attack_range(dice)):
		player.popup(tr("POPUP_OUT_OF_RANGE"), Color(0.8, 0.8, 0.85))
		await get_tree().create_timer(Anim.t(0.3)).timeout
		return
	var enemy_first := enemy.data.attacks_first and not player_strikes_first()
	if enemy_first and not _stun_blocks(enemy):
		if await _strike_back(enemy) and not enemy.data.free_retaliation:
			_retaliated.append(enemy)
		await _settle_ripostes()
		if _player_dead() or not is_instance_valid(enemy) or enemy.is_dead():
			return
	var arc := await board.show_attack_arc(player, enemy)
	await player.lunge(enemy.position)
	var ctx := player_attack_context(enemy, dice, _spend_all(wanted), _attacks_made == 0, -1, _boosts, _moved_since_attack)
	_attacks_made += 1
	_moved_since_attack = 0
	_boosts.erase(&"crit")
	if ctx.notes.size() > 0:
		player.popup(" + ".join(ctx.notes), Color(1.0, 0.85, 0.4))
	if ctx.crit:
		SaveManager.run_data.crits += 1
		SaveManager.run_data.progress_changed = true
	# Health and shield before the hit, for bosses that react to losing them
	var before: Dictionary[Enemy, Vector2i] = { enemy: Vector2i(enemy.hp, enemy.shield) }
	var dealt: Dictionary[Enemy, int] = { enemy: ctx.damage() }
	_damage_enemy(enemy, ctx.damage(), ctx.shield_multiplier())
	if arc:
		arc.fade_out()
	# Area hits; only the main target retaliates
	var hit: Array[Enemy] = [enemy]
	for tile_id in ctx.aoe_tiles:
		var other := board.get_piece(tile_id) as Enemy
		if other and not other.is_dead():
			before[other] = Vector2i(other.hp, other.shield)
			dealt[other] = ctx.split(other, 0).damage()
			_damage_enemy(other, dealt[other], ctx.shield_multiplier())
			hit.append(other)
	for target in hit:
		if not target.is_dead():
			if ctx.stun and target.data.stun_immune:
				target.popup(tr("POPUP_IMMUNE"), Color(0.8, 0.8, 0.85))
			elif ctx.stun and not target.stunned:
				target.stunned = true
				target.popup(tr("POPUP_STUNNED"), Color(1.0, 0.8, 0.3))
				SaveManager.run_data.count(&"stun")
			if ctx.poison and not target.poisoned:
				target.poisoned = true
				target.popup(tr("POPUP_POISONED"), Color(0.5, 1.0, 0.4))
				SaveManager.run_data.count(&"poison")
			# Fire: half the damage dealt again at the start of the next round
			if ctx.fire and dealt[target] / 2 > 0:
				target.burn += dealt[target] / 2
				target.popup(tr("POPUP_ON_FIRE"), Color(1.0, 0.55, 0.2))
				SaveManager.run_data.count(&"burn")
	# Knockback: the main target is pushed straight away from the player
	if ctx.knockback > 0 and not enemy.is_dead() and not enemy.submerged:
		await push(enemy, ctx.knockback_offset, ctx.knockback)
	var deaths: Array[Enemy] = []
	deaths.assign(hit.filter(func(e: Enemy): return e.is_dead()))
	await _kill(deaths)
	await _react_to_damage(before)
	# Freed already if it died and its minions' deaths were awaited
	if is_instance_valid(enemy) and not enemy.is_dead() and not enemy_first and not _stun_blocks(enemy):
		if await _strike_back(enemy) and not enemy.data.free_retaliation:
			_retaliated.append(enemy)
	await get_tree().create_timer(Anim.t(0.25)).timeout


## False if [enemy] has no attack at all, or already attacked this round in a turn taken before the player's, so it has
## nothing left to strike back with, or it's under water, or it needs an attack to strike back and has none left
## ([member EnemyData.retaliation_needs_attack]). (Stun is checked separately.)
func can_retaliate(enemy: Enemy) -> bool:
	return enemy.data.has_attack() and not _attacked_first.has(enemy) and not enemy.submerged and has_attack_to_strike_back(enemy, _retaliated)


## False if [enemy] spends an attack to strike back ([member EnemyData.retaliation_needs_attack]) and [retaliated]
## (one entry per strike back so far this round) has used up all of them.
static func has_attack_to_strike_back(enemy: Enemy, retaliated: Array[Enemy]) -> bool:
	return not enemy.data.retaliation_needs_attack or retaliated.count(enemy) < enemy.data.attacks_per_turn


## [enemy] strikes back at the player's attack (retaliation or first strike) - the hits a redirect can be used on.
func _strike_back(enemy: Enemy) -> bool:
	if not can_retaliate(enemy):
		return false
	_striking_back = true
	var attacked := await enemy_attack(enemy)
	_striking_back = false
	return attacked


## [enemy] attacks the player if it can hit them. The roll is shown in the turn plan and the player may block
## with held defence dice. Returns true if it attacked.
func enemy_attack(enemy: Enemy) -> bool:
	if enemy.is_dead() or not enemy.data.has_attack() or not enemy.can_hit(player.tile_id):
		return false
	var ctx := AttackContext.roll_enemy(enemy, player, 0, _miss_scale())
	await hit_player(enemy, ctx)
	if enemy.data.pull > 0 and landed(ctx) and not enemy.is_dead():
		await push(player, away_offset(Hex.coords(player.tile_id), Hex.coords(enemy.tile_id)), enemy.data.pull)
	return true


## True if [ctx], just resolved by [method hit_player], reached the player: not a miss, dodged or negated, and they're
## still standing. Blocked hits count (for knockbacks and pulls).
func landed(ctx: AttackContext) -> bool:
	return not ctx.miss and not ctx.negated and not _dodged and not _player_dead()


## How much likelier enemy attacks are to miss, from the player's abilities.
func _miss_scale() -> float:
	var scale := 1.0
	for ability in abilities():
		scale *= ability.miss_chance_multiplier()
	return scale


## [enemy]'s [ctx] lands on the player: through their abilities, then the block decision with held defence dice, then
## the damage and any status the hit gives, and a riposte if a riposte die blocked it. [swing]: draws a ranged arc and
## lunges - off for charges, flames and avalanches, which aren't a swing at the player (and can't be riposted).
func hit_player(enemy: Enemy, ctx: AttackContext, swing: bool = true) -> void:
	# Killed by a riposte earlier in its own turn: the rest of its attacks are lost (and don't land, see [method landed])
	if _riposted.has(enemy) and enemy.is_dead():
		ctx.negated = true
		return
	if _enemies_acted and state == State.ENEMY_TURN and not _striking_back and not _attacked_first.has(enemy):
		_attacked_first.append(enemy)
	apply_incoming(ctx)
	# A ranged attack draws its arc first and keeps it up through the block decision
	var arc: AttackArc = null
	if swing:
		arc = await board.show_attack_arc(enemy, player)
	var log_index := _enemy_log.size()
	_enemy_log.append(["", ""])
	_dodged = false
	_riposte = false
	_redirect_to.clear()
	# Standing firm: barely moved this turn, so every hit is blocked a little more before the dice are chosen
	var steady := steady_bonus(_moved)
	if steady > 0 and not ctx.miss and not ctx.negated and ctx.damage() > 0:
		ctx.defence += steady
		ctx.steady = steady
		player.popup(tr("POPUP_STEADY") % steady, MOVEMENT_BONUS_COLOR)
	if not ctx.miss and ctx.damage() > 0:
		var rolled := ctx.damage()
		ctx.defence += await _choose_block(enemy, rolled, log_index, ctx.penetrate)
		if not _redirect_to.is_empty():
			ctx.defence -= AttackContext.BLOCK_ALL
			ctx.negated = true
			ctx.notes.append(tr("NOTE_REDIRECTED"))
	if _dodged and enemy.data.is_boss:
		SaveManager.run_data.count(StringName("dodged_boss:%s" % enemy.base.id))
	var damage := ctx.damage()
	# Riposte: half the damage the block stopped goes back to the attacker
	var riposte := 0
	if _riposte and swing and not ctx.miss and not ctx.negated:
		riposte = ceili((ctx.raw() - damage) / 2.0)
	_enemy_log[log_index] = _attack_log(enemy, ctx)
	if riposte > 0:
		_enemy_log[log_index][1] += " · " + tr("NOTE_RIPOSTE") % riposte
	_refresh()
	if swing:
		await enemy.lunge(player.position)
	if ctx.miss:
		SaveManager.run_data.misses += 1
		player.popup(tr("POPUP_MISS"), Color(0.8, 0.8, 0.8))
	elif ctx.negated:
		player.popup(" + ".join(ctx.notes).to_upper(), Color(0.45, 0.7, 1.0))
	elif damage == 0:
		player.popup(tr("POPUP_DODGED") if _dodged else tr("POPUP_BLOCKED"), Color(0.45, 0.7, 1.0))
	elif await _hurt_player(damage, (tr("POPUP_CRIT_DAMAGE") if ctx.crit else "-%d") % damage, enemy.data.is_boss) and not _player_dead():
		# A sacrificed hit still counts as damage taken (no heal) but doesn't pass on status effects
		_apply_hit_effects(enemy, damage)
	if arc:
		arc.fade_out()
	if riposte > 0 and not _player_dead():
		await _riposte_hit(enemy, riposte)
	if not _redirect_to.is_empty():
		var targets := _redirect_to.duplicate()
		_redirect_to.clear()
		for target in targets:
			await _redirect_hit(target, ctx.raw() * _redirect_multiplier)
	await get_tree().create_timer(Anim.t(0.35)).timeout


## A redirected hit of [damage] lands on [target] (its defence soaks it), as the player's attack: kills give gold.
func _redirect_hit(target: Enemy, damage: int) -> void:
	if not is_instance_valid(target) or target.is_dead():
		return
	var arc := await board.show_attack_arc(player, target)
	await player.lunge(target.position)
	var before: Dictionary[Enemy, Vector2i] = { target: Vector2i(target.hp, target.shield) }
	_damage_enemy(target, damage)
	SaveManager.run_data.count(&"redirect")
	if arc:
		arc.fade_out()
	if target.is_dead():
		await _kill([target])
	await _react_to_damage(before)


## A riposte returns [damage] to [attacker] as the player's hit (its defence soaks it). How it reacts, and its death,
## wait for [method _settle_ripostes], as it may be in the middle of its turn.
func _riposte_hit(attacker: Enemy, damage: int) -> void:
	if not is_instance_valid(attacker) or attacker.is_dead():
		return
	if not _riposted.has(attacker):
		_riposted[attacker] = Vector2i(attacker.hp, attacker.shield)
	player.popup(tr("POPUP_RIPOSTE"), RIPOSTE_COLOR)
	await player.lunge(attacker.position)
	_damage_enemy(attacker, damage)
	await get_tree().create_timer(Anim.t(0.2)).timeout


## Enemies hurt by ripostes since the last call die (gold as the player's kills) or react to the damage. Called once
## the attacker has finished acting. Awaitable.
func _settle_ripostes() -> void:
	# A boss reacting can attack again, and be riposted again
	while not _riposted.is_empty():
		var before: Dictionary[Enemy, Vector2i] = {}
		before.assign(_riposted)
		_riposted.clear()
		var deaths: Array[Enemy] = []
		for enemy in before:
			if is_instance_valid(enemy) and enemy.is_dead() and not enemy.dying:
				deaths.append(enemy)
		await _kill(deaths)
		await _react_to_damage(before)


## The statuses [enemy]'s hit gives the player, for [damage] that got through.
func _apply_hit_effects(enemy: Enemy, damage: int) -> void:
	if enemy.data.applies_stun and not player.stunned:
		if player_prevents(&"stun"):
			player.popup(tr("POPUP_STUN_RESISTED"), Color(0.8, 0.8, 0.85))
		else:
			player.stunned = true
			player.popup(tr("POPUP_STUNNED"), Color(1.0, 0.8, 0.3))
	if enemy.data.applies_poison and not player.poisoned:
		if player_prevents(&"poison"):
			player.popup(tr("POPUP_POISON_RESISTED"), Color(0.8, 0.8, 0.85))
		else:
			player.poisoned = true
			player.popup(tr("POPUP_POISONED"), Color(0.5, 1.0, 0.4))
	if enemy.data.applies_freeze and not player.frozen_next:
		if player_prevents(&"freeze"):
			player.popup(tr("POPUP_FREEZE_RESISTED"), Color(0.8, 0.8, 0.85))
		else:
			player.frozen_next = true
			player.popup(tr("POPUP_FROZEN"), Color(0.6, 0.85, 1.0))
	# Fire adds half of each damaging hit again at the start of the next turn
	if enemy.data.applies_fire and damage / 2 > 0:
		if player_prevents(&"fire"):
			player.popup(tr("POPUP_FIRE_RESISTED"), Color(0.8, 0.8, 0.85))
		else:
			player.burn += damage / 2
			_burn_from_boss = _burn_from_boss or enemy.data.is_boss
			player.popup(tr("POPUP_ON_FIRE"), Color(1.0, 0.55, 0.2))


## Turn plan entry for a resolved enemy attack.
func _attack_log(enemy: Enemy, ctx: AttackContext) -> Array:
	var name := enemy.data.display_name + (" (%s)" % ctx.source_note if ctx.source_note != "" else "")
	if ctx.miss:
		return [tr("LOG_MISSED_YOU") % name, ""]
	var rolled := ctx.raw()
	var line := (tr("LOG_CRIT_HIT_YOU") if ctx.crit else tr("LOG_HIT_YOU")) % [name, rolled]
	if ctx.negated and not _redirect_to.is_empty():
		var names: PackedStringArray = []
		for target in _redirect_to:
			names.append(target.data.display_name)
		return [line, tr("LOG_REDIRECTED_TO") % ", ".join(names)]
	if ctx.negated:
		return [line, tr("LOG_BLOCKED_BY") % " + ".join(ctx.notes)]
	if _dodged:
		return [line, tr("LOG_DODGED")]
	if ctx.defence <= 0:
		return [line, ""]
	var blocked := tr("LOG_BLOCKED_DAMAGE_TAKEN") % [AttackContext.value_text(mini(ctx.defence, rolled)), ctx.damage()]
	if ctx.steady > 0:
		blocked += " · " + tr("NOTE_STEADY") % ctx.steady
	return [line, blocked]


## Plays out a planned action active; boosts it grants last the rest of the turn.
func resolve_ability(ability: Ability) -> void:
	if not _spend(ability):
		return
	player.popup(ability.display_name, Color(1.0, 0.85, 0.4))
	_boosts.append_array(ability.grants_boosts())
	await ability.perform(self)


## Movement search for a move active from the simulated [sim] state: a teleport up to its reach.
func dash_context(sim: TurnState, ability: DashAbility) -> MoveContext:
	var ctx := MoveContext.new(sim.player_tile, ability.reach, board.move_cost, player)
	ctx.teleport = true
	ctx.ignored = sim.dead_enemies()
	return ctx


## Enemies on the straight line between [from] and [to] (both excluded), in order from [from].
func dash_victims(from: int, to: int) -> Array[Enemy]:
	var victims: Array[Enemy] = []
	for tile_id in dash_line(from, to).slice(1, -1):
		var enemy := board.get_piece(tile_id) as Enemy
		if enemy and not enemy.is_dead():
			victims.append(enemy)
	return victims


## Tile ids on the straight line from [from] to [to], inclusive.
func dash_line(from: int, to: int) -> Array[int]:
	var tiles: Array[int] = []
	for cell in Hex.line(Hex.coords(from), Hex.coords(to)):
		tiles.append(Hex.id(cell))
	return tiles


## Damage [ability] deals to [enemy] it passes.
func dash_damage(ability: DashAbility, _enemy: Enemy) -> int:
	return ability.damage


## Plays out a planned move active: hits (and maybe knocks aside) every enemy on the line, then blinks to [target]
## (or the nearest free tile, if something has landed on it since). Boosts it grants last the rest of the turn.
func resolve_dash(ability: DashAbility, target: int) -> void:
	if not _spend(ability):
		return
	player.popup(ability.display_name, Color(1.0, 0.85, 0.4))
	var line := dash_line(player.tile_id, target)
	if ability.damage > 0:
		var before: Dictionary[Enemy, Vector2i] = {}
		var deaths: Array[Enemy] = []
		for enemy in dash_victims(player.tile_id, target):
			before[enemy] = Vector2i(enemy.hp, enemy.shield)
			var pinned := ability.knockback and knock_aside_tile(enemy, line, [target]) == -1
			if pinned:
				enemy.popup(tr("POPUP_PINNED"), PIN_COLOR)
			_damage_enemy(enemy, dash_damage(ability, enemy) + (PIN_BONUS if pinned else 0), 2 if ability.ignore_defence else 1)
			if enemy.is_dead():
				deaths.append(enemy)
			elif ability.knockback and not pinned:
				await knock_aside(enemy, line, [target])
		await _kill(deaths)
		await _react_to_damage(before)
	if board.get_piece(target) != null:
		target = board.nearest_free(target)
	if target != -1 and target != player.tile_id:
		var from := player.tile_id
		await player.teleport_to(target)
		note_moved(Hex.distance(Hex.coords(from), Hex.coords(target)))
	SaveManager.run_data.count(&"teleport")
	_boosts.append_array(ability.grants_boosts())
	await get_tree().create_timer(Anim.t(0.2)).timeout


## Enemies a charge along [path] (tiles from the player's, excluded) passes, in order.
func charge_victims(path: Array[int]) -> Array[Enemy]:
	var victims: Array[Enemy] = []
	for tile_id in path:
		var enemy := board.get_piece(tile_id) as Enemy
		if enemy and not enemy.is_dead():
			victims.append(enemy)
	return victims


## Plays out a planned charge move, like the Overseer's ([method charge]): the player rushes along [path] (a straight
## line), hitting every enemy passed for [constant CHARGE_DAMAGE], knocking it aside and dragging it along up to [constant CHARGE_DRAG]
## tiles; a pinned enemy takes +[constant PIN_BONUS]. Chests on the way are taken. Lands on the last free tile. Awaitable.
func resolve_charge(path: Array[int]) -> void:
	if path.is_empty():
		return
	player.popup(tr("POPUP_CHARGE"), Color(1.0, 0.6, 0.25))
	var start := player.tile_id
	var line: Array[int] = [start]
	line.append_array(path)
	var forward := Hex.coords(path[0]) - Hex.coords(start)
	var before: Dictionary[Enemy, Vector2i] = {}
	var deaths: Array[Enemy] = []
	# Enemies still being swept along beside the path: [enemy, tiles of drag left]
	var dragging: Array[Array] = []
	await player.charge_along(path, func(tile_id: int):
		for entry in dragging.duplicate():
			# Untyped: the enemy may have been freed since
			var swept = entry[0]
			if is_instance_valid(swept) and not swept.is_dead():
				await push(swept, forward, 1)
			entry[1] -= 1
			if entry[1] <= 0:
				dragging.erase(entry)
		var enemy := board.get_piece(tile_id) as Enemy
		if enemy == null:
			player.moved.emit(start, tile_id)
			return
		if enemy.is_dead():
			return
		if not before.has(enemy):
			before[enemy] = Vector2i(enemy.hp, enemy.shield)
		var pinned := knock_aside_tile(enemy, line) == -1
		if pinned:
			enemy.popup(tr("POPUP_PINNED"), PIN_COLOR)
		_damage_enemy(enemy, CHARGE_DAMAGE + (PIN_BONUS if pinned else 0))
		if enemy.is_dead():
			deaths.append(enemy)
			return
		if pinned:
			return
		var steps := clampi(path.size() - 1 - path.find(tile_id), 1, CHARGE_DRAG)
		if await knock_aside(enemy, line) and steps > 1:
			dragging.append([enemy, steps - 1]))
	await _kill(deaths)
	await _react_to_damage(before)


## Where [piece] (on [line]) would be knocked aside to: a free tile beside the line - ahead and to the side first -
## avoiding [keep_clear]. -1 if there's no room (it's pinned) or it isn't on the line.
func knock_aside_tile(piece: BoardPiece, line: Array[int], keep_clear: Array[int] = []) -> int:
	var forward := Hex.NEIGHBOUR_OFFSETS.find(_line_direction(piece.tile_id, line))
	if forward < 0:
		return -1
	var cell := Hex.coords(piece.tile_id)
	for side in [1, 5, 2, 4]:
		var tile_id := Hex.id(cell + Hex.NEIGHBOUR_OFFSETS[(forward + side) % 6])
		if board.is_walkable(tile_id) and board.get_piece(tile_id) == null and not line.has(tile_id) and not keep_clear.has(tile_id):
			return tile_id
	return -1


## Shoves [piece] (on [line]) onto the tile [method knock_aside_tile] picks; stays put if there's no room. Returns true
## if it went ahead and to the side (so it can be dragged on along the line). Awaitable.
func knock_aside(piece: BoardPiece, line: Array[int], keep_clear: Array[int] = []) -> bool:
	var tile_id := knock_aside_tile(piece, line, keep_clear)
	if tile_id == -1:
		return false
	var next_cell := Hex.coords(piece.tile_id) + _line_direction(piece.tile_id, line)
	piece.popup(tr("POPUP_KNOCKED_ASIDE"), Color(0.85, 0.85, 0.9))
	await piece.shove_to(tile_id)
	return Hex.distance(Hex.coords(tile_id), next_cell) == 1


## The hex offset [line] runs in at [tile_id] (one of its tiles), or Vector2i.ZERO if it isn't on it.
func _line_direction(tile_id: int, line: Array[int]) -> Vector2i:
	var at := line.find(tile_id)
	if at < 0 or line.size() < 2:
		return Vector2i.ZERO
	var cell := Hex.coords(tile_id)
	return (Hex.coords(line[at + 1]) - cell) if at + 1 < line.size() else (cell - Hex.coords(line[at - 1]))


## Lethal hit: offer to sacrifice a die from the pool instead, once per level. Returns true if one was sacrificed. A die
## sacrificed from this turn's roll also leaves the row.
func _last_stand() -> bool:
	var run := SaveManager.run_data
	# The pool can't be emptied
	if _sacrificed or run.dice.size() <= 1:
		return false
	var index := await sacrifice_dialog.ask(run.pool_types())
	if index < 0:
		return false
	_sacrificed = true
	run.remove_die(index)
	if debug_pool.is_empty() and dice_tray.get_die(index):
		_spent.append(index)
		await dice_tray.discard([index])
	return true


# ===========================================================================================================================================
# Enemy turn
# ===========================================================================================================================================


## The enemies' turn at the end of the round: [method _enemy_phase], then [method _end_round].
func _enemy_turn() -> void:
	await _enemy_phase()
	if _player_dead():
		return
	await _end_round()


## The "enemies go first" button was pressed: only possible while nothing is planned.
func _enemies_first_pressed() -> void:
	if state != State.PLAN or _rerolling or not actions.is_empty() or _editing or _enemies_acted:
		return
	selected.clear()
	_armed.clear()
	_dashing = null
	if await _enemies_go_first():
		_set_state(State.PLAN)
		_replan()


## Shows the round controls beside the dice row while a level is being fought: the character's abilities on the left
## (passives first), "enemies go first" on the right, and the equipped items in a column on the side away from the turn
## plan (kept up once the level is cleared too). They stay up all round and are greyed out while they can't be used.
func _refresh_controls() -> void:
	if _ability_bar == null:
		return
	if state == State.IDLE or state == State.GAME_OVER or not is_instance_valid(player):
		_order_prompt.hide_button()
		_ability_bar.hide_bar()
		_equipment_bar.hide_bar()
		return
	_equipment_bar.set_items(_equipment_entries())
	_equipment_bar.show_bar()
	if state == State.LEVEL_CLEAR:
		_order_prompt.hide_button()
		_ability_bar.hide_bar()
		return
	_order_prompt.show_button(state == State.PLAN and _end_state != null and not _rerolling and actions.is_empty() and not _editing \
			and not _enemies_acted)
	var entries: Array[Dictionary] = []
	if player.character:
		for ability in player.character.abilities:
			if not ability.active:
				entries.append(_passive_entry(ability))
		for ability in player.character.abilities:
			if ability.active:
				entries.append(_ability_entry(ability))
	_ability_bar.set_abilities(entries)
	_ability_bar.show_bar()


## [EquipmentBar] entries, one per equipped item: its active's entry (if it has one) in the item's name, icon and
## rarity colour, else a passive entry.
func _equipment_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for item in SaveManager.run_data.equipped():
		var active: Ability = null
		for ability in item.abilities:
			if ability.active:
				active = ability
				break
		var entry: Dictionary
		if active:
			entry = _ability_entry(active)
			entry.title = tr("TIP_ABILITY_TITLE") % [item.display_name, active_status(active)]
			var rows: Array[Dictionary] = item.info_rows()
			rows.append(InfoPanel.row(item.get_icon(), CircleButton.HIGHLIGHT, tr(USE_HINTS[active.use])))
			entry.rows = rows
		else:
			entry = {
				"ability": null,
				"title": tr("TIP_ABILITY_TITLE") % [item.display_name, item.kind()],
				"rows": item.info_rows(),
				"enabled": true,
				"passive": true,
			}
		entry.icon = item.get_icon()
		entry.icon_color = Rarity.COLORS[item.rarity]
		entries.append(entry)
	return entries


## [AbilityBar] entry for a passive: always on, so never greyed out and never pressed.
func _passive_entry(ability: Ability) -> Dictionary:
	var rows: Array[Dictionary] = [InfoPanel.row(ability.get_icon(), Color.WHITE, ability.description)]
	return {
		"ability": ability,
		"title": tr("TIP_ABILITY_TITLE") % [ability.display_name, tr("HUD_ABILITY_PASSIVE")],
		"rows": rows,
		"enabled": true,
		"passive": true,
	}


## [AbilityBar] / [EquipmentBar] entry for an active: block actives can be used while the block prompt offers them, the
## rest while planning. Its recharge ring shows the uses left of the level's total, or for a charge active its charge
## (as [method charge_preview]), with the charge still needed on the badge.
func _ability_entry(ability: Ability) -> Dictionary:
	var left: int = uses_preview().get(ability.id, 0)
	var armed := _armed.has(ability) or _dashing == ability
	var offered := _blocking != null and _block_offer.has(ability)
	var enabled := offered if ability.use == Ability.Use.BLOCK else state == State.PLAN and not _rerolling and (left > 0 or armed)
	# Uses left for items, charge still needed for a charge active that isn't ready
	var badge := ""
	var progress := 1.0
	if ability.charge_cost <= 0:
		badge = str(left)
		var total: int = new_uses().get(ability.id, 0)
		progress = float(left) / total if total > 0 else 0.0
	elif left <= 0:
		var points := charge_preview(ability)
		progress = float(points) / ability.charge_cost
		if points < ability.charge_cost:
			badge = str(ability.charge_cost - points)
	var rows: Array[Dictionary] = [InfoPanel.row(ability.get_icon(), Color.WHITE, ability.description)]
	rows.append(InfoPanel.row(ability.get_icon(), CircleButton.HIGHLIGHT, tr(USE_HINTS[ability.use])))
	if ability.charge_cost > 0:
		rows.append(InfoPanel.row(ability.get_icon(), CircleButton.TIMER_COLOR, tr("TIP_ABILITY_CHARGE") % ability.charge_cost))
	return {
		"ability": ability,
		"title": tr("TIP_ABILITY_TITLE") % [ability.display_name, active_status(ability)],
		"rows": rows,
		"badge": badge,
		"enabled": enabled,
		"highlighted": armed or offered,
		"pulse": offered,
		"progress": progress,
	}


## An ability button was pressed: a block active answers the hit being blocked, the others are armed or planned.
func _ability_pressed(ability: Ability) -> void:
	if ability.use == Ability.Use.BLOCK:
		if _blocking and _block_offer.has(ability):
			_block_selected.clear()
			_block_with = ability
			_block_confirmed.emit()
	elif state == State.PLAN and not _rerolling:
		use_active(ability)


## The player let the enemies go first: they take their turn now, with the dice just rolled held to block. Those that
## attack can't retaliate this round, and there is no enemy turn after the player's. Returns false if the round ended
## here (the player died or lost the turn to a stun, or the level cleared).
func _enemies_go_first() -> bool:
	_enemies_acted = true
	_enemy_log.clear()
	_set_state(State.ENEMY_TURN)
	_refresh()
	await _enemy_phase()
	if _player_dead():
		await _game_over()
		return false
	if board.get_enemies(true).is_empty():
		await _clear_level()
		return false
	_enemy_log.clear()
	# Stunned by the enemies' blows: the turn is lost before it starts
	if player.stunned:
		await _offer_stun_cure()
	if _stun_blocks(player):
		await get_tree().create_timer(Anim.t(0.5)).timeout
		await _finish_turn()
		return false
	return true


## Poison bites, then each living enemy, nearest first: move (Gloomhaven rules), then attack unless it struck back this
## turn - or whatever its boss behaviour does instead. Stunned enemies lose their turn, and their stuns end with it.
func _enemy_phase() -> void:
	await _poison_tick()
	if _player_dead():
		return
	for enemy in _enemy_order():
		if not is_instance_valid(enemy) or enemy.is_dead():
			continue
		if await _hazard_tick(enemy):
			continue
		if _stun_blocks(enemy):
			enemy.stunned = false
			await get_tree().create_timer(Anim.t(0.3)).timeout
			continue
		if enemy.resting:
			continue
		if enemy.data.behaviour:
			await enemy.data.behaviour.take_turn(self, enemy)
		else:
			await standard_enemy_turn(enemy)
		await _settle_ripostes()
		if _player_dead():
			return
		await get_tree().create_timer(Anim.t(0.15)).timeout


## Every enemy gets a defence segment back; bosses get their end-of-round rules (an ice shield recovering, say), and
## terrain changed for a while counts down.
func _end_round() -> void:
	for enemy in board.get_enemies():
		enemy.recover_defence()
		if enemy.data.behaviour:
			await enemy.data.behaviour.end_of_round(self, enemy)
		enemy.damaged_this_round = false
	for enemy in board.get_enemies(true):
		enemy.resting = false
	await board.tick_terrain()


## The usual enemy turn: move into position (Gloomhaven rules), then attack.
func standard_enemy_turn(enemy: Enemy) -> void:
	var path := EnemyAI.find_path(enemy, board, player.tile_id)
	if path.size() > 0:
		await enemy.move_along(path)
	await enemy_strikes(enemy)


## The enemy's attacks for its turn ([member EnemyData.attacks_per_turn], each blocked separately) if the player is in
## reach - see [method strikes_left].
func enemy_strikes(enemy: Enemy) -> void:
	for i in strikes_left(enemy):
		if _player_dead() or enemy.is_dead() or enemy.submerged or not enemy.can_hit(player.tile_id):
			return
		await enemy_attack(enemy)


## Attacks [enemy] has left for its own turn: each strike it made back this round used up one (unless it strikes back
## for free, [member EnemyData.free_retaliation]).
func strikes_left(enemy: Enemy) -> int:
	return strikes_after(enemy, _retaliated)


## Attacks [enemy] has for its own turn once [retaliated] (one entry per strike back this round) is counted.
func strikes_after(enemy: Enemy, retaliated: Array[Enemy]) -> int:
	if enemy.data.free_retaliation:
		return enemy.data.attacks_per_turn
	return maxi(enemy.data.attacks_per_turn - retaliated.count(enemy), 0)


## [enemy] makes up to [strikes] attacks, each knocking the player [knockback] tiles directly away unless it misses or
## is dodged / negated (a blocked hit still knocks them back). A player with no room behind them is pinned and takes
## [constant PIN_BONUS] more. Knocked out of reach, the enemy follows along the tiles the player was pushed off while
## [move_left] covers their cost. Returns how many attacks it made.
func enemy_knockback_strikes(enemy: Enemy, strikes: int, knockback: int, move_left: int) -> int:
	var made := 0
	var trail: Array[int] = []
	for i in strikes:
		while not _player_dead() and not enemy.can_hit(player.tile_id) and trail.size() > 0:
			var next: int = trail.pop_front()
			if board.get_piece(next) != null or board.move_cost(next) > move_left:
				trail.clear()
				break
			move_left -= board.move_cost(next)
			var step: Array[int] = [next]
			await enemy.move_along(step)
		if _player_dead() or enemy.is_dead() or not enemy.can_hit(player.tile_id):
			break
		var away := away_offset(Hex.coords(enemy.tile_id), Hex.coords(player.tile_id))
		var ctx := AttackContext.roll_enemy(enemy, player, 0, _miss_scale())
		var pinned := not can_push(player, away)
		if pinned:
			pin(ctx)
		await hit_player(enemy, ctx)
		made += 1
		trail.clear()
		if landed(ctx) and not pinned:
			trail = await push(player, away, knockback)
	return made


## [enemy] throws one attack at the player from up to [reach] tiles (line of sight needed, less any range the player's
## abilities take off), for a melee enemy that couldn't get to them. Returns true if it threw.
func enemy_throw(enemy: Enemy, reach: int) -> bool:
	if _player_dead() or not board.in_attack_range(enemy.tile_id, player.tile_id, maxi(reach - enemy.range_reduction, 1)):
		return false
	enemy.popup(tr("POPUP_THROW"), Color(1.0, 0.6, 0.25))
	var ctx := AttackContext.roll_enemy(enemy, player, 0, _miss_scale())
	ctx.source_note = tr("NOTE_THROW")
	await hit_player(enemy, ctx)
	return true


## A follow-up blow of [damage] from [enemy] (rolled like any attack, blockable) if the player stands next to it.
func enemy_follow_up(enemy: Enemy, damage: int) -> void:
	if _player_dead() or enemy.is_dead() or Hex.distance(Hex.coords(enemy.tile_id), Hex.coords(player.tile_id)) != 1:
		return
	var ctx := AttackContext.roll_enemy(enemy, player, 0, _miss_scale(), damage)
	ctx.source_note = tr("NOTE_FOLLOW_UP")
	await hit_player(enemy, ctx)


## Marks [ctx] as a pinned hit: its knockback has nowhere to go, so it deals [constant PIN_BONUS] more.
func pin(ctx: AttackContext) -> void:
	ctx.bonus += PIN_BONUS
	ctx.source_note = tr("NOTE_PINNED")
	ctx.target.popup(tr("POPUP_PINNED"), PIN_COLOR)


## The hex direction pointing from [from_cell] most nearly towards [to_cell].
func away_offset(from_cell: Vector2i, to_cell: Vector2i) -> Vector2i:
	var wanted := board.cell_to_local(to_cell) - board.cell_to_local(from_cell)
	var best := Hex.NEIGHBOUR_OFFSETS[0]
	var best_dot := -INF
	for offset in Hex.NEIGHBOUR_OFFSETS:
		var step := board.cell_to_local(from_cell + offset) - board.cell_to_local(from_cell)
		var dot := step.x * wanted.x + step.z * wanted.z
		if dot > best_dot:
			best_dot = dot
			best = offset
	return best


## True if [piece] can be shoved at least one tile along [offset] (walkable floor with nothing on it).
func can_push(piece: BoardPiece, offset: Vector2i) -> bool:
	var next := Hex.id(Hex.coords(piece.tile_id) + offset)
	return board.is_walkable(next) and board.get_piece(next) == null


## Shoves [piece] up to [tiles] tiles along [offset], one tile at a time, stopping before a wall, a gap or any other
## piece (no room: it stays put). Returns the tiles it was pushed off, in order. Awaitable.
func push(piece: BoardPiece, offset: Vector2i, tiles: int) -> Array[int]:
	var left: Array[int] = []
	for i in tiles:
		if not can_push(piece, offset):
			break
		left.append(piece.tile_id)
		await piece.shove_to(Hex.id(Hex.coords(piece.tile_id) + offset))
	return left


## Poisoned enemies take 1 damage each.
func _poison_tick() -> void:
	var deaths: Array[Enemy] = []
	var before: Dictionary[Enemy, Vector2i] = {}
	for enemy in board.get_enemies():
		if enemy.poisoned:
			before[enemy] = Vector2i(enemy.hp, enemy.shield)
			_damage_enemy(enemy, 1)
			if enemy.is_dead():
				deaths.append(enemy)
	await _kill(deaths)
	await _react_to_damage(before)


## Enemies on fire take what's left of the burn at the start of the round, then it goes out.
func _burn_tick() -> void:
	var deaths: Array[Enemy] = []
	var before: Dictionary[Enemy, Vector2i] = {}
	for enemy in board.get_enemies():
		if enemy.burn > 0:
			before[enemy] = Vector2i(enemy.hp, enemy.shield)
			enemy.popup(tr("POPUP_BURNING"), Color(1.0, 0.55, 0.2))
			_damage_enemy(enemy, enemy.burn)
			enemy.burn = 0
			if enemy.is_dead():
				deaths.append(enemy)
	await _kill(deaths)
	await _react_to_damage(before)


## [enemy] starting its turn on hazardous terrain takes the damage, ignoring defence and shield. Enemies don't steer
## clear of it. Returns true if it died.
func _hazard_tick(enemy: Enemy) -> bool:
	var damage := 0 if enemy.submerged else board.hazard_damage(enemy.tile_id)
	if damage <= 0:
		return false
	var before: Dictionary[Enemy, Vector2i] = {}
	before[enemy] = Vector2i(enemy.hp, enemy.shield)
	enemy.popup(tr("POPUP_HAZARD"), HAZARD_COLOR)
	SaveManager.run_data.damage_dealt += mini(damage, enemy.hp)
	enemy.take_direct_damage(damage)
	if enemy.is_dead():
		await _kill([enemy])
		return true
	await get_tree().create_timer(Anim.t(0.3)).timeout
	await _react_to_damage(before)
	return not is_instance_valid(enemy) or enemy.is_dead()


## Hurts [enemy], counting the health it actually lost as damage dealt. [shield_multiplier]: shield taken per point (2
## for armour piercing attacks).
func _damage_enemy(enemy: Enemy, amount: int, shield_multiplier: int = 1) -> void:
	SaveManager.run_data.damage_dealt += mini(Enemy.health_loss(enemy.defence, enemy.shield, amount, shield_multiplier), enemy.hp)
	enemy.take_damage(amount, shield_multiplier)


## Gold for killing an enemy of [data]: its own gold (higher for tougher biomes and bosses), plus a share per level
## entered this run.
static func kill_gold(data: EnemyData) -> int:
	return roundi(data.gold * (1.0 + GOLD_PER_DEPTH * maxi(SaveManager.run_data.path.size() - 1, 0)))


func _reward_kill(enemy: Enemy) -> void:
	var run := SaveManager.run_data
	var gold := kill_gold(enemy.data)
	run.add_gold(gold)
	run.enemies_defeated += 1
	run.progress_changed = true
	if enemy.base.attack_range > 1:
		run.count(&"ranged_kill")
	if enemy.data.is_boss:
		run.bosses_defeated += 1
		run.count(StringName("boss_defeated:%s" % enemy.base.id))
		# Down to the last health point after a last stand on this level
		if run.health == 1 and _sacrificed:
			run.count(&"clutch_boss_kill")
	player.popup(tr("POPUP_GOLD") % gold, Color(1.0, 0.85, 0.3))


## Turn order: nearest to the player first (sortable, so initiative can be added later).
func _enemy_order() -> Array[Enemy]:
	var order := board.get_enemies(true)
	var from := Hex.coords(player.tile_id)
	order.sort_custom(func(a: Enemy, b: Enemy): return Hex.distance(Hex.coords(a.tile_id), from) < Hex.distance(Hex.coords(b.tile_id), from))
	return order


## Unused defence dice still in the row.
func _held_dice() -> Array[int]:
	var held: Array[int] = []
	for result in results:
		if is_die_available(result.index) and result.category() == DieFace.Category.DEFENCE:
			held.append(result.index)
	return held


## Lets the player pick held defence dice against [enemy]'s rolled [damage] (or spends them automatically, if
## set), shown as entry [log_index] in the turn plan. [pierce]: block the hit ignores (automatic spending covers it).
## Returns the total defence chosen; sets [_dodged] / [_riposte] if a dodge / riposte face was among them.
func _choose_block(enemy: Enemy, damage: int, log_index: int, pierce: int = 0) -> int:
	var held := _held_dice()
	if held.is_empty() and _block_actives(enemy).is_empty():
		return 0
	var chosen: Array[int] = []
	if SaveManager.settings_data.auto_spend_defence and held.size() > 0:
		chosen = _auto_block(held, damage + pierce)
	else:
		_blocking = enemy
		_blocking_damage = damage
		_block_selected.clear()
		_block_with = null
		_block_offer = _block_actives(enemy)
		_enemy_log[log_index] = [tr("LOG_HITS_YOU") % [enemy.data.display_name, damage], tr("LOG_BLOCK_OR_TAKE")]
		_refresh()
		enemy.popup("!", Color(1.0, 0.6, 0.2))
		block_prompt.show_prompt(enemy.data.display_name, damage, _block_offer.map(func(a: Ability): return a.display_name))
		await _block_confirmed
		chosen = _block_selected.duplicate()
		_blocking = null
		_block_offer.clear()
		_block_selected.clear()
		_refresh_controls()
		await block_prompt.hide_prompt()
		if _block_with and _block_with.redirects():
			var redirect := _block_with as RedirectAbility
			var targets := redirect_targets()
			targets.shuffle()
			if not targets.is_empty() and _spend(_block_with):
				for i in mini(redirect.targets, targets.size()):
					_redirect_to.append(targets[i])
				_redirect_multiplier = redirect.multiplier
				player.popup(_block_with.display_name, Color(1.0, 0.85, 0.4))
				_refresh()
				return AttackContext.BLOCK_ALL
		elif _block_with and _spend(_block_with):
			player.popup(_block_with.display_name, Color(1.0, 0.85, 0.4))
			_refresh()
			return AttackContext.BLOCK_ALL
	_spent.append_array(chosen)
	_dodged = chosen.any(func(i: int): return results[i].face().has(Symbol.Type.DODGE))
	_riposte = chosen.any(func(i: int): return results[i].face().has(Symbol.Type.RIPOSTE))
	_refresh()
	return dice_value(chosen)


## Block actives ready to use against [_enemy]'s hit, for the block prompt. A redirect is only offered with an enemy
## next to the player to send the hit to.
func _block_actives(_enemy: Enemy) -> Array[Ability]:
	_sync_uses()
	return actives_of(Ability.Use.BLOCK).filter(func(a: Ability): return _uses.get(a.id, 0) > 0 \
			and (not a.redirects() or redirect_targets().size() > 0))


## Enemies a redirected hit can be sent to: those next to the player.
func redirect_targets() -> Array[Enemy]:
	var targets: Array[Enemy] = []
	for enemy in board.get_enemies():
		if Hex.distance(Hex.coords(player.tile_id), Hex.coords(enemy.tile_id)) == 1:
			targets.append(enemy)
	return targets


## Fewest dice that cover [needed]: all of them if they can't, else the smallest single die that does,
## else the largest first.
func _auto_block(held: Array[int], needed: int) -> Array[int]:
	if needed <= 0:
		return []
	var by_value := held.duplicate()
	by_value.sort_custom(func(a: int, b: int): return results[a].value() < results[b].value())
	if dice_value(by_value) <= needed:
		return by_value
	for index in by_value:
		if results[index].value() >= needed:
			var single: Array[int] = [index]
			return single
	var chosen: Array[int] = []
	for i in range(by_value.size() - 1, -1, -1):
		chosen.append(by_value[i])
		if dice_value(chosen) >= needed:
			break
	return chosen


func _take_hit() -> void:
	_block_selected.clear()
	_block_confirmed.emit()


func _click_block_die(index: int) -> void:
	if not _held_dice().has(index):
		dice_tray.get_die(index).shake(dice_tray.camera.global_basis.x * 0.1 * dice_tray._scale)
		return
	if _block_selected.has(index):
		_block_selected.erase(index)
	else:
		_block_selected.append(index)
	block_prompt.set_block_value(dice_value(_block_selected))
	_refresh()


# ===========================================================================================================================================
# Bosses
# ===========================================================================================================================================


## Spawns [boss]'s minion on each of [tiles], popping in one after another. They sit out this round's enemy phase
## (see [member Enemy.resting]). Awaitable.
func summon(boss: Enemy, tiles: Array[int]) -> void:
	boss.popup(tr("POPUP_SUMMON"), Color(0.75, 0.55, 1.0))
	for tile_id in tiles:
		board.spawn_minion(boss, tile_id).resting = true
		await get_tree().create_timer(Anim.t(0.2)).timeout
	_sync_enemies()
	await get_tree().create_timer(Anim.t(0.3)).timeout


## [boss] charges through [path]. Every piece along it takes an attack of its attack value and is knocked aside onto a
## free tile beside the path, then dragged along beside it as the charge goes on: [drag] tiles in all, fewer if the
## charge ends sooner, but always at least the knock aside. A piece with no room beside the path is pinned and takes
## [constant PIN_BONUS] more. The boss ends on the last free tile of the path (or stays put if there is none). Awaitable.
func charge(boss: Enemy, path: Array[int], drag: int = 1) -> void:
	var line: Array[int] = [boss.tile_id]
	line.append_array(path)
	var forward := Hex.coords(path[0]) - Hex.coords(boss.tile_id)
	# Pieces still being swept along beside the path: [piece, tiles of drag left]
	var dragging: Array[Array] = []
	await boss.charge_along(path, func(tile_id: int):
		for entry in dragging.duplicate():
			# Untyped: the piece may have been freed since
			var swept = entry[0]
			if is_instance_valid(swept) and not (swept is Enemy and swept.is_dead()):
				await push(swept, forward, 1)
			entry[1] -= 1
			if entry[1] <= 0:
				dragging.erase(entry)
		var piece := board.get_piece(tile_id)
		if piece == null or piece == boss:
			return
		var pinned := knock_aside_tile(piece, line) == -1
		if pinned:
			piece.popup(tr("POPUP_PINNED"), PIN_COLOR)
		await _hit_piece(boss, tile_id, boss.data.attack + (PIN_BONUS if pinned else 0), tr("NOTE_PINNED") if pinned else tr("NOTE_CHARGE"))
		if pinned or not is_instance_valid(piece) or piece != board.get_piece(tile_id) or _player_dead() or (piece is Enemy and (piece as Enemy).is_dead()):
			return
		var steps := clampi(path.size() - 1 - path.find(tile_id), 1, drag)
		if await knock_aside(piece, line) and steps > 1:
			dragging.append([piece, steps - 1]))


## [boss] bursts into flames: [damage] to every piece on the tiles up to [reach] along the six straight lines from it,
## which stop at walls and obstacles. Awaitable.
func flame_burst(boss: Enemy, reach: int, damage: int) -> void:
	boss.popup(tr("POPUP_FLAME_BURST"), Color(1.0, 0.55, 0.2))
	var tiles := burst_tiles(boss.tile_id, reach)
	board.highlight(tiles, HexTile.Highlight.TARGET)
	await get_tree().create_timer(Anim.t(0.6)).timeout
	for tile_id in tiles:
		board.spawn_terrain_effect(tile_id)
	for tile_id in tiles:
		if _player_dead():
			break
		await _hit_piece(boss, tile_id, damage, tr("NOTE_FLAMES"))
	board.clear_highlights()


## Tiles up to [reach] from [from_tile] along the six straight lines, each stopped by a wall or an obstacle.
func burst_tiles(from_tile: int, reach: int) -> Array[int]:
	var tiles: Array[int] = []
	for offset in Hex.NEIGHBOUR_OFFSETS:
		var cell := Hex.coords(from_tile)
		for step in reach:
			cell += offset
			var tile_id := Hex.id(cell)
			if not board.has_tile(tile_id) or board.blocks_sight(tile_id):
				break
			tiles.append(tile_id)
	return tiles


## [boss] marks [tiles] for an avalanche that lands at the start of its next turn ([method avalanche]). Awaitable.
func mark_avalanche(boss: Enemy, tiles: Array[int]) -> void:
	boss.avalanche = tiles
	boss.popup(tr("POPUP_AVALANCHE"), Color(0.6, 0.85, 1.0))
	board.warn(tiles)
	await get_tree().create_timer(Anim.t(0.5)).timeout


## The avalanche [boss] marked lands: [damage] to every piece still on its tiles. Awaitable.
func avalanche(boss: Enemy, damage: int) -> void:
	var tiles: Array[int] = []
	tiles.assign(boss.avalanche)
	boss.avalanche.clear()
	board.warn(tiles, false)
	for tile_id in tiles:
		board.spawn_terrain_effect(tile_id)
	for tile_id in tiles:
		if _player_dead():
			break
		await _hit_piece(boss, tile_id, damage, tr("NOTE_AVALANCHE"))


## [bomber] explodes where it stands: [damage] to whatever is on every tile next to it - the player (who may block) or
## other enemies (no gold). Its fuse goes out. Awaitable.
func blast(bomber: Enemy, damage: int) -> void:
	bomber.fuse_lit = false
	bomber.popup(tr("POPUP_BLAST"), Color(1.0, 0.45, 0.2))
	var tiles := board.get_neighbours(bomber.tile_id)
	board.highlight(tiles, HexTile.Highlight.TARGET)
	for tile_id in tiles:
		board.spawn_terrain_effect(tile_id)
	await get_tree().create_timer(Anim.t(0.4)).timeout
	for tile_id in tiles:
		if _player_dead():
			break
		await _hit_piece(bomber, tile_id, damage, tr("NOTE_BLAST"))
	board.clear_highlights()


## [enemy] is destroyed by its own rules (a bomber that has gone off): no gold. Awaitable.
func self_destruct(enemy: Enemy) -> void:
	enemy.hp = 0
	enemy.preview_hp = 0
	await _kill([enemy], false)


## An attack of [damage] by [attacker] on whatever stands on [tile_id]: the player (who may block) or another enemy.
func _hit_piece(attacker: Enemy, tile_id: int, damage: int, note: String) -> void:
	var piece := board.get_piece(tile_id)
	if piece == player:
		var ctx := AttackContext.new(attacker, player, damage, 0)
		ctx.source_note = note
		await hit_player(attacker, ctx, false)
	elif piece is Enemy and piece != attacker:
		await _hit_enemy(piece, damage)


## A boss's attack landing on one of its own side: defence applies, no gold or kill counted.
func _hit_enemy(victim: Enemy, damage: int) -> void:
	if victim.is_dead():
		return
	victim.take_damage(damage)
	if victim.is_dead():
		await _kill([victim], false)
	else:
		await get_tree().create_timer(Anim.t(0.2)).timeout


## [deaths] die: their death rules first (a lit fuse going off, [method BossBehaviour.on_death]), then gold and the
## kill count ([rewarded]: killed by the player), the death animations, and the minions of any boss among them.
## Awaitable.
func _kill(deaths: Array[Enemy], rewarded: bool = true) -> void:
	for dead in deaths:
		if is_instance_valid(dead) and dead.data.behaviour:
			await dead.data.behaviour.on_death(self, dead)
	for dead in deaths:
		if rewarded:
			_reward_kill(dead)
		dead.play_death()
	if deaths.size() > 0:
		await deaths[0].died
	await _dismiss_minions(deaths)


## Bosses that die take the minions they summoned with them (no gold). All [bosses] are gathered before awaiting, as
## each is freed once its death has played.
func _dismiss_minions(bosses: Array[Enemy]) -> void:
	var followers: Array[Enemy] = []
	for boss in bosses:
		if not is_instance_valid(boss):
			continue
		for follower in boss.minions():
			if not follower.dying and not followers.has(follower):
				followers.append(follower)
	for follower in followers:
		follower.hp = 0
		follower.preview_hp = 0
		follower.play_death()
	# They all fall on the same frame in the order they started, so the last one's death means every one is done
	if followers.size() > 0:
		await followers.back().died


## Lets bosses react to damage they took: [before] is each damaged enemy's health and shield (x, y) as they were.
func _react_to_damage(before: Dictionary[Enemy, Vector2i]) -> void:
	for target in before:
		if is_instance_valid(target) and not target.is_dead() and target.data.behaviour \
				and (target.hp < before[target].x or target.shield < before[target].y):
			await target.data.behaviour.on_damaged(self, target, before[target].x)


# ===========================================================================================================================================
# Planning
# ===========================================================================================================================================


## Re-simulates the plan from the start of the turn, dropping invalid actions, and updates all previews.
func _replan() -> void:
	var insert_at := _edit_index if _editing else actions.size()
	_hint_note = ""
	_plan_version += 1
	_sync_uses()
	var sim := TurnState.new(player.tile_id, board.get_enemies())
	sim.uses = _uses.duplicate()
	var valid: Array[PlannedAction] = []
	_insert_state = null
	for i in actions.size():
		if i == insert_at:
			_insert_state = sim.copy()
		if actions[i].simulate(sim, self):
			valid.append(actions[i])
	actions = valid
	_end_state = sim
	if _insert_state == null:
		_insert_state = sim.copy()
	if _editing:
		# The edited action's dice are free to re-use while it's out of the list
		_edit_index = mini(_edit_index, actions.size())

	# Selected dice must still be free
	selected = selected.filter(func(i: int): return is_die_available(i))
	_move_ctx = null
	_reachable.clear()
	_targets.clear()
	# Armed actives the plan can no longer pay for drop out
	_armed = _armed.filter(func(a: Ability): return _insert_state.uses.get(a.id, 0) > 0)
	if _dashing and _insert_state.uses.get(_dashing.id, 0) <= 0:
		_dashing = null
	if _dashing:
		_move_ctx = dash_context(_insert_state, _dashing)
		_reachable = board.find_reachable(_move_ctx)
	match _selected_category():
		DieFace.Category.MOVE:
			_move_ctx = move_context(_insert_state, selected)
			_reachable = board.find_reachable(_move_ctx)
		DieFace.Category.ATTACK:
			for enemy in _living_enemies(_insert_state):
				if board.in_attack_range(_insert_state.player_tile, enemy.tile_id, attack_range(selected)):
					_targets.append(enemy.tile_id)
	_refresh()


## Category of the selected dice, or OTHER if none are selected.
func _selected_category() -> DieFace.Category:
	return results[selected[0]].category() if selected.size() > 0 else DieFace.Category.OTHER


func _living_enemies(sim: TurnState) -> Array[Enemy]:
	var living: Array[Enemy] = []
	for enemy in board.get_enemies():
		if sim.is_alive(enemy):
			living.append(enemy)
	return living


## Each buff die adds 1 to every numeric face of its target category, then is spent; then passives change the dice.
## [fresh]: the dice just rolled - the whole row, or the dice of a re-roll. Buffs spent before a re-roll raise its
## dice too, and a buff it rolls raises the whole row.
func _apply_buffs(fresh: Array[DieResult]) -> void:
	for buff in results:
		if _auto_used.has(buff.index) and buff.face().is_buff() and not fresh.has(buff):
			for result in fresh:
				if _buff(buff, result):
					dice_tray.get_die(result.index).set_face_display(result.face_index, result.display_face())
	for buff in fresh:
		if not buff.face().is_buff():
			continue
		_auto_used.append(buff.index)
		var buff_die := dice_tray.get_die(buff.index)
		buff_die.pop()
		await get_tree().create_timer(Anim.t(0.2)).timeout
		for result in results:
			if _buff(buff, result):
				dice_tray.get_die(result.index).set_face_display(result.face_index, result.display_face())
		buff_die.set_state(Die3D.State.USED)
		await get_tree().create_timer(Anim.t(0.25)).timeout
	# Passive abilities that change rolled dice (e.g. +1 to every defence die)
	for ability in abilities():
		var changed := false
		for result in fresh:
			if not _auto_used.has(result.index) and ability.modify_result(result):
				dice_tray.get_die(result.index).set_face_display(result.face_index, result.display_face())
				changed = true
		if changed:
			player.popup(ability.display_name, Color(1.0, 0.85, 0.4))
			await get_tree().create_timer(Anim.t(0.3)).timeout


## Adds [buff]'s +1 to [result] if it applies (another numeric die of its category with room to grow). True if it did.
func _buff(buff: DieResult, result: DieResult) -> bool:
	if result == buff or result.face().is_buff() or not result.can_buff() or result.category() != buff.face().buff_category():
		return false
	result.bonus += 1
	return true


# ===========================================================================================================================================
# Re-rolls
# ===========================================================================================================================================


## Re-rolls a turn starts with: [constant REROLLS_PER_TURN] plus whatever abilities add.
func rerolls_per_turn() -> int:
	var total := REROLLS_PER_TURN
	for ability in abilities():
		total += ability.extra_rerolls()
	return total


## True if the die at [index] can go into a re-roll: unused (not used up as a buff) and not banked.
func can_reroll(index: int) -> bool:
	return is_die_available(index) and not _banked.has(index)


func _can_start_reroll() -> bool:
	return state == State.PLAN and _end_state != null and _rerolls_left > 0 and results.any(func(r: DieResult): return can_reroll(r.index))


## Once the dice are in the row: the re-roll prompt asks for the dice to roll again. With no re-roll to offer, it goes
## straight on to the heals and planning ([method _end_reroll_phase]).
func _start_reroll_pick() -> void:
	if not _can_start_reroll():
		await _end_reroll_phase()
		return
	_rerolling = true
	_reroll_selected.clear()
	_reroll_prompt.show_prompt(_rerolls_left)
	_refresh()


## The prompt's button: rolls the picked dice again, or with none picked (CONTINUE) keeps them all.
func _reroll_pressed() -> void:
	if state != State.PLAN or not _rerolling:
		return
	if _reroll_selected.is_empty():
		await _end_reroll_phase()
	else:
		await _reroll()


func _click_reroll_die(index: int) -> void:
	if not can_reroll(index):
		dice_tray.get_die(index).shake(dice_tray.camera.global_basis.x * 0.1 * dice_tray._scale)
		_hint_note = tr("HINT_REROLL_BANKED") if _banked.has(index) else tr("HINT_REROLL_USED")
		_refresh()
		return
	if _reroll_selected.has(index):
		_reroll_selected.erase(index)
	else:
		_reroll_selected.append(index)
	_reroll_prompt.set_picked(_reroll_selected.size())
	_hint_note = ""
	_refresh()


func _clear_reroll_picks() -> void:
	_reroll_selected.clear()
	_reroll_prompt.set_picked(0)
	_hint_note = ""
	_refresh()


## Stops picking dice to re-roll, if that was going on, and takes the prompt down.
func _end_reroll_pick() -> void:
	_rerolling = false
	_reroll_selected.clear()
	if _reroll_prompt and _reroll_prompt.visible:
		_reroll_prompt.hide_prompt()


## Rolls the picked dice again. Every other die is banked for the rest of the turn, so it can't be re-rolled by a later
## re-roll either. Buffs and passives then apply to the new faces ([method _apply_buffs]), and the prompt comes back if
## there's another re-roll.
func _reroll() -> void:
	var picked: Array[int] = _reroll_selected.duplicate()
	_end_reroll_pick()
	_rerolls_left -= 1
	for result in results:
		if not picked.has(result.index) and not _banked.has(result.index):
			_banked.append(result.index)
	_set_state(State.ROLL)
	_refresh()
	var fresh: Array[DieResult] = await dice_tray.reroll(picked)
	for result in fresh:
		results[result.index] = result
	await _apply_buffs(fresh)
	_set_state(State.PLAN)
	_replan()
	await _start_reroll_pick()


## The re-roll is over (made, kept or not on offer): the prompt goes, heal dice heal, and planning starts.
func _end_reroll_phase() -> void:
	_end_reroll_pick()
	await _apply_heals()
	_replan()


## Each heal die in the row heals the player by its value (or cures their poison, see [method heal_player]) and is used
## up. Only once the re-roll is over, so heal dice can still be re-rolled.
func _apply_heals() -> void:
	var heals: Array[DieResult] = []
	for result in results:
		if result.face().is_heal() and is_die_available(result.index):
			heals.append(result)
	if heals.is_empty():
		return
	_set_state(State.ROLL)
	_refresh()
	for result in heals:
		_auto_used.append(result.index)
		var die := dice_tray.get_die(result.index)
		die.pop()
		await get_tree().create_timer(Anim.t(0.2)).timeout
		await heal_player(result.value())
		die.set_state(Die3D.State.USED)
	_set_state(State.PLAN)


# ===========================================================================================================================================
# Enemy intents
# ===========================================================================================================================================


## What every enemy is forecast to do in the coming enemy turn if the plan simulated in [sim] plays out, in the order
## they will act (nearest the player first). Each one's move leaves its tile free and takes the one it ends on for
## those after it. Empty once the enemies have had their turn this round.
func forecast_enemy_turn(sim: TurnState) -> Array[EnemyIntent]:
	var intents: Array[EnemyIntent] = []
	if _enemies_acted:
		return intents
	var ignored: Array[BoardPiece] = [player]
	ignored.append_array(sim.dead_enemies())
	var blocked: Array[int] = [sim.player_tile]
	var order := board.get_enemies(true)
	var from := Hex.coords(sim.player_tile)
	order.sort_custom(func(a: Enemy, b: Enemy): return Hex.distance(Hex.coords(a.tile_id), from) < Hex.distance(Hex.coords(b.tile_id), from))
	for enemy in order:
		var hp: int = sim.enemy_hp.get(enemy, enemy.hp)
		if hp <= 0:
			continue
		# Poison bites first, through defence and shield
		var poison := Enemy.health_loss(sim.enemy_defence.get(enemy, enemy.defence), sim.enemy_shield.get(enemy, enemy.shield), 1)
		if sim.poisoned.has(enemy) and poison >= hp:
			ignored.append(enemy)
			continue
		var intent := EnemyIntent.new(enemy, sim, sim.player_tile, ignored, blocked)
		if sim.stunned.has(enemy):
			intent.skip = EnemyIntent.Skip.STUNNED
		elif enemy.resting:
			intent.skip = EnemyIntent.Skip.RESTING
		else:
			intent.attacks = strikes_after(enemy, sim.retaliated)
			intent.damage = enemy.data.attack
			if enemy.data.behaviour:
				enemy.data.behaviour.forecast(self, enemy, intent)
			else:
				forecast_standard(enemy, intent)
		if intent.end_tile() != enemy.tile_id:
			ignored.append(enemy)
			blocked.append(intent.end_tile())
		intents.append(intent)
	return intents


## The usual enemy turn as a forecast ([method standard_enemy_turn]): the move the enemy AI would make on the board
## [intent] describes, then its attacks if the player is in reach from there. [kite]: it shoots from as far away as it
## can instead ([method EnemyAI.find_kite_path]).
func forecast_standard(enemy: Enemy, intent: EnemyIntent, kite: bool = false) -> void:
	if kite:
		intent.path = EnemyAI.find_kite_path(enemy, board, intent.target, intent.ignored, intent.blocked)
	else:
		intent.path = EnemyAI.find_path(enemy, board, intent.target, intent.ignored, intent.blocked)
	intent.strikes = intent.attacks if enemy.data.has_attack() and enemy.can_hit(intent.target, intent.end_tile()) else 0


## Re-forecasts the enemy turn when the plan, or the draft action hovered, has changed since the last time, and redraws
## it. Nothing is shown outside planning.
func _refresh_intents(planning: bool) -> void:
	var probe: PlannedAction = null
	var key := ""
	if planning and _end_state != null:
		if not _editing:
			probe = _draft_probe()
		key = "%d:%d:%d" % [turn_number, _plan_version, hovered_tile if probe else -1]
	if key == _intent_key:
		return
	_intent_key = key
	_intents.clear()
	if key != "":
		var sim := _end_state
		if probe:
			var probed := _end_state.copy()
			if probe.simulate(probed, self):
				sim = probed
		_intents = forecast_enemy_turn(sim)
		_intent_steady = steady_bonus(sim.moved)
	_draw_intents()


## Each enemy's forecast move as a solid line (arrows for a blink) to a see-through ghost of it where it ends, with an
## arc to the player for a ranged attack and its damage at its feet; every tile it's forecast to attack gets the threat
## overlay.
func _draw_intents() -> void:
	for child in _intent_root.get_children():
		child.queue_free()
	var threatened: Array[int] = []
	for intent in _intents:
		var end := intent.end_tile()
		if intent.path.size() > 0:
			if intent.blinks:
				_add_teleport_arrows(intent.enemy.tile_id, end, _intent_root, _intent_arrow_mesh)
			else:
				_add_intent_path(intent.enemy.tile_id, intent.path)
			_add_intent_ghost(intent.enemy, end)
		if intent.strikes > 0:
			if not threatened.has(intent.target):
				threatened.append(intent.target)
			_add_attack_arc(end, intent.target, _intent_root, INTENT_COLOR)
			_add_intent_label(intent, end)
		for tile_id in intent.area:
			if not threatened.has(tile_id):
				threatened.append(tile_id)
	board.show_threats(threatened)


## Solid line from [from] through [path]. Between two tiles it rises to the higher one, so it never dips into a tile.
func _add_intent_path(from: int, path: Array[int]) -> void:
	var tiles: Array[int] = [from]
	tiles.append_array(path)
	var points: Array[Vector3] = []
	for i in tiles.size():
		var point := board.cell_top_local(Hex.coords(tiles[i])) + Vector3.UP * INTENT_PATH_LIFT
		if i > 0:
			var previous: Vector3 = points.back()
			var middle := (previous + point) / 2.0
			middle.y = maxf(previous.y, point.y)
			points.append(middle)
		points.append(point)
	var line := PathLine.new()
	_intent_root.add_child(line)
	line.setup(points, INTENT_COLOR)


func _add_intent_ghost(enemy: Enemy, tile_id: int) -> void:
	var ghost := Cutout.new()
	ghost.texture = enemy.data.texture
	ghost.tint = enemy.data.tint * INTENT_GHOST_TINT
	ghost.height = enemy.cutout.height
	ghost.thickness = enemy.cutout.thickness
	ghost.casts_shadow = false
	ghost.opacity = INTENT_GHOST_OPACITY
	_intent_root.add_child(ghost)
	ghost.flash = INTENT_GHOST_FLASH
	ghost.position = board.cell_top_local(Hex.coords(tile_id))


## The damage of each forecast attack, and how many, at the attacker's feet.
func _add_intent_label(intent: EnemyIntent, tile_id: int) -> void:
	var label := Label3D.new()
	label.text = tr("INTENT_LABEL_ONE") % intent.damage if intent.strikes == 1 else tr("INTENT_LABEL_MANY") % [intent.damage, intent.strikes]
	label.modulate = INTENT_COLOR
	label.font_size = INTENT_LABEL_SIZE
	label.outline_size = 14
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 9
	_intent_root.add_child(label)
	label.position = board.cell_top_local(Hex.coords(tile_id)) + Vector3.UP * 0.2


## The forecast as one read-only entry after the plan: the most damage the enemies can deal the player, and a line for
## each enemy. Empty if there's nothing to forecast.
func _intent_entry() -> Dictionary:
	if _intents.is_empty():
		return {}
	var total := 0
	var lines: PackedStringArray = []
	for intent in _intents:
		total += intent.max_damage(_intent_steady)
		lines.append(tr("INTENT_LINE") % [intent.enemy.data.display_name, ", ".join(_intent_phrases(intent))])
	if _intent_steady > 0 and total > 0:
		lines.append(tr("INTENT_STEADY") % _intent_steady)
	return {
		title = tr("INTENT_SUMMARY") % total if total > 0 else tr("INTENT_SUMMARY_NONE"),
		detail = "\n".join(lines),
		kind = DieFace.Category.OTHER,
		status = ActionList.LOG,
	}


## What [intent] does, as short phrases for its turn plan line.
func _intent_phrases(intent: EnemyIntent) -> PackedStringArray:
	var phrases: PackedStringArray = []
	match intent.skip:
		EnemyIntent.Skip.STUNNED:
			phrases.append(tr("INTENT_STUNNED"))
			return phrases
		EnemyIntent.Skip.RESTING:
			phrases.append(intent.note if intent.note != "" else tr("INTENT_RESTING"))
			return phrases
	if intent.area.size() > 0:
		phrases.append(tr("INTENT_AREA") % [intent.note, intent.area_damage])
	elif intent.note != "" and intent.strikes == 0:
		phrases.append(intent.note)
	if intent.strikes == 1:
		phrases.append(tr("INTENT_ATTACKS_ONE") % intent.damage)
	elif intent.strikes > 1:
		phrases.append(tr("INTENT_ATTACKS_MANY") % [intent.strikes, intent.damage])
	if intent.strikes > 0 and intent.note != "" and intent.area.is_empty():
		phrases.append(intent.note)
	if phrases.is_empty():
		phrases.append(tr("INTENT_MOVES") if intent.path.size() > 0 else tr("INTENT_WAITS"))
	return phrases


# ===========================================================================================================================================
# Previews
# ===========================================================================================================================================


func _refresh() -> void:
	if not board:
		return
	_refresh_dice()
	_refresh_board()
	_refresh_list()
	_refresh_controls()


func _refresh_dice() -> void:
	for result in results:
		var die := dice_tray.get_die(result.index)
		if die == null:
			continue
		var die_state := Die3D.State.IDLE
		if _end_state and not is_die_available(result.index):
			die_state = Die3D.State.USED
		elif selected.has(result.index) or _block_selected.has(result.index) or _reroll_selected.has(result.index):
			die_state = Die3D.State.SELECTED
		elif _rerolling and not can_reroll(result.index):
			die_state = Die3D.State.DISABLED
		if die.state != die_state:
			die.set_state(die_state)
		var lift := 0.0
		if die_state == Die3D.State.SELECTED:
			lift = SELECTED_LIFT
		elif result.index == hovered_die and die_state == Die3D.State.IDLE and (state == State.PLAN or _blocking):
			lift = HOVER_LIFT
		die.lift(dice_tray.camera.global_basis.y * lift * dice_tray._scale)


func _refresh_board() -> void:
	board.clear_highlights()
	var planning := state == State.PLAN
	_ghost.visible = planning and _end_state != null and _end_state.player_tile != player.tile_id
	if _ghost.visible:
		_ghost.position = board.cell_top_local(Hex.coords(_end_state.player_tile))
	_draw_planned_paths(planning)
	_refresh_intents(planning)
	_refresh_enemies(planning)
	if not planning:
		return

	if show_los:
		var from := _insert_state.player_tile
		var visible_ids: Array[int] = []
		var hidden_ids: Array[int] = []
		for tile_id in board.tiles:
			if tile_id != from:
				(visible_ids if board.has_line_of_sight(from, tile_id) else hidden_ids).append(tile_id)
		board.highlight(visible_ids, HexTile.Highlight.VALID)
		board.highlight(hidden_ids, HexTile.Highlight.INVALID)
	if _move_ctx:
		board.highlight(_reachable, HexTile.Highlight.MOVABLE)
		if _reachable.has(hovered_tile):
			board.highlight(_move_ctx.path_to(hovered_tile), HexTile.Highlight.VALID)
			# A move active hits the enemies on its line
			if _dashing and _dashing.damage > 0:
				var hit: Array[int] = []
				for enemy in dash_victims(_insert_state.player_tile, hovered_tile):
					hit.append(enemy.tile_id)
				board.highlight(hit, HexTile.Highlight.TARGET)
			# So does a charge
			elif _move_ctx.charge:
				var hit: Array[int] = []
				for enemy in charge_victims(_move_ctx.path_to(hovered_tile)):
					if _insert_state.is_alive(enemy):
						hit.append(enemy.tile_id)
				board.highlight(hit, HexTile.Highlight.TARGET)
	match _selected_category():
		DieFace.Category.ATTACK:
			var out_of_range: Array[int] = []
			for enemy in _living_enemies(_insert_state):
				if not _targets.has(enemy.tile_id):
					out_of_range.append(enemy.tile_id)
			board.highlight(out_of_range, HexTile.Highlight.INVALID)
			var preview := _hovered_attack()
			if preview:
				board.highlight(preview.aoe_tiles, HexTile.Highlight.VALID)
			board.highlight(_targets, HexTile.Highlight.TARGET)
	board.select(hovered_tile)


## Planned HP and statuses for the overhead info; enemies killed by the plan are darkened.
func _refresh_enemies(planning: bool) -> void:
	for enemy in board.get_enemies():
		if not planning or _end_state == null:
			enemy.preview_hp = enemy.hp
			enemy.preview_shield = enemy.shield
			enemy.preview_defence = enemy.defence
			enemy.preview_skips_attack = state == State.ENEMY_TURN and (enemy.resting or _retaliated.count(enemy) >= enemy.data.attacks_per_turn)
			enemy.preview_stunned = enemy.stunned
			enemy.preview_poisoned = enemy.poisoned
			enemy.preview_burning = enemy.burn > 0
			enemy.cutout.flash = Color(0, 0, 0, 0)
			_update_retaliation(enemy)
			continue
		enemy.preview_hp = _end_state.enemy_hp.get(enemy, enemy.hp)
		enemy.preview_shield = _end_state.enemy_shield.get(enemy, enemy.shield)
		enemy.preview_defence = _end_state.enemy_defence.get(enemy, enemy.defence)
		# No enemy turn follows once the enemies have gone first, so nothing is lost by retaliating
		enemy.preview_skips_attack = not _enemies_acted and (enemy.resting or _end_state.retaliated.count(enemy) >= enemy.data.attacks_per_turn)
		enemy.preview_stunned = _end_state.stunned.has(enemy)
		enemy.preview_poisoned = _end_state.poisoned.has(enemy)
		enemy.preview_burning = _end_state.burning.has(enemy)
		_update_retaliation(enemy)
	# Hovering a target previews the selected attack (and any area hits) on top of the plan
	var preview := _hovered_attack()
	if planning and preview:
		var target := preview.target as Enemy
		_preview_damage(target, preview.damage(), preview.shield_multiplier())
		for tile_id in preview.aoe_tiles:
			var other := board.get_piece(tile_id) as Enemy
			if other and _end_state.is_alive(other):
				_preview_damage(other, preview.split(other, 0).damage(), preview.shield_multiplier())
	for enemy in board.get_enemies():
		if planning and _end_state:
			enemy.cutout.flash = Color(0.1, 0.08, 0.1, 0.6 if enemy.preview_hp <= 0 else 0.0)


## Retaliation badge: shown on the player's turn, lit if [enemy] would strike back if attacked now.
func _update_retaliation(enemy: Enemy) -> void:
	enemy.show_retaliation = not results.is_empty() and (state == State.ROLL or state == State.PLAN or state == State.RESOLVE)
	enemy.can_retaliate = not (enemy.stunned or enemy.preview_stunned) and can_retaliate(enemy)
	# While planning, attacks the plan already draws a strike back from count too
	if enemy.can_retaliate and state == State.PLAN and _end_state != null:
		enemy.can_retaliate = has_attack_to_strike_back(enemy, _end_state.retaliated)


## Takes [amount] off the planned defence, shield ([shield_multiplier] per point) and health shown for [enemy].
func _preview_damage(enemy: Enemy, amount: int, shield_multiplier: int = 1) -> void:
	var past := Enemy.past_defence(enemy.preview_defence, amount, shield_multiplier)
	enemy.preview_defence -= Enemy.defence_loss(enemy.preview_defence, amount, shield_multiplier)
	var through := Enemy.through_shield(enemy.preview_shield, past, shield_multiplier)
	enemy.preview_shield -= Enemy.shield_loss(enemy.preview_shield, past, shield_multiplier)
	enemy.preview_hp -= through


## The selected attack dice aimed at the hovered target, or null.
func _hovered_attack() -> AttackContext:
	if state != State.PLAN or _selected_category() != DieFace.Category.ATTACK or not _targets.has(hovered_tile):
		return null
	return player_attack_context(board.get_piece(hovered_tile), selected, _armed, _first_planned(), _insert_state.player_tile, _insert_state.boosts,
			_insert_state.moved_since_attack)


## Dotted line along every planned move; teleports get an arrow out of the start and one into the target.
## The hovered teleport target is previewed the same way.
func _draw_planned_paths(show: bool) -> void:
	for dot in _path_dots.get_children():
		dot.queue_free()
	if not show:
		return
	var from := player.tile_id
	for action in actions:
		if action is MoveAction:
			if action.teleport:
				_add_teleport_arrows(from, action.target)
			else:
				_add_dotted_path(from, action.path)
			from = action.target
		elif action is DashAction:
			_add_teleport_arrows(from, action.target)
			from = action.target
		elif action is AttackAction:
			_add_attack_arc(from, action.enemy.tile_id)
	if _move_ctx and _move_ctx.teleport and _reachable.has(hovered_tile):
		_add_teleport_arrows(_insert_state.player_tile, hovered_tile)
	if _hovered_attack():
		_add_attack_arc(_insert_state.player_tile, hovered_tile)


## Planned ranged attack: the same red arc (or [color]), drawn in full (nothing for melee). Planned-path markers go
## under [parent] (the plan's by default).
func _add_attack_arc(from: int, to: int, parent: Node3D = null, color: Color = AttackArc.COLOR) -> void:
	if Hex.distance(Hex.coords(from), Hex.coords(to)) <= 1:
		return
	var arc := AttackArc.new()
	(parent if parent else _path_dots).add_child(arc)
	arc.setup(board.cell_top_local(Hex.coords(from)), board.cell_top_local(Hex.coords(to)), 1.0, color)


func _add_dotted_path(from: int, path: Array[int], parent: Node3D = null, mesh: Mesh = null) -> void:
	var points: Array[Vector3] = [_path_point(from)]
	for tile_id in path:
		points.append(_path_point(tile_id))
	for i in range(1, points.size()):
		var steps := maxi(1, int(points[i - 1].distance_to(points[i]) / PATH_DOT_SPACING))
		for s in steps:
			_add_marker(mesh if mesh else _dot_mesh, points[i - 1].lerp(points[i], float(s) / steps), Basis.IDENTITY, parent)


func _add_teleport_arrows(from: int, to: int, parent: Node3D = null, mesh: Mesh = null) -> void:
	var a := _path_point(from)
	var b := _path_point(to)
	var direction := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	var facing := Basis.looking_at(direction)
	var arrow: Mesh = mesh if mesh else _arrow_mesh
	# Out of the start, and ending just short of the target's centre
	_add_marker(arrow, a + direction * 0.12, facing, parent)
	_add_marker(arrow, b - direction * (ARROW_LENGTH + 0.05), facing, parent)


func _path_point(tile_id: int) -> Vector3:
	return board.cell_top_local(Hex.coords(tile_id)) + Vector3.UP * 0.08


func _add_marker(mesh: Mesh, at: Vector3, facing: Basis = Basis.IDENTITY, parent: Node3D = null) -> void:
	var marker := MeshInstance3D.new()
	marker.mesh = mesh
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.transform = Transform3D(facing, at)
	(parent if parent else _path_dots).add_child(marker)


func _refresh_list() -> void:
	var list: Array[Dictionary] = []
	var draft := _draft_entry()
	for i in actions.size():
		if _editing and i == _edit_index and not draft.is_empty():
			list.append(draft)
		list.append(_action_entry(actions[i], ActionList.PLAYED if i < _played else ActionList.SET))
	if not draft.is_empty() and (not _editing or _edit_index >= actions.size()):
		list.append(draft)
	# What the enemies are forecast to do once the plan has played out
	if state == State.PLAN:
		var forecast := _intent_entry()
		if not forecast.is_empty():
			list.append(forecast)
	# Enemy attacks follow the plan as read-only entries
	for entry in _enemy_log:
		if entry[0] != "":
			list.append({title = entry[0], detail = entry[1], kind = DieFace.Category.OTHER, status = ActionList.LOG})
	action_list.show_entries(list, state == State.PLAN and not _rerolling)
	action_list.set_header(tr("HUD_TURN_HEADER") % [turn_number, tr(STATE_NAMES[state])])
	action_list.set_play_enabled(state == State.PLAN and not _rerolling)
	action_list.set_hint(_hint())
	_refresh_attack_preview()


func _action_entry(action: PlannedAction, status: StringName) -> Dictionary:
	return {title = action.describe(self), detail = action.detail(self), kind = action.kind(), status = status}


## The entry being made (dice clicked, a dash armed) or edited, in white: as it would be planned on the hovered tile
## or target, else the dice value and breakdown so far. Empty if nothing is being made.
func _draft_entry() -> Dictionary:
	if state != State.PLAN or _insert_state == null:
		return {}
	var probe := _draft_probe()
	if probe == null:
		if _dashing:
			return {title = tr("PLAN_DRAFT_DASH") % _dashing.display_name, detail = tr("DETAIL_DASH") % _dashing.reach,
					kind = DieFace.Category.MOVE, status = ActionList.ACTIVE}
		match _selected_category():
			DieFace.Category.MOVE:
				if _move_ctx:
					var draft := "PLAN_DRAFT_TELEPORT" if _move_ctx.teleport else "PLAN_DRAFT_CHARGE" if _move_ctx.charge else "PLAN_DRAFT_MOVE"
					return {title = tr(draft) % dice_value(selected),
							detail = move_breakdown(selected, _move_ctx), kind = DieFace.Category.MOVE, status = ActionList.ACTIVE}
			DieFace.Category.ATTACK:
				var ctx := player_attack_context(null, selected, _armed, _first_planned(), _insert_state.player_tile, _insert_state.boosts,
						_insert_state.moved_since_attack)
				return {title = tr("PLAN_DRAFT_ATTACK") % dice_value(selected), detail = attack_sum_text(ctx, selected),
						kind = DieFace.Category.ATTACK, status = ActionList.ACTIVE}
	if probe and probe.simulate(_insert_state.copy(), self):
		return _action_entry(probe, ActionList.ACTIVE)
	# Editing with every die put down: the action as it was
	if _editing:
		return _action_entry(_editing, ActionList.ACTIVE)
	return {}


## The action the selected dice (or the armed move active) would make on the hovered tile or target, or null.
func _draft_probe() -> PlannedAction:
	if state != State.PLAN or _insert_state == null:
		return null
	if _dashing:
		return DashAction.new(_dashing, hovered_tile) if _reachable.has(hovered_tile) else null
	match _selected_category():
		DieFace.Category.MOVE:
			if _reachable.has(hovered_tile):
				return MoveAction.new(selected, hovered_tile)
		DieFace.Category.ATTACK:
			if _targets.has(hovered_tile):
				return AttackAction.new(selected, board.get_piece(hovered_tile), _armed)
	return null


## The attack being planned (selected attack dice and armed actives), aimed at the hovered target if any.
func _refresh_attack_preview() -> void:
	if attack_preview == null:
		return
	var attacking := _selected_category() == DieFace.Category.ATTACK
	if state != State.PLAN or not (attacking or (selected.is_empty() and _armed.size() > 0)):
		attack_preview.hide_preview()
		return
	var dice: Array[int] = []
	if attacking:
		dice.assign(selected)
	var target: Enemy = board.get_piece(hovered_tile) as Enemy if _targets.has(hovered_tile) else null
	var chosen: Array[DieResult] = []
	for i in dice:
		chosen.append(results[i])
	var ctx := player_attack_context(target, dice, _armed, _first_planned(), _insert_state.player_tile, _insert_state.boosts,
			_insert_state.moved_since_attack)
	# An ice shield counts as health to get through, and so does defence unless the attack pierces
	var target_hp: int = 0
	if target:
		target_hp = _end_state.enemy_hp.get(target, target.hp) + _end_state.enemy_shield.get(target, target.shield)
		if not ctx.pierces():
			target_hp += _end_state.enemy_defence.get(target, target.defence)
	attack_preview.show_attack(chosen, ctx, _armed, target, target_hp)


## True if an attack added to the plan now would be the turn's first.
func _first_planned() -> bool:
	return _insert_state != null and _insert_state.attacks == 0


func _hint() -> String:
	if _blocking:
		return tr("HINT_BLOCK_OR_TAKE_HIT") % [_blocking.data.display_name, _blocking_damage]
	if _hint_note != "" and state == State.PLAN:
		return _hint_note
	if _rerolling and state == State.PLAN:
		return tr("HINT_REROLL") % _reroll_selected.size()
	match state:
		State.ROLL:
			return tr("HINT_ROLLING")
		State.RESOLVE:
			return tr("HINT_RESOLVING")
		State.ENEMY_TURN:
			if results.is_empty() and actions.is_empty():
				return tr("HINT_STUNNED_LOSE_TURN")
			return tr("HINT_ENEMY_TURN")
		State.LEVEL_CLEAR:
			return clear_hint
		State.GAME_OVER:
			return tr("HINT_DEFEATED")
	var armed_names := " + ".join(_armed.map(func(a: Ability): return a.display_name))
	var armed_note := "  " + tr("HINT_ARMED_NOTE") % armed_names if _armed.size() > 0 else ""
	match _selected_category():
		DieFace.Category.ATTACK:
			var range_note := "  " + tr("HINT_RANGE_LOST_NOTE") if is_range_lost(selected) else ""
			return tr("HINT_ATTACK") % [dice_value(selected), attack_range(selected), range_note, armed_note]
	if selected.size() > 0:
		if is_teleport_lost(selected):
			return tr("HINT_MOVE_TELEPORT_LOST") % dice_value(selected)
		if _move_ctx and _move_ctx.teleport:
			return tr("HINT_TELEPORT") % _move_ctx.budget
		if _move_ctx and _move_ctx.charge:
			return tr("HINT_CHARGE") % [_move_ctx.budget, CHARGE_DAMAGE]
		if is_charge_lost(selected):
			return tr("HINT_MOVE_CHARGE_LOST") % dice_value(selected)
		var frozen_note := " " + tr("HINT_FROZEN_NOTE") % dice_value(selected) if player.frozen and _move_ctx and not _move_ctx.teleport else ""
		return tr("HINT_MOVE") % [_move_ctx.budget if _move_ctx else dice_value(selected), frozen_note]
	if _dashing:
		return tr("HINT_DASH") % [_dashing.display_name, _dashing.reach]
	if _editing:
		return tr("HINT_EDITING")
	if _armed.size() > 0:
		return tr("HINT_ARMED") % armed_names
	if _enemies_acted:
		return tr("HINT_ENEMIES_ACTED")
	if actions.is_empty():
		return tr("HINT_PLAN_OR_ENEMIES_FIRST")
	return tr("HINT_PLAN")


var _dot_mesh: SphereMesh
var _arrow_mesh: ArrayMesh
var _intent_arrow_mesh: ArrayMesh


func _create_previews() -> void:
	if _path_dots and is_instance_valid(_path_dots):
		_path_dots.queue_free()
	if _intent_root and is_instance_valid(_intent_root):
		_intent_root.queue_free()
	if _ghost and is_instance_valid(_ghost):
		_ghost.queue_free()
	_path_dots = Node3D.new()
	board.add_child(_path_dots)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.95, 0.7)
	_dot_mesh = SphereMesh.new()
	_dot_mesh.radius = 0.04
	_dot_mesh.height = 0.08
	_dot_mesh.radial_segments = 8
	_dot_mesh.rings = 4
	_dot_mesh.material = material
	_arrow_mesh = _create_arrow_mesh(material)

	# Enemy intents: blink arrows in their own colour (paths are PathLines)
	_intent_root = Node3D.new()
	board.add_child(_intent_root)
	_intents.clear()
	_intent_key = ""
	var intent_material: StandardMaterial3D = material.duplicate()
	intent_material.albedo_color = INTENT_COLOR
	_intent_arrow_mesh = _create_arrow_mesh(intent_material)

	# Ghost of the player at the planned end position
	_ghost = Cutout.new()
	_ghost.texture = player.cutout.texture
	_ghost.tint = Color(0.85, 0.92, 1.0)
	_ghost.casts_shadow = false
	_ghost.visible = false
	board.add_child(_ghost)


## Clears everything ready for a new level.
func reset() -> void:
	turn_number = 0
	hovered_tile = -1
	hovered_die = -1
	results.clear()
	actions.clear()
	selected.clear()
	_end_state = null
	_editing = null
	_end_reroll_pick()
	_banked.clear()
	_riposted.clear()
	_set_state(State.IDLE)
	if _order_prompt:
		_order_prompt.hide_button()
		_equipment_bar.hide_bar()
	if dice_tray:
		await dice_tray.clear()


## Flat arrow lying on the XZ plane, pointing along -Z from the origin.
func _create_arrow_mesh(material: Material) -> ArrayMesh:
	var shaft := 0.07
	var head := 0.2
	var head_start := -ARROW_LENGTH * 0.55
	var points := PackedVector3Array([
		Vector3(-shaft, 0, 0), Vector3(shaft, 0, 0), Vector3(shaft, 0, head_start),
		Vector3(-shaft, 0, 0), Vector3(shaft, 0, head_start), Vector3(-shaft, 0, head_start),
		Vector3(-head, 0, head_start), Vector3(head, 0, head_start), Vector3(0, 0, -ARROW_LENGTH),
	])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var arrow_material: StandardMaterial3D = material.duplicate()
	arrow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, arrow_material)
	return mesh


func _set_state(new_state: State) -> void:
	state = new_state
	state_changed.emit(state)


func _pool() -> Array[DieType]:
	var types: Array[DieType] = []
	if debug_pool.size() > 0:
		types = debug_pool.duplicate()
	else:
		types = SaveManager.run_data.pool_types()
	# Extra dice from abilities (e.g. armour) come after the pool, so pool indices stay put
	for ability in abilities():
		types.append_array(ability.extra_dice())
	return types


func _design() -> DieDesign:
	if debug_pool.size() > 0 and debug_design:
		return debug_design
	return Database.get_content("die_designs", SaveManager.progression_data.die_design)
