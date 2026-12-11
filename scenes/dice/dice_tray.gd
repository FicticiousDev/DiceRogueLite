class_name DiceTray
extends Node3D

## Rolls dice in a tray that floats between the board camera and the board, in the same 3D world.
## Sequence: board dims, tray slides in, dice drop straight down into it from above the top of the screen (inside a
## tall invisible tube so none escape), settle, fly over the front rim to a grouped row along the bottom of the
## screen showing their results, and the tray slides out. Dice stay in the row until the next roll or clear().
## Party members' own dice ([member sides]) sit at their end of the row - the first member's on the left, the
## second's on the right - set apart by a double gap.
## With the quick dice setting the tray, dim and physics are skipped and the dice land straight in the row.
## The tray is authored in "tray units" (10 x 7 felt) and scaled so it always fills the same part of the screen.
## Dice and tray are on render layer 2 with their own light.

signal roll_finished(results: Array[DieResult])

const DIE_SCENE: PackedScene = preload("res://scenes/dice/die_3d.tscn")
## Distance (tray units) the tray layout was designed to be viewed from; sets world scale = tray_distance / this
const DESIGN_VIEW_DISTANCE: float = 16.7

## Distance from the camera to the tray centre, in world units. Shrunk for cameras close to the board.
@export var tray_distance: float = 8.0
## Screen point (fractions) the tray centre sits under
@export var tray_screen_point: Vector2 = Vector2(0.5, 0.42)
@export var settle_timeout: float = 4.0
## Row position as a fraction of screen height
@export var row_screen_y: float = 0.91
## Screen x (0-1) of the row centre
@export var row_screen_x: float = 0.5
@export var row_spacing_px: float = 78.0
## Room kept clear at each end of the row (the ability and turn order buttons); a row wider than the rest closes up to fit
@export var row_side_margin_px: float = 340.0
@export var group_gap_px: float = 39.0
## Distance from the camera to the row (tray units); sets how big row dice look
@export var row_depth: float = 15.0
## Where the tray waits off screen (beyond the top edge), relative to its home (tray units)
@export var tray_offscreen_offset: Vector3 = Vector3(0, 0, -18)
## Height (tray units, above the tray floor) dice rise to on the way to the row, so they clear the front rim
@export var row_lift_height: float = 5.5
## Vertical gap (tray units) between dropped dice so they don't start overlapping
@export var drop_spacing: float = 1.4
@export var dim_alpha: float = 0.45
## Die side length (tray units), in the tray and in the row
@export var die_size: float = 0.7

@onready var tray: Node3D = %Tray
@onready var dice_root: Node3D = %Dice
@onready var dim: MeshInstance3D = %Dim

var camera: Camera3D
var dice: Array[Die3D] = []
## Pool index -> end of the row a die belongs at: 0 left, 1 right, -1 (or missing) with the shared dice in the middle.
## Set before each roll
var sides: Dictionary[int, int] = {}
var rolling: bool = false
## Row order from the last roll, kept so the row can be re-laid out in place
var _row_order: Array[DieResult] = []
## World units per tray unit for the current roll
var _scale: float = 1.0
var _tray_home: Transform3D
var _tray_yaw: float
var _dim_material: StandardMaterial3D


func _ready() -> void:
	tray.visible = false
	_dim_material = dim.material_override
	_dim_material.albedo_color.a = 0.0
	dim.visible = false


## Rolls [types] using [design] and returns one result per die, in pool order. Awaitable.
func roll(types: Array[DieType], design: DieDesign) -> Array[DieResult]:
	rolling = true
	await clear()
	_place()
	if SaveManager.settings_data.fast_dice:
		var quick := await _roll_quick(types, design)
		rolling = false
		roll_finished.emit(quick)
		return quick

	_fade_dim(dim_alpha)
	await _slide_tray(true)

	for i in types.size():
		var die: Die3D = DIE_SCENE.instantiate()
		die.setup(i, types[i], design, _scale * die_size)
		# Positioned before entering the tree so it never appears in the tray first
		die.position = _drop_position(i)
		die.basis = Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU))
		die.angular_velocity = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(8.0, 16.0)
		dice_root.add_child(die)
		dice.append(die)

	await _settle(dice)

	var results: Array[DieResult] = []
	for die in dice:
		results.append(DieResult.new(die.index, die.die_type, die.top_face()))

	await _arrange_row(results)
	_fade_dim(0.0)
	await _slide_tray(false)
	rolling = false
	roll_finished.emit(results)
	return results


## Rolls the dice at [indices] (pool indices) again and returns their new results, in the same order. The rest of the
## row stays put (and can't be knocked by the falling dice); the row then closes up in order around the new faces.
## Awaitable.
func reroll(indices: Array[int]) -> Array[DieResult]:
	rolling = true
	var rolled: Array[Die3D] = []
	for index in indices:
		var die := get_die(index)
		if die:
			rolled.append(die)
	var shrink := create_tween().set_parallel(true)
	for die in rolled:
		shrink.tween_property(die.visual, "scale", Vector3.ONE * 0.01, Anim.t(0.2)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await shrink.finished
	# Drop any lift from being picked
	for die in rolled:
		die.visual.position = Vector3.ZERO

	var fresh: Array[DieResult] = []
	var last: Tween
	if SaveManager.settings_data.fast_dice:
		for die in rolled:
			fresh.append(DieResult.new(die.index, die.die_type, randi() % 6))
		_replace_in_row(fresh)
		var targets := _row_targets()
		for i in _row_order.size():
			var die := get_die(_row_order[i].index)
			if rolled.has(die):
				last = _land_in_row(die, targets[i], i * 0.04)
			else:
				_slide_to(die, targets[i])
		if last:
			await last.finished
		rolling = false
		return fresh

	_place()
	_fade_dim(dim_alpha)
	await _slide_tray(true)
	for die in dice:
		if not rolled.has(die):
			die.collision.disabled = true
	for k in rolled.size():
		var die := rolled[k]
		die.visual.scale = Vector3.ONE * die.size
		# Moved while still frozen, then let go
		die.global_transform = Transform3D(Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU)), _drop_position(k))
		die.freeze = false
		die.linear_velocity = Vector3.ZERO
		die.angular_velocity = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(8.0, 16.0)
	await _settle(rolled)
	for die in rolled:
		fresh.append(DieResult.new(die.index, die.die_type, die.top_face()))
	_replace_in_row(fresh)
	var row_targets := _row_targets()
	for i in _row_order.size():
		var die := get_die(_row_order[i].index)
		if rolled.has(die):
			last = _fly_to(die, row_targets[i].origin, row_targets[i].basis, i * 0.05)
		else:
			_slide_to(die, row_targets[i])
	if last:
		await last.finished
	for die in dice:
		die.collision.disabled = false
	_fade_dim(0.0)
	await _slide_tray(false)
	rolling = false
	return fresh


## Removes the dice currently shown. Awaitable.
func clear() -> void:
	if dice.is_empty():
		return
	var tween := create_tween().set_parallel(true)
	for die in dice:
		tween.tween_property(die.visual, "scale", Vector3.ONE * 0.01, Anim.t(0.2)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await tween.finished
	for die in dice:
		die.queue_free()
	dice.clear()


## Removes the given dice (pool indices) from the row and closes up the gaps. Awaitable.
func discard(indices: Array[int]) -> void:
	var removed: Array[Die3D] = []
	for die in dice:
		if indices.has(die.index):
			removed.append(die)
	if removed.is_empty():
		return
	var tween := create_tween().set_parallel(true)
	for die in removed:
		dice.erase(die)
		tween.tween_property(die.visual, "scale", Vector3.ONE * 0.01, Anim.t(0.2)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await tween.finished
	for die in removed:
		die.queue_free()
	_row_order = _row_order.filter(func(r: DieResult): return not indices.has(r.index))
	refresh_row()


## Pool index of the die under a screen position, or -1.
func get_die_at(screen_position: Vector2) -> int:
	var best := -1
	var best_distance := row_spacing_px * 0.45
	for die in dice:
		# The visual, not the body, so lifted (selected/hovered) dice are picked where they're drawn
		var distance := camera.unproject_position(die.visual.global_position).distance_to(screen_position)
		if distance < best_distance:
			best = die.index
			best_distance = distance
	return best


func get_die(pool_index: int) -> Die3D:
	for die in dice:
		if die.index == pool_index:
			return die
	return null


# ===========================================================================================================================================
# Placement
# ===========================================================================================================================================


## Positions the tray, level and facing the same way as the camera, under [tray_screen_point], and the dim card
## between the tray and the board.
func _place() -> void:
	var screen := get_viewport().get_visible_rect().size
	var board_distance := camera.global_position.y
	var distance := minf(tray_distance, board_distance * 0.45)
	_scale = distance / DESIGN_VIEW_DISTANCE
	var centre := camera.project_position(screen * tray_screen_point, distance)
	var forward := -camera.global_basis.z
	_tray_yaw = atan2(-forward.x, -forward.z)
	_tray_home = Transform3D(Basis(Vector3.UP, _tray_yaw).scaled(Vector3.ONE * _scale), centre)

	# Dim card: behind the tray, in front of the board, covering the screen
	var dim_distance := distance * 1.45
	var height := 2.0 * dim_distance * tan(deg_to_rad(camera.fov) / 2.0)
	dim.mesh.size = Vector2(height * screen.x / screen.y, height) * 1.2
	dim.global_transform = Transform3D(camera.global_basis, camera.global_position - camera.global_basis.z * dim_distance)


## Tray-unit position over the tray home, in world space.
func _tray_point(local: Vector3) -> Vector3:
	return _tray_home * local


# ===========================================================================================================================================
# Rolling
# ===========================================================================================================================================


## Random spot over the tray, just above the top edge of the screen. Later dice start higher so they don't overlap.
func _drop_position(order: int) -> Vector3:
	var spot := _tray_point(Vector3(randf_range(-3.5, 3.5), 0.0, randf_range(-2.5, 2.5)))
	var step := 0.25 * _scale
	# Raise until the die is fully off the top of the screen (or behind the camera)
	while not camera.is_position_behind(spot) and camera.unproject_position(spot).y > -row_spacing_px and spot.y < camera.global_position.y + 10.0:
		spot.y += step
	return spot + Vector3.UP * order * drop_spacing * _scale


## Waits for [rolled] to stop. Tilted dice (resting on a wall or another die) get nudged, then snapped flat.
func _settle(rolled: Array[Die3D]) -> void:
	var elapsed := 0.0
	var still_for := 0.0
	var nudges := 0
	while elapsed < settle_timeout:
		await get_tree().physics_frame
		var step := get_physics_process_delta_time()
		elapsed += step
		still_for = still_for + step if _all_still(rolled) else 0.0
		if still_for < 0.25:
			continue
		var tilted := rolled.filter(func(d: Die3D): return not d.is_flat())
		if tilted.is_empty() or nudges >= 2:
			break
		nudges += 1
		still_for = 0.0
		for die: Die3D in tilted:
			# Scaled by mass so heavy finishes get the same nudge
			die.apply_central_impulse(Vector3(randf_range(-1, 1), 3.0, randf_range(-1, 1)) * _scale * die.mass)
			die.apply_torque_impulse(Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 2.0 * _scale * die.mass)
	for die in rolled:
		die.freeze = true
		if not die.is_flat():
			die.snap_flat()


func _all_still(rolled: Array[Die3D]) -> bool:
	for die in rolled:
		if die.linear_velocity.length() > 0.05 * _scale or die.angular_velocity.length() > 0.05:
			return false
	return true


## Quick dice setting: no tray, no dim, no physics. Each die picks a random face and lands straight in its row slot.
func _roll_quick(types: Array[DieType], design: DieDesign) -> Array[DieResult]:
	var results: Array[DieResult] = []
	for i in types.size():
		var die: Die3D = DIE_SCENE.instantiate()
		die.setup(i, types[i], design, _scale * die_size)
		die.freeze = true
		die.visible = false
		dice_root.add_child(die)
		dice.append(die)
		results.append(DieResult.new(i, types[i], randi() % 6))

	_sort_row(results)
	var targets := _row_targets()
	var last: Tween
	for i in _row_order.size():
		last = _land_in_row(get_die(_row_order[i].index), targets[i], i * 0.04)
	if last:
		await last.finished
	return results


## Drops [die] a short way onto its row slot, growing in as it falls, with the same squash landing as a flown die.
func _land_in_row(die: Die3D, target: Transform3D, delay: float) -> Tween:
	var size := Vector3.ONE * die.size
	var start := target.origin + camera.global_basis.y * _scale * 1.2
	die.global_transform = Transform3D(target.basis, start)
	die.visual.scale = Vector3.ONE * 0.01
	var tween := create_tween()
	tween.tween_interval(Anim.t(delay))
	tween.tween_callback(func(): die.visible = true)
	tween.tween_property(die, "position", target.origin, Anim.t(0.18)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(die.visual, "scale", size, Anim.t(0.12)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(die.visual, "scale", size * Vector3(1.15, 0.85, 1.15), Anim.t(0.06))
	tween.tween_property(die.visual, "scale", size, Anim.t(0.3)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	return tween


# ===========================================================================================================================================
# Row
# ===========================================================================================================================================


## Flies each die to its slot in the row, turning its result face to the camera. Grouped attack, defence,
## move, other; within a group, higher totals first.
func _arrange_row(results: Array[DieResult]) -> void:
	_sort_row(results)
	var targets := _row_targets()
	var last: Tween
	for i in _row_order.size():
		var die := get_die(_row_order[i].index)
		last = _fly_to(die, targets[i].origin, targets[i].basis, i * 0.05)
	if last:
		await last.finished


## Sets [_row_order] from [results]: the first member's own dice, then the shared ones grouped attack, defence, move,
## other, then the second member's; within a group, higher totals first.
func _sort_row(results: Array[DieResult]) -> void:
	_row_order = results.duplicate()
	_row_order.sort_custom(func(a: DieResult, b: DieResult):
		if _section(a) != _section(b):
			return _section(a) < _section(b)
		if a.category() != b.category():
			return a.category() < b.category()
		if a.value() != b.value():
			return a.value() > b.value()
		return a.index < b.index)


## Slides the row dice to their slots again, e.g. after the layout or camera changed.
func refresh_row() -> void:
	if rolling or dice.is_empty():
		return
	var targets := _row_targets()
	for i in _row_order.size():
		var die := get_die(_row_order[i].index)
		if die:
			_slide_to(die, targets[i])


func _slide_to(die: Die3D, target: Transform3D) -> void:
	var tween := create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_property(die, "position", target.origin, Anim.t(0.35))
	tween.tween_property(die, "quaternion", target.basis.get_rotation_quaternion(), Anim.t(0.35))


## Swaps [fresh] (re-rolled results) into the row order by pool index and re-sorts it.
func _replace_in_row(fresh: Array[DieResult]) -> void:
	for result in fresh:
		for i in _row_order.size():
			if _row_order[i].index == result.index:
				_row_order[i] = result
	_sort_row(_row_order)


## Where [result] goes in the row: 0 the first member's end, 1 the shared middle, 2 the second member's end.
func _section(result: DieResult) -> int:
	var side: int = sides.get(result.index, -1)
	return 1 if side < 0 else (0 if side == 0 else 2)


## World transform of each row slot, in [_row_order], with a gap between groups and twice that around members' own dice.
func _row_targets() -> Array[Transform3D]:
	var xs: Array[float] = []
	var x := 0.0
	for i in _row_order.size():
		if i > 0:
			x += row_spacing_px
			if _section(_row_order[i]) != _section(_row_order[i - 1]):
				x += group_gap_px * 2.0
			elif _row_order[i].category() != _row_order[i - 1].category():
				x += group_gap_px
		xs.append(x)
	var screen := get_viewport().get_visible_rect().size
	var fit := 1.0
	if xs.back() > 0.0:
		fit = minf(1.0, (screen.x - 2.0 * row_side_margin_px) / xs.back())
	var offset: float = screen.x * row_screen_x - xs.back() * fit / 2.0
	var targets: Array[Transform3D] = []
	for i in _row_order.size():
		var target := camera.project_position(Vector2(offset + xs[i] * fit, screen.y * row_screen_y), row_depth * _scale)
		targets.append(Transform3D(Die3D.basis_facing(_row_order[i].face_index, _facing_camera(target)), target))
	return targets


## Basis whose +Z points from [point] at the camera, upright relative to the screen. Perspective would show
## the sides of dice away from the centre if they only matched the camera's rotation.
func _facing_camera(point: Vector3) -> Basis:
	var z := (camera.global_position - point).normalized()
	var x := camera.global_basis.y.cross(z).normalized()
	return Basis(x, z.cross(x), z)


func _fly_to(die: Die3D, target: Vector3, target_basis: Basis, delay: float) -> Tween:
	die.freeze = true
	var from := die.position
	# Rise straight up out of the tray, cross over the rim, drop straight onto the slot
	var height := _tray_home.origin.y + row_lift_height * _scale
	var control_1 := Vector3(from.x, height, from.z)
	var control_2 := Vector3(target.x, height, target.z)
	var from_rotation := die.quaternion
	var to_rotation := target_basis.get_rotation_quaternion()
	var size := Vector3.ONE * die.size
	var tween := create_tween()
	tween.tween_interval(Anim.t(delay))
	tween.tween_method(func(t: float):
		die.position = from.bezier_interpolate(control_1, control_2, target, t)
		die.quaternion = from_rotation.slerp(to_rotation, t), 0.0, 1.0, Anim.t(0.5)).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	# Punchy landing in the row
	tween.tween_property(die.visual, "scale", size * Vector3(1.15, 0.85, 1.15), Anim.t(0.06))
	tween.tween_property(die.visual, "scale", size, Anim.t(0.3)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	return tween


# ===========================================================================================================================================
# Tray
# ===========================================================================================================================================


func _slide_tray(show: bool) -> void:
	var away := Transform3D(_tray_home.basis, _tray_point(tray_offscreen_offset))
	var tween := create_tween()
	if show:
		tray.visible = true
		tray.global_transform = away
		tween.tween_property(tray, "global_transform", _tray_home, Anim.t(0.45)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		tween.tween_property(tray, "global_transform", away, Anim.t(0.3)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await tween.finished
	tray.visible = show


func _fade_dim(alpha: float) -> void:
	dim.visible = true
	var tween := create_tween()
	tween.tween_property(_dim_material, "albedo_color:a", alpha, Anim.t(0.25))
	if is_zero_approx(alpha):
		tween.tween_callback(func(): dim.visible = false)
