extends Node3D
## Rare cave fauna: glowing fish schools (kind rare_fish), anglerfish with glowing lures and giant
## glowing jellyfish, living inside / right next to the caves. Spawned when the player (or the
## camera when there is no player) comes within SPAWN_DIST of a cave, despawned beyond
## DESPAWN_DIST. Eaten fauna returns only after RESPAWN_TIME away from the cave.

const FishSchool := preload("res://ecosystem/fish/fish_school.gd")
const GiantJelly := preload("res://ecosystem/creatures/giant_jellyfish.gd")
const SPAWN_DIST := 150.0
const DESPAWN_DIST := 210.0
const RESPAWN_TIME := 90.0

var caves: Array = []
var player: Node3D
var _state: Array = []
var _tick: float = 0.0


func _ready() -> void:
	for c in caves:
		_state.append({"nodes": [], "spawned": false, "cooldown": 0.0, "eaten": false})


func _focus() -> Vector3:
	if is_instance_valid(player):
		return player.global_position
	var cam := get_viewport().get_camera_3d()
	return cam.global_position if cam else Vector3.INF


func _process(delta: float) -> void:
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0
	var focus := _focus()
	if focus == Vector3.INF:
		return
	for ci in caves.size():
		var st: Dictionary = _state[ci]
		var s: RefCounted = caves[ci]
		var main: Vector3 = s.def["main"]
		var d := focus.distance_to(main)
		st["cooldown"] = maxf(float(st["cooldown"]) - 1.0, 0.0)
		var nodes: Array = st["nodes"]
		for i in range(nodes.size() - 1, -1, -1):
			var n: Variant = nodes[i]
			if not is_instance_valid(n) or (n as Node).is_queued_for_deletion():
				nodes.remove_at(i)
				st["eaten"] = true
				continue
			if n is FishSchool and int((n as Node).call("get_fish_count")) == 0:
				(n as Node).queue_free()
				nodes.remove_at(i)
				st["eaten"] = true
				continue
			(n as Node).set("far_mode", focus.distance_to((n as Node3D).global_position) > 75.0)
		if not bool(st["spawned"]) and d < SPAWN_DIST and float(st["cooldown"]) <= 0.0:
			_spawn(s, st)
		elif bool(st["spawned"]) and d > DESPAWN_DIST:
			for n2 in nodes:
				if is_instance_valid(n2):
					(n2 as Node).queue_free()
			nodes.clear()
			st["spawned"] = false
			if bool(st["eaten"]):
				st["cooldown"] = RESPAWN_TIME
				st["eaten"] = false


func _spawn(s: RefCounted, st: Dictionary) -> void:
	st["spawned"] = true
	var density := clampf(float(GameSettings.get_q("creature_density", 1.0)), 0.5, 1.25)
	for f in (s.def["fauna"] as Array):
		var pos: Vector3 = f["pos"]
		var radius := float(f.get("radius", 5.0))
		var node: Node3D = null
		match f["type"]:
			&"school":
				var sc := FishSchool.new()
				sc.roam_3d = true
				sc.home_radius = radius
				sc.set_depth_band(pos.y - radius - 6.0, minf(pos.y + radius + 6.0, -1.5))
				var count := maxi(1, int(round(float(f.get("count", 8)) * (density if int(f.get("count", 8)) > 2 else 1.0))))
				sc.setup(f["species"], pos, count)
				sc.name = "CaveSchool_%s" % f["species"]
				node = sc
			&"giant_jelly":
				var j := GiantJelly.new()
				j.home = pos
				j.home_radius = radius
				j.name = "GiantJelly"
				node = j
		if node == null:
			continue
		add_child(node)
		if not (node is FishSchool):
			node.global_position = pos
		(st["nodes"] as Array).append(node)


## Live fauna nodes (tests / debug).
func get_fauna() -> Array:
	var out: Array = []
	for st in _state:
		for n in (st["nodes"] as Array):
			if is_instance_valid(n):
				out.append(n)
	return out
