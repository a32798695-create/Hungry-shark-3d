extends Node
## Police boat brain (module 4): chases / circles the shark at a distance and
## has 2–3 officers who shoot hitscan bursts with tracers. Accuracy drops with
## distance, the shark's speed and especially its depth (no hits below ~4 m).

const CIRCLE_RADIUS_MIN := 15.0
const CIRCLE_RADIUS_MAX := 22.0
const SHOOT_RANGE := 50.0
const MAX_VISIBLE_DEPTH := 4.0

var boat: RigidBody3D = null
var officers: Array[Node3D] = []
var _guns: Array = []
var _rng := RandomNumberGenerator.new()
var _circle_angle: float = 0.0
var _circle_dir: float = 1.0
var _circle_radius: float = 18.0
var _sep_t: float = 0.0


func setup(b: RigidBody3D) -> void:
	boat = b
	_rng.randomize()
	_circle_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_circle_radius = _rng.randf_range(CIRCLE_RADIUS_MIN, CIRCLE_RADIUS_MAX)
	var spots: Array = (boat.get("info") as Dictionary).get("officer_spots", [])
	var count := 2 + (1 if GameState.wanted_level >= 3 or _rng.randf() < 0.35 else 0)
	for i in mini(count, spots.size()):
		var o: Node3D = boat.call("spawn_person", &"police", &"aim", spots[i], 0.0)
		officers.append(o)
		_guns.append({"burst": 0, "shot_t": 0.0, "cooldown": _rng.randf_range(1.0, 2.5)})


func on_boat_destroyed() -> void:
	officers.clear()
	_guns.clear()


func _physics_process(delta: float) -> void:
	if boat == null or boat.call("is_dead"):
		return
	var player: Node3D = boat.call("get_player_node")
	if boat.call("is_leaving"):
		return
	if player == null:
		boat.call("set_nav_target", boat.global_position + Vector3(0, 0, 30), 0.3)
		return
	_navigate(player, delta)
	_shoot(player, delta)


func _navigate(player: Node3D, delta: float) -> void:
	var pp := player.global_position
	var bp := boat.global_position
	var to := Vector3(pp.x - bp.x, 0.0, pp.z - bp.z)
	var dist := to.length()
	var target: Vector3
	var thr := 1.0
	if dist > 55.0:
		target = pp
		_circle_angle = atan2(bp.z - pp.z, bp.x - pp.x)
	else:
		var speed := 9.0
		_circle_angle += delta * _circle_dir * speed / _circle_radius
		target = pp + Vector3(cos(_circle_angle), 0.0, sin(_circle_angle)) * _circle_radius
		thr = 0.75 if dist < 35.0 else 1.0
	# Keep to navigable water: push the target seawards if it is too shallow.
	var tries := 0
	while WorldInfo.get_depth(target.x, target.z) < 3.5 and tries < 12:
		target.z += 6.0
		tries += 1
	target = WorldInfo.clamp_to_world(target)
	# Spread out from other police boats.
	_sep_t -= delta
	if _sep_t <= 0.0:
		_sep_t = 0.5
		for other in get_tree().get_nodes_in_group(&"police_boat"):
			if other != boat and other is Node3D and (other as Node3D).global_position.distance_to(bp) < 12.0:
				_circle_angle += _circle_dir * 0.35
	boat.call("set_nav_target", Vector3(target.x, 0.0, target.z), thr)


func _shoot(player: Node3D, delta: float) -> void:
	var level := GameState.wanted_level
	var can := _can_shoot(player)
	for i in officers.size():
		var o := officers[i]
		if not is_instance_valid(o) or o.get_parent() != boat:
			continue
		_aim_officer(o, player.global_position)
		var g: Dictionary = _guns[i]
		g["cooldown"] = float(g["cooldown"]) - delta
		if int(g["burst"]) > 0:
			g["shot_t"] = float(g["shot_t"]) - delta
			if float(g["shot_t"]) <= 0.0:
				if can:
					_fire(o, player, level)
				g["burst"] = int(g["burst"]) - 1
				g["shot_t"] = _rng.randf_range(0.1, 0.16)
		elif float(g["cooldown"]) <= 0.0 and can:
			g["burst"] = _rng.randi_range(3, 5) + level / 2
			g["shot_t"] = _rng.randf_range(0.0, 0.25)
			g["cooldown"] = maxf(_rng.randf_range(1.5, 2.8) - float(level) * 0.15, 0.8)


func _can_shoot(player: Node3D) -> bool:
	if player.has_method("is_dead") and player.call("is_dead"):
		return false
	var pp := player.global_position
	if boat.global_position.distance_to(pp) > SHOOT_RANGE:
		return false
	if WorldInfo.get_water_height(pp.x, pp.z) - pp.y > MAX_VISIBLE_DEPTH:
		return false
	return boat.global_transform.basis.y.normalized().dot(Vector3.UP) > 0.7


func _aim_officer(o: Node3D, target: Vector3) -> void:
	var local := boat.global_transform.affine_inverse() * target
	var dir := local - o.position
	dir.y = 0.0
	if dir.length() < 0.1:
		return
	o.rotation.y = atan2(-dir.x, -dir.z)


func _fire(o: Node3D, player: Node3D, level: int) -> void:
	var muzzle := o.global_transform * Vector3(0.2, 1.32, -0.5)
	var pp := player.global_position + Vector3(0, 0.25, 0)
	var wy := WorldInfo.get_water_height(pp.x, pp.z)
	var depth := maxf(0.0, wy - pp.y)
	var vis := 1.0 - clampf((depth - 0.3) / (MAX_VISIBLE_DEPTH - 0.3), 0.0, 1.0)
	var dist := muzzle.distance_to(pp)
	var speed := 0.0
	if "velocity" in player:
		speed = (player.get("velocity") as Vector3).length()
	var p_hit := 0.6 * vis * clampf(1.25 - dist / 55.0, 0.2, 1.0) * clampf(1.15 - speed / 22.0, 0.4, 1.0) * (0.85 + 0.06 * float(level))
	var end: Vector3
	var hit := _rng.randf() < p_hit
	if hit:
		end = pp + Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(-0.2, 0.3), _rng.randf_range(-0.4, 0.4))
		if player.has_method("apply_damage"):
			player.call("apply_damage", 3.5 + 0.9 * float(level), boat, end)
		Sfx.play(&"bullet_hit", end, -3.0)
		if depth > 0.2:
			FX.bubbles(end, 0.35)
		else:
			FX.blood(end, 0.25)
	else:
		var off := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
		off = off.normalized() * _rng.randf_range(1.2, 4.0) if off.length() > 0.01 else Vector3(2, 0, 0)
		end = pp + off
		if WorldInfo.is_land(end.x, end.z):
			end.y = WorldInfo.get_terrain_height(end.x, end.z)
			FX.bullet_impact(end, false)
		else:
			end.y = WorldInfo.get_water_height(end.x, end.z)
			FX.bullet_impact(end, true)
			Sfx.play(&"bullet_water", end, -4.0)
	FX.tracer(muzzle, end)
	Sfx.play(&"gunshot", muzzle, -2.0, _rng.randf_range(0.92, 1.08))
	EventBus.police_shot.emit(muzzle, end, hit)
