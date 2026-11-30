extends Camera3D
## Third-person chase camera for the player shark.
## Never writes h_offset / v_offset (reserved for FX camera shake).

@export var distance: float = 7.2
@export var height: float = 2.1
@export var look_ahead: float = 4.5
@export var follow_sharpness: float = 4.5
@export var base_fov: float = 68.0

var target: Node3D
var _look_point := Vector3.ZERO
var _flat_dir := Vector3(0, 0, 1)
var _initialized := false
var _orbit := 0.0
var _side := 0.0


func _ready() -> void:
	near = 0.08
	fov = base_fov
	_apply_quality()
	EventBus.quality_changed.connect(func(_l: int) -> void: _apply_quality())
	current = true


func set_target(t: Node3D) -> void:
	target = t
	_initialized = false
	if is_inside_tree():
		_snap()


func on_game_ready(_ctx: Dictionary) -> void:
	_snap()


func _apply_quality() -> void:
	far = float(GameSettings.get_q("view_distance", 300.0))


func _target_forward() -> Vector3:
	if target.has_method("get_forward"):
		return target.call("get_forward")
	return -target.global_transform.basis.z


func _snap() -> void:
	if not is_instance_valid(target):
		return
	var fwd := _target_forward()
	var flat := Vector3(fwd.x, 0.0, fwd.z)
	if flat.length() > 0.05:
		_flat_dir = flat.normalized()
	global_position = target.global_position - _flat_dir * distance + Vector3.UP * height
	_look_point = target.global_position + fwd * look_ahead
	_safe_look_at(_look_point)
	_initialized = true


func _physics_process(delta: float) -> void:
	if not is_instance_valid(target):
		return
	if not _initialized:
		_snap()
	var tp := target.global_position
	var fwd := _target_forward()
	var flat := Vector3(fwd.x, 0.0, fwd.z)
	if flat.length() > 0.08:
		_flat_dir = _flat_dir.slerp(flat.normalized(), clampf(delta * 3.0, 0.0, 1.0)).normalized()

	var speed_ratio := 1.0
	if target.has_method("get_speed_ratio"):
		speed_ratio = target.call("get_speed_ratio")
	var dead: bool = target.has_method("is_dead") and target.call("is_dead")
	var on_land: bool = target.has_method("is_on_land") and target.call("is_on_land")
	var airborne: bool = target.has_method("is_airborne") and target.call("is_airborne")

	var dist := distance * (1.0 + clampf(speed_ratio - 1.0, 0.0, 1.0) * 0.18)
	var h := height
	var pitch_follow := clampf(fwd.y, -0.8, 0.8) * 0.5
	if on_land:
		dist *= 1.15
		h *= 1.6
		pitch_follow = 0.0
	if airborne:
		dist *= 1.1
		pitch_follow *= 0.4
	var back := (_flat_dir * cos(pitch_follow * 1.1) + Vector3.UP * sin(pitch_follow * 1.1)).normalized()
	var desired := tp - back * dist + Vector3.UP * h
	if dead:
		_orbit += delta * 0.35
		var orb := Vector3(sin(_orbit), 0.0, cos(_orbit))
		desired = tp + orb * distance * 1.1 + Vector3.UP * height * 1.4

	var k := clampf(1.0 - exp(-follow_sharpness * delta), 0.0, 1.0)
	var pos := global_position.lerp(desired, k)

	# Never below the terrain.
	var ground := WorldInfo.get_terrain_height(pos.x, pos.z) + 0.7
	if pos.y < ground:
		pos.y = ground
	# Avoid sitting exactly in the water surface: pass through it quickly.
	var water_y := WorldInfo.get_water_height(pos.x, pos.z)
	var target_under := tp.y < WorldInfo.get_water_height(tp.x, tp.z)
	var band := 0.45
	if absf(pos.y - water_y) < band:
		var want_under := target_under and not airborne
		pos.y = water_y - band if want_under else water_y + band
	# v1.1: never inside cave rock — pull in along the shark→camera line.
	pos = _avoid_solids(tp + Vector3.UP * 0.3, pos)
	# Keep within world bounds.
	pos = WorldInfo.clamp_to_world(pos)
	global_position = pos

	var look_target := tp + fwd * look_ahead + Vector3.UP * 0.4
	if dead or on_land:
		look_target = tp + Vector3.UP * 0.3
	_look_point = _look_point.lerp(look_target, clampf(delta * 6.0, 0.0, 1.0))
	_safe_look_at(_look_point)

	# FOV kick on boost / frenzy.
	var want_fov := base_fov
	if target.has_method("is_boosting") and target.call("is_boosting"):
		want_fov += 9.0
	if target.has_method("is_frenzy") and target.call("is_frenzy"):
		want_fov += 5.0
	fov = lerpf(fov, want_fov, clampf(delta * 3.0, 0.0, 1.0))


## Returns the farthest point from `from` towards `to` that keeps SOLID_CLEARANCE metres
## away from registered solids (caves). Free when both ends are far from every solid.
func _avoid_solids(from: Vector3, to: Vector3) -> Vector3:
	const SOLID_CLEARANCE := 0.8
	const STEPS := 10
	if is_inf(WorldInfo.get_solid_distance(to)) and is_inf(WorldInfo.get_solid_distance(from)):
		return to
	var safe := from
	for i in range(1, STEPS + 1):
		var p := from.lerp(to, float(i) / float(STEPS))
		if WorldInfo.get_solid_distance(p) < SOLID_CLEARANCE:
			break
		safe = p
	return safe


func _safe_look_at(p: Vector3) -> void:
	var dir := p - global_position
	if dir.length() < 0.01:
		return
	var up := Vector3.UP
	if absf(dir.normalized().dot(up)) > 0.98:
		up = Vector3.FORWARD
	look_at(p, up)
