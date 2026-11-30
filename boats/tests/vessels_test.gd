extends "res://boats/tests/test_env.gd"
## v1.1 vessels test: fishing trawler + research vessel close-ups, fishermen panic
## (rods dropped, motor cranked, flee), net tearing (fish escape), photos + research
## buoys, hull attack → siren + ultrasonic pulses, buoy destroyed, both sink.
## Prints TEST lines; render with --write-movie to look at the frames.

const BOAT_SCENE := preload("res://boats/boat.tscn")
const Dummy := preload("res://boats/tests/dummy_player.gd")

var t := 0.0
var _step := 0
var _c := Vector3(0, 0, 260)
var fishing: RigidBody3D
var research: RigidBody3D
var player: CharacterBody3D
var counts := {"net_torn": 0, "fish_released": 0, "photos": 0, "buoys_destroyed": 0, "pulses": 0, "sunk": 0, "panicked": 0}
var _steps: Array = []
var _cranks_seen: int = 0


func _ready() -> void:
	build(_c)
	player = Dummy.new()
	add_child(player)
	player.global_position = _c + Vector3(0, -30, -90)
	EventBus.net_torn.connect(func(_p: Vector3, n: int) -> void:
		counts["net_torn"] += 1
		counts["fish_released"] += n)
	EventBus.shark_photographed.connect(func(_p: Vector3) -> void: counts["photos"] += 1)
	EventBus.buoy_destroyed.connect(func(_p: Vector3) -> void: counts["buoys_destroyed"] += 1)
	EventBus.sonic_pulse.connect(func(_o: Vector3, r: float, s: float) -> void:
		counts["pulses"] += 1
		print("TEST sonic_pulse radius=", r, " strength=", s))
	EventBus.boat_sunk.connect(func(_b: Node3D, _p: Vector3, _pol: bool) -> void: counts["sunk"] += 1)
	EventBus.human_panicked.connect(func(_p: Vector3) -> void: counts["panicked"] += 1)
	fishing = _spawn(&"fishing", _c + Vector3(-16, 0, 0), 0.9)
	research = _spawn(&"research", _c + Vector3(18, 0, 14), -0.5)
	var fp := fishing.global_position
	var rp := research.global_position
	look(fp + Vector3(7.5, 3.2, 8.5), fp + Vector3(0, 1.0, 0.5))
	_steps = [
		[3.0, func(): look(rp + Vector3(-17, 7, 15), rp + Vector3(0, 2.5, 0))],
		[6.0, func():
			look(fp + Vector3(-9, 4.5, 9), fp + Vector3(0, 0.8, 0))
			player.global_position = fp + Vector3(-9, -0.6, 7)
			player.scripted_velocity = Vector3(1.0, 0, -0.6)],
		[9.0, func():
			var net: Node3D = fishing.get_node("Net")
			print("TEST fishing phase=", fishing.crew.call("get_phase_name"), " cranks=", fishing.crew.get("crank_attempts"),
				" engine=", fishing.call("is_engine_running"), " fish_in_net=", net.call("get_fish_left"))
			net.call("apply_damage", 18.0, player, net.global_position + Vector3(0.5, 0.3, 0))],
		[10.5, func():
			var net: Node3D = fishing.get_node("Net")
			net.call("apply_damage", 30.0, player, net.global_position + Vector3(-0.4, -0.6, 0.6))
			print("TEST net after tear: fish_left=", net.call("get_fish_left"), " dead=", net.call("is_dead"))],
		[12.0, func():
			print("TEST fishing state=", fishing.call("get_state_name"), " phase=", fishing.crew.call("get_phase_name"),
				" cranks=", fishing.crew.get("crank_attempts"), " engine=", fishing.call("is_engine_running"))
			player.scripted_velocity = Vector3.ZERO
			player.global_position = research.global_position + Vector3(-16, -1.0, 10)
			look(research.global_position + Vector3(-24, 6, 20), research.global_position + Vector3(-6, 1.5, 6))],
		[18.0, func():
			print("TEST research photos=", research.crew.get("photos_taken"), " buoys=", research.crew.get("buoys_dropped"))
			research.call("apply_damage", 60.0, player, research.global_position + Vector3(-2.5, 0.2, 0))
			look(research.global_position + Vector3(-34, 14, 30), research.global_position + Vector3(0, -1, 0))],
		[24.0, func():
			var bs := get_tree().get_nodes_in_group(&"research_buoy")
			print("TEST research alarm=", research.crew.call("is_alarm_active"), " pulses=", research.crew.get("pulses"), " buoys_alive=", bs.size())
			if bs.size() > 0:
				look((bs[0] as Node3D).global_position + Vector3(-3, 2, 4), (bs[0] as Node3D).global_position + Vector3(0, 0.6, 0))
				(bs[0] as Node).call("apply_damage", 30.0, player, (bs[0] as Node3D).global_position)],
		[26.0, func():
			if is_instance_valid(fishing):
				look(fishing.global_position + Vector3(-12, 5, 12), fishing.global_position)
				fishing.call("apply_damage", 1000.0, player, fishing.global_position + Vector3(1, 0.5, 0))],
		[31.0, func():
			if is_instance_valid(research):
				look(research.global_position + Vector3(-30, 9, 26), research.global_position)
				research.call("apply_damage", 5000.0, player, research.global_position + Vector3(2, 0.5, 0))],
		[38.0, func():
			var overboard := 0
			for h in get_tree().get_nodes_in_group(&"human"):
				if (h as Node).get("mode") == &"overboard" or (h as Node).get("mode") == &"swim":
					overboard += 1
			print("TEST counts ", counts, " overboard=", overboard)
			print("TEST_DONE")
			get_tree().quit()],
	]


func _spawn(type: StringName, p: Vector3, yaw: float) -> RigidBody3D:
	var b := BOAT_SCENE.instantiate() as RigidBody3D
	b.set("boat_type", type)
	b.set("anchored", true)
	b.position = p
	b.rotation.y = yaw
	add_child(b)
	return b


func _process(delta: float) -> void:
	t += delta
	while _step < _steps.size() and t >= float(_steps[_step][0]):
		(_steps[_step][1] as Callable).call()
		_step += 1
