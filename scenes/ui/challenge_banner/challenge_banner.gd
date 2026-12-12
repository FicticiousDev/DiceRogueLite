class_name ChallengeBanner
extends CanvasLayer

## The level's goal or turn limit under the top bar, announced in the centre of the screen as the level starts, its
## [Tooltip] restating the goal. Three kinds ([enum Mode]):
## - CHALLENGE (challenge levels): counts the turns of the challenge's limit. Gold once cleared in time, red once the
##   limit has passed
## - TURN_GOAL (kill-all normal levels and bosses, LevelData.target_turns): a bonus for clearing fast, in a quieter
##   blue. Gold once met, grey once missed. Bosses dock straight away; a level's goal ([member heading]) is announced
## - GOAL (reach-exit and kill-target normal levels): names the goal and counts down its hard limit, if it has one
##   (running out loses the run). Gold once met, red if the turns ran out

enum Mode { CHALLENGE, TURN_GOAL, GOAL }

const STAR: Texture2D = preload("res://assets/ui/icons/levels/challenge.png")
const GOAL_ICON: Texture2D = preload("res://assets/ui/icons/star.png")
const GOLD: Color = Color(1.0, 0.82, 0.3)
const WARN: Color = Color(1.0, 0.6, 0.25)
const FAIL: Color = Color(1.0, 0.35, 0.3)
const GOAL: Color = Color(0.55, 0.8, 1.0)
const LEVEL_GOAL: Color = Color(0.6, 1.0, 0.85)
const MISSED: Color = Color(0.6, 0.6, 0.65)
## Where the banner settles: its top centre, in canvas pixels (just under the top bar)
const DOCK: Vector2 = Vector2(960, 76)

## True / false once the challenge or goal is decided, null until then
var won: Variant = null
var turn: TurnController
var limit: int = 0
var mode: Mode = Mode.CHALLENGE
## The level goal's name, the title while it's open ("" for challenges and boss turn goals)
var heading: String = ""

var _panel: PanelContainer
var _icon: TextureRect
var _title: Label
var _status: Label


func _ready() -> void:
	UITheme.watch(self)
	layer = 20
	visible = false
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.07, 0.1, 0.92)
	style.border_color = GOLD
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(12)
	style.content_margin_left = 18
	style.content_margin_right = 22
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_panel.add_child(row)
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(44, 44)
	row.add_child(_icon)
	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", 0)
	row.add_child(text)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 31)
	_title.modulate = GOLD
	text.add_child(_title)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 36)
	text.add_child(_status)


## Shows the banner for a level with [turn_limit] turns, announcing it in the centre first. Awaitable. Hidden when
## [turn_limit] is 0, except in GOAL mode (a goal with no limit). [tip] explains the goal; [goal_heading] and
## [goal_icon]: the level goal's name and symbol (a boss's turn goal has none and docks straight away).
func start(turn_controller: TurnController, turn_limit: int, banner_mode: Mode = Mode.CHALLENGE, tip: String = "",
		goal_heading: String = "", goal_icon: Texture2D = null) -> void:
	turn = turn_controller
	limit = turn_limit
	mode = banner_mode
	heading = goal_heading
	won = null
	visible = limit > 0 or mode == Mode.GOAL
	if not visible:
		return
	var accent := _accent()
	_icon.texture = goal_icon if goal_icon else (STAR if mode == Mode.CHALLENGE else GOAL_ICON)
	_icon.modulate = accent
	_title.text = _name()
	_title.modulate = accent
	_status.text = _opening_status()
	_status.modulate = Color.WHITE
	_panel.get_theme_stylebox("panel").border_color = accent
	var rows: Array[Dictionary] = [InfoPanel.row(_icon.texture, accent, tip if tip != "" else tr("TIP_CHALLENGE") % limit)]
	Tooltip.set_info(_panel, _name(), rows)
	await get_tree().process_frame
	if mode == Mode.TURN_GOAL and heading == "":
		_panel.scale = Vector2.ONE
		_panel.reset_size()
		_panel.position = DOCK - Vector2(_panel.size.x / 2.0, 0.0)
		_panel.modulate.a = 0.0
		await create_tween().tween_property(_panel, "modulate:a", 1.0, Anim.t(0.4)).finished
		return
	var viewport := _panel.get_viewport_rect().size
	_panel.pivot_offset = _panel.size / 2.0
	_panel.position = (viewport - _panel.size) / 2.0
	_panel.scale = Vector2.ONE * 0.3
	_panel.modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_panel, "scale", Vector2.ONE * 1.7, Anim.t(0.5)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "modulate:a", 1.0, Anim.t(0.25))
	await tween.finished
	await get_tree().create_timer(Anim.t(1.4)).timeout
	tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_panel, "scale", Vector2.ONE, Anim.t(0.5))
	tween.tween_property(_panel, "position", DOCK - Vector2(_panel.size.x / 2.0, 0.0), Anim.t(0.5))
	await tween.finished


func _process(_delta: float) -> void:
	if not visible or turn == null or _panel.scale != Vector2.ONE:
		return
	var current := maxi(turn.turn_number, 1)
	if mode == Mode.GOAL:
		_update_goal(current)
		return
	if won == null and turn.state == TurnController.State.LEVEL_CLEAR:
		won = current <= limit
	elif won == null and current > limit:
		won = false
	var turn_goal := mode == Mode.TURN_GOAL
	if won == true:
		_set_status(tr("BANNER_GOAL_MET" if turn_goal else "BANNER_COMPLETE"), tr("BANNER_CLEARED_ON_TURN") % [current, limit], GOLD)
	elif won == false and turn_goal:
		_set_status(tr("BANNER_GOAL_MISSED"), tr("BANNER_GOAL_PASSED") % limit, MISSED)
	elif won == false:
		_set_status(tr("BANNER_FAILED"), tr("BANNER_TURN_LIMIT_PASSED") % limit, FAIL)
	elif current == limit:
		_set_status(tr("BANNER_GOAL_LAST_TURN" if turn_goal else "BANNER_LAST_TURN"), tr("BANNER_TURN_OF") % [current, limit], WARN)
	elif turn_goal and heading != "":
		_set_status(_name(), tr("BANNER_BONUS_TURN_OF") % [current, limit], Color.WHITE)
	else:
		_set_status(_name(), tr("BANNER_TURN_OF_LEFT") % [current, limit, limit - current], Color.WHITE)


## GOAL mode: met once the level is clear, lost once the turns ran out; otherwise the turns left (if limited).
func _update_goal(current: int) -> void:
	if won == null and turn.state == TurnController.State.LEVEL_CLEAR:
		won = true
	elif won == null and turn.out_of_turns:
		won = false
	if won == true:
		var done: String = tr("BANNER_CLEARED_ON_TURN") % [current, limit] if limit > 0 else tr("BANNER_CLEARED_TURN") % current
		_set_status(tr("BANNER_LEVEL_GOAL_MET"), done, GOLD)
	elif won == false:
		_set_status(tr("BANNER_OUT_OF_TURNS"), tr("BANNER_TURN_LIMIT_RUN_LOST") % limit, FAIL)
	elif limit <= 0:
		_set_status(_name(), tr("BANNER_NO_LIMIT"), Color.WHITE)
	elif current == limit:
		_set_status(tr("BANNER_GOAL_HARD_LAST") % heading, tr("BANNER_TURN_OF") % [current, limit], WARN)
	else:
		_set_status(_name(), tr("BANNER_TURN_OF_LEFT") % [current, limit, limit - current], Color.WHITE)


func _set_status(title: String, status: String, color: Color) -> void:
	if _status.text == status and _title.text == title:
		return
	_title.text = title
	_status.text = status
	_status.modulate = color
	_title.modulate = color if color != Color.WHITE else _accent()
	_panel.get_theme_stylebox("panel").border_color = _title.modulate
	# Re-centre on the dock as the width changes
	_panel.reset_size()
	_panel.position = DOCK - Vector2(_panel.size.x / 2.0, 0.0)


## The banner's title while the challenge or goal is open.
func _name() -> String:
	if heading != "":
		return heading
	return tr("BANNER_TURN_GOAL" if mode == Mode.TURN_GOAL else "BANNER_CHALLENGE")


## The status line while the banner is announced.
func _opening_status() -> String:
	match mode:
		Mode.GOAL:
			return tr("BANNER_WITHIN_TURNS") % limit if limit > 0 else tr("BANNER_NO_LIMIT")
		Mode.TURN_GOAL:
			if heading != "":
				return tr("BANNER_BONUS_WITHIN") % limit
	return tr("BANNER_DEFEAT_WITHIN") % limit


func _accent() -> Color:
	match mode:
		Mode.TURN_GOAL:
			return GOAL
		Mode.GOAL:
			return LEVEL_GOAL
	return GOLD
