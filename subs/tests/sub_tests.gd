extends "res://subs/tests/sub_test_env.gd"
## Subs module tests. `mode` (set in each .tscn or via user arg "mode=<name>"):
##   closeup  – submarine at depth, sweeping searchlights (screenshots)
##   alarm    – shark enters a beam → alarm; hidden behind a solid → not detected
##   damage   – rams + bites → dents, smoke → destroyed → sinks and settles as a wreck
##   divers   – diver group close-up (screenshots)
##   alert    – boosting shark nearby → divers alerted, ascend and reach the surface
##   eat      – shark bites a diver → grabbed at the mouth, then gone
##   manager  – sub_manager populations (1 sub on MEDIUM, 2 on HIGH, ≥ 2 diver groups)

const Submarine := preload("res://subs/submarine.gd")
const DiverGroup := preload("res://subs/diver_group.gd")
const Dummy := preload("res://subs/tests/dummy_shark.gd")
const MANAGER_SCENE := preload("res://subs/sub_manager.tscn")

@export var mode: String = "closeup"

var t: float = 0.0
var failures: int = 0
var sub: Node3D
var group: Node3D
var shark: Dummy
var manager: Node3D
var _alarms: int = 0
var _destroyed: int = 0
var _alerts: int = 0
var _steps: Array = []
var _done: bool = false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("mode="):
			mode = a.substr(5)
	EventBus.submarine_alarm.connect(func(_s: Node3D, _p: Vector3) -> void: _alarms += 1)
	EventBus.submarine_destroyed.connect(func(_s: Node3D, _p: Vector3) -> void: _destroyed += 1)
	EventBus.diver_alerted.connect(func(_p: Vector3) -> void: _alerts += 1)
	shark = Dummy.new()
	add_child(shark)
	shark.global_position = Vector3(0, -8, 400)
	print("[subs test] mode=", mode)
	call("_setup_" + mode)


func _process(delta: float) -> void:
	t += delta
	# FX.hit_stop() is wall-clock based; with --fixed-fps it would slow the scripted timeline.
	Engine.time_scale = 1.0
	while not _steps.is_empty() and t >= float(_steps[0][0]):
		var c: Callable = _steps[0][1]
		_steps.pop_front()
		c.call()


func check(ok: bool, what: String) -> void:
	if ok:
		print("[subs test] PASS ", what)
	else:
		failures += 1
		print("[subs test] FAIL ", what)


func finish() -> void:
	if _done:
		return
	_done = true
	print("[subs test] DONE mode=%s failures=%d" % [mode, failures])


func _reef_point(d: float, x: float = 0.0) -> Vector3:
	var z := WorldInfo.get_shore_z(x) + d
	return Vector3(x, WorldInfo.get_terrain_height(x, z), z)


func _make_sub(p: Vector3, yaw: float, ai: bool) -> Node3D:
	var s: Node3D = Submarine.new()
	s.set("ai_enabled", ai)
	s.position = p
	s.rotation.y = yaw
	add_child(s)
	return s


# ------------------------------------------------------------------ submarine

func _setup_closeup() -> void:
	var fl := _reef_point(150.0)
	build(fl, 160.0)
	sub = _make_sub(Vector3(fl.x, fl.y + 9.0, fl.z), 0.6, false)
	var c := sub.global_position
	look(c + Vector3(-11, 2.5, -9), c + Vector3(0, -1.0, -1.0))
	_steps = [
		[1.2, func() -> void: look(c + Vector3(4.5, 1.2, -9.5), c + Vector3(-0.6, 0.0, -4.0))],
		[2.4, func() -> void: look(c + Vector3(14, -1.5, 9), c + Vector3(0, -3.0, -2.0))],
		[3.5, func() -> void:
			check(sub.is_in_group(&"submarine") and sub.is_in_group(&"damageable"), "groups")
			check(SubLightsCount() <= int(GameSettings.get_q("max_local_lights")), "light budget")
			finish()],
	]


func SubLightsCount() -> int:
	return (load("res://subs/sub_lights.gd") as GDScript).call("enabled_count")


func _setup_alarm() -> void:
	var fl := _reef_point(150.0, 20.0)
	build(fl, 120.0)
	sub = _make_sub(Vector3(fl.x, fl.y + 10.0, fl.z), 0.0, false)
	var c := sub.global_position
	shark.global_position = c + Vector3(30, 0, -30)
	look(c + Vector3(12, 4, 10), c + Vector3(0, -2, -8))
	_steps = [
		[1.0, func() -> void:
			check(not sub.call("is_alarmed"), "no alarm while out of the beams")
			# solid rock between the lamp and the shark → occluded
			var lt: Transform3D = sub.call("get_lamp_transforms")[0]
			var target := lt.origin - lt.basis.z * 14.0
			var mid := lt.origin - lt.basis.z * 7.0
			WorldInfo.register_solid(&"subs_test_rock", AABB(mid - Vector3.ONE * 3.0, Vector3.ONE * 6.0),
				func(p: Vector3) -> float: return p.distance_to(mid) - 2.0)
			shark.global_position = target],
		[1.6, func() -> void:
			check(not sub.call("is_alarmed"), "beam occluded by a WorldInfo solid")
			WorldInfo.unregister_solid(&"subs_test_rock")],
		[2.4, func() -> void:
			check(sub.call("is_alarmed") and _alarms > 0, "shark in beam → alarm + EventBus.submarine_alarm")
			shark.scripted_velocity = Vector3(3.0, 0, 0)],
		[4.5, func() -> void:
			check(sub.call("is_alarmed"), "beams track the shark")
			shark.global_position = sub.global_position + Vector3(0, 0, 80)
			shark.scripted_velocity = Vector3.ZERO],
		[11.5, func() -> void:
			check(not sub.call("is_alarmed"), "alarm ends after losing the shark")
			finish()],
	]


func _setup_damage() -> void:
	var fl := _reef_point(150.0, -20.0)
	build(fl, 120.0)
	sub = _make_sub(Vector3(fl.x, fl.y + 9.0, fl.z), 0.0, false)
	var c := sub.global_position
	look(c + Vector3(16, 3, 6), c + Vector3(0, -3, 0))
	var ram := func() -> void:
		shark.global_position = sub.global_position + Vector3(9, 0, 0)
		shark.scripted_velocity = Vector3(-15, 0, 0)
	_steps = [[0.5, ram], [1.4, func() -> void:
		check(float(sub.get("hp")) < float(sub.get("max_hp")), "ram damages the hull")
		check(shark.knockback_total.x > 0.5, "ram knocks the shark back")
		shark.scripted_velocity = Vector3.ZERO]]
	var tt := 1.6
	for i in 4:
		_steps.append([tt, ram])
		_steps.append([tt + 0.7, func() -> void: shark.scripted_velocity = Vector3.ZERO])
		tt += 1.0
	_steps.append([tt, func() -> void:
		shark.global_position = sub.global_position + Vector3(3.2, 0.4, 1.0)
		shark.look_at(sub.global_position + Vector3(0, 0.4, 1.0), Vector3.UP)])
	tt += 0.2
	for i in 16:
		_steps.append([tt, func() -> void:
			if not sub.call("is_dead"):
				shark.bite()])
		tt += 0.25
	_steps.append([tt + 0.5, func() -> void:
		check(sub.call("is_dead") and _destroyed == 1, "destroyed → EventBus.submarine_destroyed")
		shark.global_position = sub.global_position + Vector3(0, 0, 60)])
	_steps.append([tt + 1.0, func() -> void: look(sub.global_position + Vector3(14, 1, 9), sub.global_position + Vector3(0, -5, 0))])
	_steps.append([tt + 14.0, func() -> void:
		check(sub.call("is_wreck"), "sank to the seabed (wreck)")
		var p: Vector3 = sub.global_position
		check(p.y - WorldInfo.get_terrain_height(p.x, p.z) < 3.0, "wreck rests on the seabed")
		finish()])


# ------------------------------------------------------------------ divers

func _spawn_group(d: float, count: int) -> Node3D:
	var fl := _reef_point(d, 10.0)
	var g: Node3D = DiverGroup.new()
	g.call("setup", Vector3(fl.x, fl.y + 2.8, fl.z), count)
	add_child(g)
	return g


func _setup_divers() -> void:
	var fl := _reef_point(100.0, 10.0)
	build(fl, 120.0)
	group = _spawn_group(100.0, 3)
	var a: Vector3 = group.get("anchor")
	look(a + Vector3(4.5, 1.6, 4.0), a + Vector3(0, -0.4, 1.0))
	_steps = [
		[0.6, func() -> void:
			var d0: Node3D = get_tree().get_nodes_in_group(&"diver")[0]
			var f: Vector3 = -d0.global_transform.basis.z
			var side := f.cross(Vector3.UP).normalized()
			look(d0.global_position + side * 2.2 + f * 1.2 + Vector3.UP * 0.9, d0.global_position + f * 0.2)],
		[1.5, func() -> void: look(a + Vector3(-3.5, 3.5, 5.0), a + Vector3(0, -0.5, 1.2))],
		[3.0, func() -> void:
			check(get_tree().get_nodes_in_group(&"diver").size() == 3, "3 divers spawned")
			check(_alerts == 0, "divers calm without a shark")
			finish()],
	]


func _setup_alert() -> void:
	var fl := _reef_point(100.0, 10.0)
	build(fl, 120.0)
	group = _spawn_group(100.0, 2)
	var a: Vector3 = group.get("anchor")
	shark.global_position = a + Vector3(0, 2, 40)
	look(a + Vector3(9, 1, 9), a + Vector3(0, 2, 0))
	_steps = [
		[1.0, func() -> void:
			check(_alerts == 0, "no alert at 40 m")
			shark.global_position = a + Vector3(0, 3, 20)
			shark.boosting = true],
		[1.5, func() -> void:
			check(_alerts >= 1, "boosting nearby → EventBus.diver_alerted")
			shark.boosting = false
			shark.global_position = a + Vector3(0, 0, 80)],
		[3.0, func() -> void:
			var all := true
			for d in get_tree().get_nodes_in_group(&"diver"):
				all = all and d.call("is_alerted")
			check(all, "whole group alerted")
			look(a + Vector3(10, -1, 10), a + Vector3(0, 4, 0))],
		[11.0, func() -> void:
			var surf := 0
			for d in get_tree().get_nodes_in_group(&"diver"):
				if d.call("get_state_name") == "surface":
					surf += 1
			check(surf >= 1, "divers reached the surface")
			finish()],
	]


func _setup_eat() -> void:
	var fl := _reef_point(100.0, 10.0)
	build(fl, 120.0)
	group = _spawn_group(100.0, 2)
	var a: Vector3 = group.get("anchor")
	look(a + Vector3(6, 2, 6), a)
	var victim: Array = []
	_steps = [
		[0.8, func() -> void:
			var d: Node3D = get_tree().get_nodes_in_group(&"diver")[0]
			victim.append(d)
			shark.global_position = d.global_position + Vector3(0, 0, 2.2)
			shark.look_at(d.global_position, Vector3.UP)
			var r := shark.bite()
			check(r.get("kind", &"") == &"diver", "bite eats a diver (kind diver)")
			check(d.call("get_state_name") == "grabbed", "diver grabbed by the mouth")],
		[1.5, func() -> void:
			var d: Node3D = victim[0]
			check(is_instance_valid(d) and d.global_position.distance_to(shark.get_mouth_node().global_position) < 0.2, "diver attached to the mouth")],
		[2.4, func() -> void:
			check(not is_instance_valid(victim[0]), "diver gone after the grab")
			check(_alerts >= 1, "group alerted by the attack")
			finish()],
	]


# ------------------------------------------------------------------ manager

func _setup_manager() -> void:
	var fl := _reef_point(110.0)
	build(fl, 100.0)
	shark.global_position = Vector3(fl.x, fl.y + 5.0, fl.z)
	look(shark.global_position + Vector3(0, 3, -8), shark.global_position)
	GameSettings.quality = GameSettings.Quality.MEDIUM
	manager = MANAGER_SCENE.instantiate()
	add_child(manager)
	manager.call("on_game_ready", {"player": shark})
	_steps = [
		[12.0, func() -> void:
			var subs := get_tree().get_nodes_in_group(&"submarine").size()
			var groups: Array = manager.get("groups")
			check(subs == 1, "1 submarine on MEDIUM (got %d)" % subs)
			check(groups.size() >= 2, "≥ 2 diver groups (got %d)" % groups.size())
			GameSettings.set_quality(GameSettings.Quality.HIGH)],
		[22.0, func() -> void:
			var subs := get_tree().get_nodes_in_group(&"submarine").size()
			check(subs == 2, "2 submarines on HIGH (got %d)" % subs)
			check(SubLightsCount() <= int(GameSettings.get_q("max_local_lights")), "light budget respected")
			finish()],
	]
