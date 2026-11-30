extends Node3D
## Boat traffic + police dispatch (module 4). Root of res://boats/boat_manager.tscn.
## Keeps 3–6 civilian boats cruising around the player (respawning sunk / far
## ones out of view) and spawns police boats according to the wanted level
## (1 boat per level, max 4); extra police leave when the heat drops.
## v1.1: 1–3 fishing boats in the coastal / mid zones (shallows + reef) and at most
## one research vessel in the deep zone; budgets scale with creature_density.

const BOAT_SCENE := preload("res://boats/boat.tscn")
const WantedSystem := preload("res://boats/scripts/wanted_system.gd")
const CIVILIAN_TYPES := [&"rowboat", &"speedboat", &"speedboat", &"yacht"]
const MAX_POLICE := 4
## v1.1 work vessels: shore-distance bands (m) they are spawned in.
const FISHING_BAND := Vector2(30.0, 160.0)
const RESEARCH_BAND := Vector2(WorldInfo.ZONE_REEF_END + 30.0, WorldInfo.ZONE_REEF_END + 170.0)

@export var auto_spawn: bool = true

var wanted: Node
var civilian_target: int = 5
var fishing_target: int = 2
var research_target: int = 1
var _civilians: Array[RigidBody3D] = []
var _fishing: Array[RigidBody3D] = []
var _research: Array[RigidBody3D] = []
var _police: Array[RigidBody3D] = []
var _player: Node3D = null
var _maint_t: float = 0.5
var _police_cd: float = 3.0
var _initial_done: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"boat_manager")
	wanted = WantedSystem.new()
	wanted.name = "WantedSystem"
	add_child(wanted)
	_update_budgets()
	EventBus.quality_changed.connect(func(_l: int) -> void: _update_budgets())


func _update_budgets() -> void:
	var dens := float(GameSettings.get_q("creature_density", 1.0))
	civilian_target = clampi(roundi(3.0 + (dens - 0.5) / 0.75 * 3.0), 3, 6)
	fishing_target = clampi(roundi(dens * 2.0), 1, 3)
	research_target = 1 if dens >= 0.5 else 0


func on_game_ready(ctx: Dictionary) -> void:
	_player = ctx.get("player") as Node3D


func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player") as Node3D
	if not auto_spawn or _player == null:
		return
	if not _initial_done:
		_initial_done = true
		_spawn_initial()
	_maint_t -= delta
	if _maint_t <= 0.0:
		_maint_t = 1.0
		_maintain_civilians()
		_maintain_work_boats()
	_maintain_police(delta)


# ------------------------------------------------------------------ spawning

func spawn_boat(type: StringName, pos: Vector3, yaw: float, anchored: bool = false) -> RigidBody3D:
	var b := BOAT_SCENE.instantiate() as RigidBody3D
	b.set("boat_type", type)
	b.set("anchored", anchored)
	var y := WorldInfo.get_water_height(pos.x, pos.z)
	b.transform = global_transform.affine_inverse() * Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, y, pos.z))
	add_child(b)
	return b


func _spawn_initial() -> void:
	var pp := _player.global_position
	var cam := get_viewport().get_camera_3d()
	var fwd := Vector3(0, 0, 1)
	if cam:
		fwd = -cam.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3(0, 0, 1)
	# Something to look at right away: an anchored rowboat and a cruising speedboat ahead.
	var p1 := _find_spot_near(pp + fwd * 32.0, 14.0, 3.5)
	if p1 != Vector3.INF:
		_civilians.append(spawn_boat(&"rowboat", p1, _rng.randf() * TAU, true))
	var p2 := _find_spot_near(pp + fwd * 65.0 + fwd.cross(Vector3.UP) * 20.0, 20.0, 4.5)
	if p2 != Vector3.INF:
		_civilians.append(spawn_boat(&"speedboat", p2, _rng.randf() * TAU))
	while _civilians.size() < civilian_target:
		if not _spawn_civilian(false):
			break
	# a fishing boat in sight early on
	var pf := _find_spot_band(pp + fwd * 55.0, 0.0, 45.0, 6.0, FISHING_BAND, false)
	if pf != Vector3.INF:
		_fishing.append(spawn_boat(&"fishing", pf, _rng.randf() * TAU, true))


func _spawn_civilian(out_of_view: bool) -> bool:
	var type: StringName = CIVILIAN_TYPES[_rng.randi() % CIVILIAN_TYPES.size()]
	var min_depth := 3.8 if type == &"rowboat" else 5.0
	var p := _find_spot(_player.global_position, 60.0, 190.0, min_depth, out_of_view)
	if p == Vector3.INF:
		return false
	_civilians.append(spawn_boat(type, p, _rng.randf() * TAU, type != &"speedboat" and _rng.randf() < 0.3))
	return true


func _maintain_civilians() -> void:
	_civilians.assign(_civilians.filter(func(b: Variant) -> bool: return is_instance_valid(b) and not (b as Node).is_queued_for_deletion()))
	var pp := _player.global_position
	var cam := get_viewport().get_camera_3d()
	for b: RigidBody3D in _civilians.duplicate():
		if b.call("is_dead"):
			continue
		var far: bool = b.global_position.distance_to(pp) > 290.0
		if far and (cam == null or not cam.is_position_in_frustum(b.global_position)):
			_civilians.erase(b)
			b.queue_free()
	var alive := 0
	for b in _civilians:
		if not b.call("is_dead"):
			alive += 1
	if alive < civilian_target:
		_spawn_civilian(true)


func _maintain_work_boats() -> void:
	_fishing.assign(_fishing.filter(func(b: Variant) -> bool: return is_instance_valid(b) and not (b as Node).is_queued_for_deletion()))
	_research.assign(_research.filter(func(b: Variant) -> bool: return is_instance_valid(b) and not (b as Node).is_queued_for_deletion()))
	var pp := _player.global_position
	var cam := get_viewport().get_camera_3d()
	for list: Array[RigidBody3D] in [_fishing, _research]:
		for b: RigidBody3D in list.duplicate():
			if b.call("is_dead"):
				continue
			var far: bool = b.global_position.distance_to(pp) > (300.0 if b.get("boat_type") == &"fishing" else 360.0)
			if far and (cam == null or not cam.is_position_in_frustum(b.global_position)):
				list.erase(b)
				b.queue_free()
	var alive_f := 0
	for b in _fishing:
		if not b.call("is_dead"):
			alive_f += 1
	if alive_f < fishing_target:
		var p := _find_spot_band(pp, 70.0, 200.0, 6.0, FISHING_BAND, true)
		if p != Vector3.INF:
			_fishing.append(spawn_boat(&"fishing", p, _rng.randf() * TAU, true))
	var alive_r := 0
	for b in _research:
		if not b.call("is_dead"):
			alive_r += 1
	# at most one research vessel, only while the player is out towards the deep zone
	var d := WorldInfo.get_shore_distance(pp.x, pp.z)
	if alive_r < mini(research_target, 1) and _research.is_empty() and d > WorldInfo.ZONE_SHALLOWS_END + 40.0:
		var pr := _find_spot_band(pp, 90.0, 230.0, 30.0, RESEARCH_BAND, true, 40.0)
		if pr != Vector3.INF:
			_research.append(spawn_boat(&"research", pr, _rng.randf() * TAU))


func _maintain_police(delta: float) -> void:
	_police.assign(_police.filter(func(b: Variant) -> bool: return is_instance_valid(b) and not (b as Node).is_queued_for_deletion()))
	var pp := _player.global_position
	var active: Array[RigidBody3D] = []
	for b in _police:
		if b.call("is_dead"):
			continue
		if b.call("is_leaving"):
			if b.global_position.distance_to(pp) > 150.0:
				b.queue_free()
			continue
		if b.global_position.distance_to(pp) > 330.0:
			b.queue_free()
			continue
		active.append(b)
	var desired := mini(GameState.wanted_level, MAX_POLICE)
	_police_cd -= delta
	if active.size() < desired and _police_cd <= 0.0:
		_police_cd = 6.0
		var p := _find_spot(pp, 85.0, 135.0, 5.0, true)
		if p != Vector3.INF:
			var yaw := atan2(-(pp.x - p.x), -(pp.z - p.z))
			var b := spawn_boat(&"police", p, yaw)
			_police.append(b)
			if active.is_empty():
				EventBus.show_message.emit("ПОЛИЦИЯ!", Color(0.35, 0.6, 1.0), 2.2)
	elif active.size() > desired:
		active.sort_custom(func(a: RigidBody3D, b: RigidBody3D) -> bool:
			return a.global_position.distance_squared_to(pp) > b.global_position.distance_squared_to(pp))
		active[0].call("set_leaving", true)


# ------------------------------------------------------------------ placement

## Random navigable water spot at a distance band from `center`; Vector3.INF if none.
func _find_spot(center: Vector3, rmin: float, rmax: float, min_depth: float, avoid_view: bool) -> Vector3:
	var cam := get_viewport().get_camera_3d()
	for attempt in 30:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(rmin, rmax)
		var p := center + Vector3(cos(a), 0.0, sin(a)) * r
		if not _spot_ok(p, min_depth):
			continue
		p.y = 0.0
		if avoid_view and cam and attempt < 22 and cam.is_position_in_frustum(p):
			continue
		return p
	return Vector3.INF


func _find_spot_near(center: Vector3, radius: float, min_depth: float) -> Vector3:
	for attempt in 20:
		var a := _rng.randf() * TAU
		var p := center + Vector3(cos(a), 0.0, sin(a)) * _rng.randf() * radius
		if _spot_ok(p, min_depth):
			return Vector3(p.x, 0.0, p.z)
	return _find_spot(center, 10.0, 60.0, min_depth, false)


## Like _find_spot, restricted to a shore-distance band (x = min d, y = max d).
func _find_spot_band(center: Vector3, rmin: float, rmax: float, min_depth: float, band: Vector2,
		avoid_view: bool, clearance: float = 16.0) -> Vector3:
	var cam := get_viewport().get_camera_3d()
	for attempt in 40:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(rmin, rmax)
		var p := center + Vector3(cos(a), 0.0, sin(a)) * r
		var d := WorldInfo.get_shore_distance(p.x, p.z)
		if d < band.x or d > band.y:
			continue
		if not WorldInfo.is_inside_world(p, 30.0) or WorldInfo.get_depth(p.x, p.z) < min_depth or not _clear_of_boats(p, clearance):
			continue
		p.y = 0.0
		if avoid_view and cam and attempt < 30 and cam.is_position_in_frustum(p):
			continue
		return p
	return Vector3.INF


func _spot_ok(p: Vector3, min_depth: float) -> bool:
	return WorldInfo.is_inside_world(p, 25.0) and WorldInfo.get_depth(p.x, p.z) >= min_depth \
		and WorldInfo.get_shore_distance(p.x, p.z) > 20.0 and _clear_of_boats(p, 14.0)


func _clear_of_boats(p: Vector3, dist: float) -> bool:
	for b in get_tree().get_nodes_in_group(&"boat"):
		if (b as Node3D).global_position.distance_to(Vector3(p.x, 0.0, p.z)) < dist:
			return false
	return true


func get_civilians() -> Array[RigidBody3D]:
	return _civilians


func get_police() -> Array[RigidBody3D]:
	return _police


func get_fishing_boats() -> Array[RigidBody3D]:
	return _fishing


func get_research_vessels() -> Array[RigidBody3D]:
	return _research
