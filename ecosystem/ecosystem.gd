extends Node3D
## Ecosystem population manager. Keeps fish schools, creatures, beach people,
## seagulls and hostile sharks alive around the player (or around a fixed focus
## point when there is no player), spawning them only in the right medium and
## despawning what drifts too far away. Budgets scale with
## GameSettings.get_q("creature_density").
## v1.1: never spawns inside WorldInfo solids (cave rock). Rare cave fauna (anglerfish in caves,
## giant jellyfish, rare glowing schools) is spawned by res://caves/cave_fauna.gd.

const FishSchool := preload("res://ecosystem/fish/fish_school.gd")
const FishSpecies := preload("res://ecosystem/fish/fish_species.gd")
const Turtle := preload("res://ecosystem/creatures/turtle.gd")
const Ray := preload("res://ecosystem/creatures/ray.gd")
const Jellyfish := preload("res://ecosystem/creatures/jellyfish.gd")
const Crab := preload("res://ecosystem/creatures/crab.gd")
const HUMAN_SCENE := preload("res://ecosystem/humans/human.tscn")
const GULL_SCENE := preload("res://ecosystem/birds/seagull_flock.tscn")
const SHARK_SCENE := preload("res://ecosystem/sharks/enemy_shark.tscn")

## Base budgets at creature_density = 1.0
const BASE := {
	"schools": 10, "fish_cap": 250, "turtles": 4, "stingrays": 3, "mantas": 2, "jellies": 9,
	"crabs": 8, "humans": 24, "gull_flocks": 3, "sharks": 2,
}
const SCHOOL_SPAWN := Vector2(35.0, 115.0)
const SCHOOL_DESPAWN := 165.0
const CREATURE_DESPAWN := 150.0
const HUMAN_RANGE_X := 140.0
const HUMAN_DESPAWN_X := 210.0
const SHARK_RESPAWN_DELAY := Vector2(20.0, 40.0)

## Optional explicit focus when there is no player (tests / menus).
@export var focus_point: Vector3 = Vector3.INF
## Spawn everything immediately on _ready (otherwise spread over the first seconds).
@export var populate_on_ready: bool = true
@export var spawn_humans: bool = true
@export var spawn_sharks: bool = true

var player: Node3D

var _rng := RandomNumberGenerator.new()
var _schools: Array = []
var _creatures: Dictionary = {"turtles": [], "stingrays": [], "mantas": [], "jellies": [], "crabs": []}
var _humans: Array = []
var _flocks: Array = []
var _sharks: Array = []
var _shark_timer: float = 5.0
var _tick: float = 0.0
var _density: float = 1.0
var _root_fish: Node3D
var _root_creatures: Node3D
var _root_humans: Node3D
var _root_birds: Node3D
var _root_sharks: Node3D


func _ready() -> void:
	_rng.randomize()
	_density = float(GameSettings.get_q("creature_density", 1.0))
	EventBus.quality_changed.connect(_on_quality_changed)
	EventBus.enemy_shark_killed.connect(_on_shark_killed)
	_root_fish = _make_root("Fish")
	_root_creatures = _make_root("Creatures")
	_root_humans = _make_root("Humans")
	_root_birds = _make_root("Birds")
	_root_sharks = _make_root("Sharks")
	if player == null:
		player = Edibles.get_player(get_tree())
	if populate_on_ready:
		_maintain(true)


func _make_root(n: String) -> Node3D:
	var r := Node3D.new()
	r.name = n
	add_child(r)
	return r


func on_game_ready(ctx: Dictionary) -> void:
	var p: Variant = ctx.get("player")
	if p is Node3D:
		player = p
	_maintain(true)


func _on_quality_changed(_level: int) -> void:
	_density = float(GameSettings.get_q("creature_density", 1.0))


func _budget(key: String) -> int:
	var v := float(BASE[key]) * _density
	if key == "sharks" or key == "gull_flocks":
		return maxi(1, int(round(v)))
	return int(round(v))


func get_focus() -> Vector3:
	if is_instance_valid(player):
		return player.global_position
	if focus_point != Vector3.INF:
		return focus_point
	return WorldInfo.PLAYER_SPAWN


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		player = Edibles.get_player(get_tree())
	_tick -= delta
	_shark_timer -= delta
	if _tick <= 0.0:
		_tick = 1.0
		_maintain(false)


# ------------------------------------------------------------------ maintenance

func _maintain(initial: bool) -> void:
	var focus := get_focus()
	_maintain_schools(focus, initial)
	_maintain_creatures(focus, initial)
	if spawn_humans:
		_maintain_humans(focus, initial)
	_maintain_flocks(focus)
	if spawn_sharks:
		_maintain_sharks(focus, initial)


func _horizontal_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _maintain_schools(focus: Vector3, initial: bool) -> void:
	var total_fish := 0
	for i in range(_schools.size() - 1, -1, -1):
		var so: Variant = _schools[i]
		if not is_instance_valid(so):
			_schools.remove_at(i)
			continue
		var s := so as Node3D
		var c: Vector3 = s.call("get_center")
		var d := _horizontal_distance(c, focus)
		var cnt: int = s.call("get_fish_count")
		if d > SCHOOL_DESPAWN or cnt == 0:
			s.queue_free()
			_schools.remove_at(i)
			continue
		s.set("far_mode", d > 80.0)
		# quietly refill depleted schools that are out of sight
		if d > 90.0 and cnt < 4:
			s.call("refill", 6)
		total_fish += cnt
	var want := _budget("schools")
	var cap := int(BASE["fish_cap"] * clampf(_density, 0.4, 1.25))
	var spawned := 0
	while _schools.size() < want and total_fish < cap and spawned < (want if initial else 2):
		var n := _spawn_school(focus, initial)
		if n <= 0:
			break
		total_fish += n
		spawned += 1


func _spawn_school(focus: Vector3, initial: bool) -> int:
	for attempt in 8:
		var p := _random_point_around(focus, 12.0 if initial else SCHOOL_SPAWN.x, SCHOOL_SPAWN.y)
		var zone := WorldInfo.get_zone(p)
		if zone == &"beach":
			continue
		var candidates := FishSpecies.species_for_zone(zone)
		if candidates.is_empty():
			continue
		var sp: StringName = candidates[_rng.randi() % candidates.size()]
		var spec := FishSpecies.get_spec(sp)
		var band: Array = spec["depth"]
		var floor_y := WorldInfo.get_terrain_height(p.x, p.z)
		var lo := maxf(float(band[0]), floor_y + 1.5)
		var hi := minf(float(band[1]), WorldInfo.WATER_LEVEL - 1.0)
		if lo >= hi:
			continue
		p.y = _rng.randf_range(lo, hi)
		if WorldInfo.is_inside_solid(p, 3.0):
			continue
		var range_: Array = spec["school"]
		var count := _rng.randi_range(int(range_[0]), int(range_[1]))
		count = maxi(1, int(round(count * clampf(_density, 0.5, 1.2))))
		var s := FishSchool.new()
		s.name = "School_%s" % sp
		s.setup(sp, p, count)
		_root_fish.add_child(s)
		_schools.append(s)
		return count
	return 0


func _random_point_around(focus: Vector3, rmin: float, rmax: float) -> Vector3:
	var a := _rng.randf() * TAU
	var r := _rng.randf_range(rmin, rmax)
	var p := focus + Vector3(cos(a) * r, 0.0, sin(a) * r)
	return WorldInfo.clamp_to_world(p)


func _maintain_creatures(focus: Vector3, initial: bool) -> void:
	for key in _creatures:
		var list: Array = _creatures[key]
		for i in range(list.size() - 1, -1, -1):
			var co: Variant = list[i]
			if not is_instance_valid(co) or (co as Node).is_queued_for_deletion():
				list.remove_at(i)
				continue
			var c := co as Node3D
			var d := _horizontal_distance(c.global_position, focus)
			if d > CREATURE_DESPAWN:
				c.queue_free()
				list.remove_at(i)
				continue
			c.set("far_mode", d > 70.0)
		var want := _budget(key)
		var tries := want if initial else 1
		while list.size() < want and tries > 0:
			tries -= 1
			var n := _spawn_creature(key, focus, initial)
			if n == null:
				break
			list.append(n)


func _spawn_creature(key: String, focus: Vector3, initial: bool) -> Node3D:
	var rmin := 10.0 if initial else 40.0
	for attempt in 10:
		var p := _random_point_around(focus, rmin, 110.0)
		var zone := WorldInfo.get_zone(p)
		var depth := WorldInfo.get_depth(p.x, p.z)
		var floor_y := WorldInfo.WATER_LEVEL - depth
		var node: Node3D = null
		match key:
			"turtles":
				if zone != &"shallows" and zone != &"reef":
					continue
				if depth < 3.0:
					continue
				node = Turtle.new()
				p.y = _rng.randf_range(floor_y + 1.0, WorldInfo.WATER_LEVEL - 1.0)
			"stingrays":
				if zone != &"shallows" or depth < 1.5:
					continue
				node = Ray.new()
				node.set("variant", &"stingray")
				p.y = floor_y + 0.1
			"mantas":
				if zone != &"reef" and zone != &"deep":
					continue
				if depth < 9.0:
					continue
				node = Ray.new()
				node.set("variant", &"manta")
				p.y = _rng.randf_range(maxf(floor_y + 3.0, -30.0), WorldInfo.WATER_LEVEL - 3.0)
			"jellies":
				if zone == &"beach" or depth < 4.0:
					continue
				node = Jellyfish.new()
				p.y = _rng.randf_range(maxf(floor_y + 2.0, -25.0), WorldInfo.WATER_LEVEL - 1.0)
			"crabs":
				if zone != &"shallows" or depth < 0.8 or depth > 7.0:
					continue
				node = Crab.new()
				p.y = floor_y
		if node == null:
			continue
		if WorldInfo.is_inside_solid(p, 2.5):
			node.free()
			continue
		node.name = key.capitalize()
		_root_creatures.add_child(node)
		node.global_position = p
		node.set("home", p)
		return node
	return null


func _maintain_humans(focus: Vector3, initial: bool) -> void:
	for i in range(_humans.size() - 1, -1, -1):
		var ho: Variant = _humans[i]
		if not is_instance_valid(ho) or (ho as Node).is_queued_for_deletion():
			_humans.remove_at(i)
			continue
		var h := ho as Node3D
		if absf(h.global_position.x - focus.x) > HUMAN_DESPAWN_X:
			h.queue_free()
			_humans.remove_at(i)
	var want := mini(_budget("humans"), 30)
	var spawned := 0
	while _humans.size() < want and spawned < (want if initial else 1):
		var h := _spawn_human(focus, initial)
		if h == null:
			break
		_humans.append(h)
		spawned += 1


func _spawn_human(focus: Vector3, initial: bool) -> Node3D:
	var r := _rng.randf()
	var mode: StringName = &"walk"
	var outfit: StringName = &"beach"
	var d_min := -55.0
	var d_max := -6.0
	if r < 0.22:
		mode = &"sunbathe"
		d_min = -45.0
		d_max = -10.0
	elif r < 0.32:
		mode = &"sit"
		d_min = -45.0
		d_max = -8.0
	elif r < 0.55:
		mode = &"swim"
		outfit = &"swimmer"
		d_min = 5.0
		d_max = 26.0
	for attempt in 8:
		var x := focus.x + _rng.randf_range(-HUMAN_RANGE_X, HUMAN_RANGE_X)
		if not initial and absf(x - focus.x) < 35.0 and _rng.randf() < 0.7:
			continue # avoid popping in right in front of the camera
		x = clampf(x, WorldInfo.WORLD_MIN.x + 15.0, WorldInfo.WORLD_MAX.x - 15.0)
		var z := WorldInfo.get_shore_z(x) + _rng.randf_range(d_min, d_max)
		var y := WorldInfo.get_terrain_height(x, z)
		if mode == &"swim":
			if WorldInfo.get_depth(x, z) < 1.1:
				continue
			y = WorldInfo.WATER_LEVEL - 0.12
		elif y < WorldInfo.WATER_LEVEL + 0.1:
			continue
		var h := HUMAN_SCENE.instantiate() as Node3D
		h.set("outfit", outfit)
		h.set("initial_mode", mode)
		if mode == &"sit":
			h.set("sit_on_ground", true)
		_root_humans.add_child(h)
		h.global_position = Vector3(x, y, z)
		h.rotation.y = _rng.randf() * TAU
		h.set("home", h.global_position)
		return h
	return null


func _maintain_flocks(focus: Vector3) -> void:
	for i in range(_flocks.size() - 1, -1, -1):
		var fo: Variant = _flocks[i]
		if not is_instance_valid(fo):
			_flocks.remove_at(i)
			continue
		var f := fo as Node3D
		if absf(f.global_position.x - focus.x) > 200.0:
			f.queue_free()
			_flocks.remove_at(i)
	var want := _budget("gull_flocks")
	while _flocks.size() < want:
		var x := clampf(focus.x + _rng.randf_range(-120.0, 120.0), WorldInfo.WORLD_MIN.x + 30.0, WorldInfo.WORLD_MAX.x - 30.0)
		var z := WorldInfo.get_shore_z(x) + _rng.randf_range(10.0, 70.0)
		var f := GULL_SCENE.instantiate() as Node3D
		f.set("count", maxi(3, int(round(7.0 * clampf(_density, 0.5, 1.2)))))
		f.set("radius", _rng.randf_range(16.0, 32.0))
		_root_birds.add_child(f)
		f.global_position = Vector3(x, 0.0, z)
		_flocks.append(f)


func _maintain_sharks(focus: Vector3, initial: bool) -> void:
	for i in range(_sharks.size() - 1, -1, -1):
		var sho: Variant = _sharks[i]
		if not is_instance_valid(sho) or (sho as Node).is_queued_for_deletion():
			_sharks.remove_at(i)
			continue
		var s := sho as Node3D
		var dead: bool = s.call("is_dead")
		var d := _horizontal_distance(s.global_position, focus)
		s.set("far_mode", d > 90.0)
		if d > 220.0 and not dead:
			s.queue_free()
			_sharks.remove_at(i)
		elif dead:
			_sharks.remove_at(i) # carcass manages itself
	var want := mini(_budget("sharks"), 3)
	if _sharks.size() < want and (_shark_timer <= 0.0 or initial):
		var s2 := _spawn_shark(focus, initial)
		if s2:
			_sharks.append(s2)
			_shark_timer = _rng.randf_range(SHARK_RESPAWN_DELAY.x, SHARK_RESPAWN_DELAY.y)


func _spawn_shark(focus: Vector3, initial: bool) -> Node3D:
	for attempt in 12:
		var p := _random_point_around(focus, 60.0 if not initial else 45.0, 140.0)
		var zone := WorldInfo.get_zone(p)
		if zone != &"reef" and zone != &"deep":
			# push the spawn out to sea
			p.z = WorldInfo.get_shore_z(p.x) + _rng.randf_range(WorldInfo.ZONE_SHALLOWS_END + 10.0, 260.0)
			p = WorldInfo.clamp_to_world(p)
			zone = WorldInfo.get_zone(p)
			if zone != &"reef" and zone != &"deep":
				continue
		var floor_y := WorldInfo.get_terrain_height(p.x, p.z)
		if floor_y > -8.0:
			continue
		p.y = _rng.randf_range(maxf(floor_y + 3.0, -35.0), -3.0)
		if WorldInfo.is_inside_solid(p, 6.0):
			continue
		var sh := SHARK_SCENE.instantiate() as Node3D
		var species_list := [&"tiger", &"hammerhead", &"mako", &"great_white"]
		var sp: StringName = species_list[_rng.randi() % species_list.size()]
		if zone == &"reef" and sp == &"great_white" and _rng.randf() < 0.5:
			sp = &"tiger"
		sh.set("species", sp)
		var length := _rng.randf_range(3.0, 4.4) if zone == &"reef" else _rng.randf_range(3.8, 6.0)
		sh.set("body_length", length)
		_root_sharks.add_child(sh)
		sh.global_position = p
		sh.set("home", p)
		return sh
	return null


func _on_shark_killed(_shark: Node3D, _pos: Vector3) -> void:
	_shark_timer = maxf(_shark_timer, _rng.randf_range(SHARK_RESPAWN_DELAY.x, SHARK_RESPAWN_DELAY.y))


# ------------------------------------------------------------------ debug / stats

func get_stats() -> Dictionary:
	var fish := 0
	for s in _schools:
		if is_instance_valid(s):
			fish += int((s as Node).call("get_fish_count"))
	return {
		"schools": _schools.size(), "fish": fish, "humans": _humans.size(), "sharks": _sharks.size(),
		"flocks": _flocks.size(), "turtles": (_creatures["turtles"] as Array).size(),
		"rays": (_creatures["stingrays"] as Array).size() + (_creatures["mantas"] as Array).size(),
		"jellies": (_creatures["jellies"] as Array).size(), "crabs": (_creatures["crabs"] as Array).size(),
	}
