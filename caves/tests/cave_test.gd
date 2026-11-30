extends Node3D
## Caves test bench (world + caves, optional fauna). User args (after "--"):
##   view=check        headless asserts: solids, collision, NPC avoidance, darkness + events, timing
##   view=fly_a|fly_b|fly_c|secret_b   camera flies along the cave path (t=0..1 start, speed=m/s)
##   view=entrance_a   static view of the firefly grotto entrance from the reef
##   view=fauna        close-up of the cave fauna in the cathedral nave
##   quality=0..3  t=<0..1>  nodecor
const CaveLayout := preload("res://caves/cave_layout.gd")
const FishSchool := preload("res://ecosystem/fish/fish_school.gd")
const GiantJelly := preload("res://ecosystem/creatures/giant_jellyfish.gd")
const Turtle := preload("res://ecosystem/creatures/turtle.gd")

var view := "check"
var cam: Camera3D
var caves: Node
var world: Node
var path: Array = []
var t := 0.0
var speed := 5.0
var frames := 0
var _events: Array = []
var _dark_max := 0.0
var _npcs: Array = []
var _violations := 0
var _body: CharacterBody3D
var _fails := 0


func _ready() -> void:
	var nodecor := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("view="):
			view = a.substr(5)
		elif a.begins_with("quality="):
			GameSettings.quality = int(a.substr(8))
		elif a.begins_with("t="):
			t = float(a.substr(2))
		elif a.begins_with("speed="):
			speed = float(a.substr(6))
		elif a == "nodecor":
			nodecor = true
	world = (load("res://world/world.tscn") as PackedScene).instantiate()
	world.set("build_decor", not nodecor and view != "check")
	add_child(world)
	var t0 := Time.get_ticks_msec()
	caves = (load("res://caves/cave_system.tscn") as PackedScene).instantiate()
	add_child(caves)
	print("[cave-test] view=%s quality=%d cave load %d ms" % [view, GameSettings.quality, Time.get_ticks_msec() - t0])
	cam = Camera3D.new()
	cam.far = 300.0
	cam.fov = 70.0
	add_child(cam)
	cam.make_current()
	EventBus.cave_entered.connect(func(n: String) -> void: _events.append("enter:" + n); print("[cave-test] entered ", n))
	EventBus.cave_exited.connect(func(n: String) -> void: _events.append("exit:" + n); print("[cave-test] exited ", n))
	var defs := CaveLayout.get_defs()
	match view:
		"fly_a", "check":
			path = defs[0]["path"]
		"fly_b":
			path = defs[1]["path"]
		"secret_b":
			path = defs[1]["secret_path"]
		"fly_c":
			path = defs[2]["path"]
		"entrance_a":
			cam.global_position = CaveLayout.P(30, 104, -11.0)
			cam.look_at(CaveLayout.P(36, 145, -13.0))
		"fauna":
			cam.global_position = CaveLayout.P(-46, 292, -45.0)
			cam.look_at(CaveLayout.P(-36, 290, -46.0))
	if view == "check":
		_setup_check()
	_place_on_path()


func _path_point(u: float) -> Vector3:
	var n := path.size() - 1
	var f := clampf(u, 0.0, 1.0) * n
	var i := mini(int(f), n - 1)
	var lt := f - i
	var p0: Vector3 = path[maxi(i - 1, 0)]
	var p1: Vector3 = path[i]
	var p2: Vector3 = path[i + 1]
	var p3: Vector3 = path[mini(i + 2, n)]
	var lt2 := lt * lt
	var lt3 := lt2 * lt
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * lt + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * lt2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * lt3)


func _path_length() -> float:
	var l := 0.0
	for i in range(1, path.size()):
		l += (path[i] as Vector3).distance_to(path[i - 1])
	return l


func _place_on_path() -> void:
	if path.is_empty():
		return
	var p := _path_point(t)
	var q := _path_point(minf(t + 0.03, 1.0))
	if p.distance_to(q) < 0.01:
		q = p + Vector3.FORWARD
	cam.global_position = p
	cam.look_at(q, Vector3.UP)


func _process(delta: float) -> void:
	frames += 1
	if not path.is_empty() and view != "check_static":
		t = minf(t + delta * speed / maxf(_path_length(), 1.0), 1.0)
		_place_on_path()
	_dark_max = maxf(_dark_max, WorldInfo.cave_darkness)
	if frames % 30 == 0 and view != "check":
		print("[cave-test] t=%.2f darkness=%.2f cave='%s'" % [t, WorldInfo.cave_darkness, caves.call("get_current_cave_name")])
	if view == "check":
		_check_tick()


# ------------------------------------------------------------------ automated checks

func _ok(cond: bool, msg: String) -> void:
	print("[cave-test] %s %s" % ["PASS" if cond else "FAIL", msg])
	if not cond:
		_fails += 1


func _setup_check() -> void:
	var defs := CaveLayout.get_defs()
	var ids := ["cave_firefly", "cave_cathedral", "cave_moon"]
	for i in defs.size():
		var main: Vector3 = defs[i]["main"]
		var d := WorldInfo.get_solid_distance(main)
		_ok(d > 1.5 and d < 60.0, "%s main chamber open (sdf %.2f)" % [ids[i], d])
		var top := main + Vector3(0, 60, 0)
		_ok(WorldInfo.get_solid_distance(top) > 0.0, "%s above the massif is open" % ids[i])
		var lm: Dictionary = world.call("get_landmarks")
		_ok(lm.has((defs[i]["entrances"] as Array)[0]["key"]), "%s entrance in world landmarks" % ids[i])
	# rock inside the massif
	_ok(WorldInfo.get_solid_distance(CaveLayout.P(20, 175, -20)) < 0.0, "firefly massif is solid")
	_ok(WorldInfo.is_inside_solid(CaveLayout.P(-40, 300, -42)), "cathedral massif is solid")
	# tunnels stay above the heightfield
	for def in defs:
		for p in (def["path"] as Array):
			var pp: Vector3 = p
			var th := WorldInfo.get_terrain_height(pp.x, pp.z)
			if pp.y < th + 1.0:
				_ok(false, "%s path point below terrain %s" % [def["id"], pp])
	# physics: a 0.5 m sphere on layer 2 pushed into the chamber wall must stay outside the rock
	_body = CharacterBody3D.new()
	_body.collision_layer = 2
	_body.collision_mask = 1
	_body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.5
	cs.shape = sph
	_body.add_child(cs)
	add_child(_body)
	_body.global_position = defs[0]["main"]
	# NPCs inside the caves
	for i in 2:
		var main2: Vector3 = defs[i]["main"]
		var sc := FishSchool.new()
		sc.setup(&"sardine", main2, 20)
		add_child(sc)
		_npcs.append(sc)
		var j := GiantJelly.new()
		j.home = main2
		add_child(j)
		j.global_position = main2
		_npcs.append(j)
		var tu := Turtle.new()
		tu.home = main2
		add_child(tu)
		tu.global_position = main2
		_npcs.append(tu)


func _check_tick() -> void:
	if frames >= 2 and frames < 200 and is_instance_valid(_body):
		# ram the wall sideways (+x) and down
		_body.velocity = Vector3(9.0, -3.0, 2.0)
		_body.move_and_slide()
	if frames == 200:
		var d := WorldInfo.get_solid_distance(_body.global_position)
		_ok(d > 0.15, "player-sized body stays out of the rock (sdf %.2f)" % d)
	if frames % 5 == 0:
		for n in _npcs:
			if not is_instance_valid(n):
				continue
			if n is FishSchool:
				var pos: PackedVector3Array = (n as Object).get("_pos")
				for p in pos:
					if WorldInfo.get_solid_distance(p) < -0.3:
						_violations += 1
			elif WorldInfo.get_solid_distance((n as Node3D).global_position) < -0.3:
				_violations += 1
	if t >= 1.0 and frames > 260:
		_ok(_violations == 0, "NPCs never inside rock (%d violations)" % _violations)
		_ok(_dark_max > 0.8, "darkness reached %.2f deep inside" % _dark_max)
		_ok(_events.size() >= 2 and str(_events[0]).begins_with("enter:") and str(_events[_events.size() - 1]).begins_with("exit:"),
			"enter/exit events %s" % [_events])
		_ok(WorldInfo.cave_darkness < 0.35, "darkness falls after leaving (%.2f)" % WorldInfo.cave_darkness)
		print("[cave-test] timings ", caves.get("timings"))
		print("[cave-test] DONE fails=%d" % _fails)
		get_tree().quit()
