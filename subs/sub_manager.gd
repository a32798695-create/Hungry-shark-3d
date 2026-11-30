extends Node3D
## Subs module entry (res://subs/sub_manager.tscn). Keeps 1 patrol submarine (2 on HIGH /
## ULTRA) in the reef / deep zones and 2–4 diver groups (scaled by creature_density) at
## mid depth in the reef zone around the player; respawns them when destroyed, eaten or
## left far behind. Also ticks the module's local-light budget (sub_lights.gd).

const Submarine := preload("res://subs/submarine.gd")
const DiverGroup := preload("res://subs/diver_group.gd")
const SubLights := preload("res://subs/sub_lights.gd")

const SUB_DESPAWN_DIST := 240.0
const GROUP_DESPAWN_DIST := 190.0
const SUB_RESPAWN_DELAY := 35.0
const GROUP_RESPAWN_DELAY := 18.0

@export var auto_spawn: bool = true

var player: Node3D
var subs: Array[Node3D] = []
var groups: Array[Node3D] = []

var _rng := RandomNumberGenerator.new()
var _maint_t: float = 0.5
var _sub_cd: float = 0.0
var _group_cd: float = 0.0


func _ready() -> void:
	_rng.randomize()
	EventBus.quality_changed.connect(_on_quality_changed)


func on_game_ready(ctx: Dictionary) -> void:
	var p: Variant = ctx.get("player")
	if p is Node3D:
		player = p


func _process(delta: float) -> void:
	SubLights.tick(self)
	_sub_cd = maxf(_sub_cd - delta, 0.0)
	_group_cd = maxf(_group_cd - delta, 0.0)
	_maint_t -= delta
	if _maint_t <= 0.0:
		_maint_t = 1.0
		if auto_spawn:
			_maintain()


func target_sub_count() -> int:
	return 2 if GameSettings.quality >= GameSettings.Quality.HIGH else 1


func target_group_count() -> int:
	var dens := float(GameSettings.get_q("creature_density", 1.0))
	return clampi(roundi(1.0 + dens * 2.4), 2, 4)


func _ref_pos() -> Vector3:
	if player == null or not is_instance_valid(player):
		player = Edibles.get_player(get_tree())
	if player != null:
		return player.global_position
	var cam := get_viewport().get_camera_3d()
	if cam:
		return cam.global_position
	return Vector3(0, -10, 150)


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _maintain() -> void:
	var ref := _ref_pos()
	for i in range(subs.size() - 1, -1, -1):
		if not is_instance_valid(subs[i]):
			subs.remove_at(i)
	for i in range(groups.size() - 1, -1, -1):
		if not is_instance_valid(groups[i]):
			groups.remove_at(i)
			_group_cd = maxf(_group_cd, GROUP_RESPAWN_DELAY * 0.5)
	# --- submarines
	var alive: Array[Node3D] = []
	for s in subs:
		if bool(s.call("is_dead")):
			continue
		if _flat(s.global_position, ref) > SUB_DESPAWN_DIST and not bool(s.call("is_alarmed")):
			s.queue_free()
			continue
		alive.append(s)
	var want := target_sub_count()
	if alive.size() > want:
		alive.sort_custom(func(a: Node3D, b: Node3D) -> bool: return _flat(a.global_position, ref) > _flat(b.global_position, ref))
		alive[0].queue_free()
	elif alive.size() < want and _sub_cd <= 0.0:
		if spawn_submarine(ref) != null:
			_sub_cd = 4.0
	# --- diver groups
	var active := 0
	for g in groups:
		if _flat((g.get("anchor") as Vector3), ref) > GROUP_DESPAWN_DIST:
			g.queue_free()
			continue
		if not bool(g.call("is_alerted")):
			active += 1
	if active < target_group_count() and _group_cd <= 0.0:
		if spawn_diver_group(ref) != null:
			_group_cd = 3.0


func spawn_submarine(ref: Vector3, pos: Variant = null) -> Node3D:
	var p: Vector3
	if pos is Vector3:
		p = pos
	else:
		var found := false
		for i in 24:
			var a := _rng.randf() * TAU
			var dist := _rng.randf_range(80.0, 140.0)
			var c := WorldInfo.clamp_to_world(ref + Vector3(cos(a), 0.0, sin(a)) * dist)
			c.x = clampf(c.x, WorldInfo.WORLD_MIN.x + 30.0, WorldInfo.WORLD_MAX.x - 30.0)
			c.z = clampf(c.z, WorldInfo.WORLD_MIN.y + 30.0, WorldInfo.WORLD_MAX.y - 30.0)
			var d := WorldInfo.get_shore_distance(c.x, c.z)
			if d < 115.0 or d > 330.0:
				continue
			var fl := WorldInfo.get_terrain_height(c.x, c.z)
			if fl > -14.0:
				continue
			c.y = clampf(fl + _rng.randf_range(8.0, 11.0), fl + 6.0, -7.0)
			c.y = maxf(c.y, -38.0)
			if WorldInfo.get_solid_distance(c) < 14.0:
				continue
			var crowded := false
			for s in subs:
				if is_instance_valid(s) and s.global_position.distance_to(c) < 60.0:
					crowded = true
			if crowded:
				continue
			p = c
			found = true
			break
		if not found:
			return null
	var sub: Node3D = Submarine.new()
	sub.position = p
	sub.rotation.y = _rng.randf() * TAU
	add_child(sub)
	sub.connect(&"destroyed", _on_sub_destroyed)
	subs.append(sub)
	return sub


func spawn_diver_group(ref: Vector3, pos: Variant = null, count: int = -1) -> Node3D:
	var p: Vector3
	if pos is Vector3:
		p = pos
	else:
		var found := false
		for i in 24:
			var a := _rng.randf() * TAU
			var dist := _rng.randf_range(40.0, 100.0)
			var x := clampf(ref.x + cos(a) * dist, WorldInfo.WORLD_MIN.x + 30.0, WorldInfo.WORLD_MAX.x - 30.0)
			var z := clampf(ref.z + sin(a) * dist, WorldInfo.WORLD_MIN.y + 30.0, WorldInfo.WORLD_MAX.y - 30.0)
			var d := WorldInfo.get_shore_distance(x, z)
			if d < 58.0 or d > 158.0:
				continue
			var fl := WorldInfo.get_terrain_height(x, z)
			if fl > -8.0:
				continue
			var c := Vector3(x, minf(fl + 3.0, -4.0), z)
			if not WorldInfo.is_open_water(c, 3.0):
				continue
			var crowded := false
			for g in groups:
				if is_instance_valid(g) and (g.get("anchor") as Vector3).distance_to(c) < 40.0:
					crowded = true
			if crowded:
				continue
			p = c
			found = true
			break
		if not found:
			return null
	if count < 0:
		count = 2 if GameSettings.quality == GameSettings.Quality.LOW else _rng.randi_range(2, 3)
	var g: Node3D = DiverGroup.new()
	g.call("setup", p, count)
	add_child(g)
	groups.append(g)
	return g


func _on_sub_destroyed(_sub: Node3D) -> void:
	_sub_cd = SUB_RESPAWN_DELAY


func _on_quality_changed(_level: int) -> void:
	_maint_t = 0.2
