extends "res://boats/tests/test_env.gd"
## Module-4 boat test: close-ups of every boat type, a breach ram, sinking,
## police shooting and the boat manager. Optional user arg: "manager" runs only
## the boat manager + wanted system around a dummy player.

const BOAT_SCENE := preload("res://boats/boat.tscn")
const MANAGER_SCENE := preload("res://boats/boat_manager.tscn")
const Dummy := preload("res://boats/tests/dummy_player.gd")

var t := 0.0
var _step := 0
var _c := Vector3(0, 0, 130)
var boats := {}
var player: CharacterBody3D
var _steps: Array = []


func _ready() -> void:
	build(_c)
	player = Dummy.new()
	add_child(player)
	player.global_position = _c + Vector3(0, -9, -30)
	if "manager" in OS.get_cmdline_user_args():
		_manager_test()
		return
	var types := [&"rowboat", &"speedboat", &"yacht", &"police"]
	for i in types.size():
		var b := BOAT_SCENE.instantiate() as RigidBody3D
		b.set("boat_type", types[i])
		b.set("ai_enabled", false)
		b.position = _c + Vector3(-21 + i * 14, 0, 0)
		b.rotation.y = 0.5
		add_child(b)
		boats[types[i]] = b
	look(_c + Vector3(-14, 3.2, 11), _c + Vector3(-14, 0.4, 0))
	_steps = [
		[2.0, func(): look(_c + Vector3(7.5, 4.0, 13), _c + Vector3(7.5, 0.8, 0))],
		[3.5, func():
			look(_c + Vector3(-9, 5, 16), _c + Vector3(-7, 0, 0))
			player.global_position = boats[&"speedboat"].global_position + Vector3(-12, -1.0, 6)
			player.scripted_velocity = Vector3(9, 7, -4.5)
			player.use_gravity = true],
		[6.0, func():
			player.use_gravity = false
			player.scripted_velocity = Vector3.ZERO
			player.global_position = _c + Vector3(0, -12, 40)
			boats[&"yacht"].call("apply_damage", 1000.0, player, boats[&"yacht"].global_position + Vector3(1, 0.5, 0))
			look(_c + Vector3(0, 6, 22), _c + Vector3(0, 0, 0))],
		[10.0, func():
			for i in 4:
				GameState.register_kill(&"human", _c, 100)
			player.global_position = boats[&"police"].global_position + Vector3(-6, -0.3, 22)
			player.scripted_velocity = Vector3(2.5, 0, 0)
			look(boats[&"police"].global_position + Vector3(-14, 6, 24), boats[&"police"].global_position + Vector3(-2, 0.5, 10))],
		[13.5, func():
			print("TEST player damage taken by police: ", player.damage_taken, " wanted=", GameState.wanted_level)
			for k in boats:
				var b = boats[k]
				if is_instance_valid(b):
					print("TEST ", k, " hp=", b.hp, " dead=", b.is_dead(), " y=", snappedf(b.global_position.y, 0.01), " up=", snappedf(b.global_transform.basis.y.y, 0.01))],
	]


func _manager_test() -> void:
	var m := MANAGER_SCENE.instantiate()
	add_child(m)
	player.global_position = Vector3(0, -2, 60)
	_steps = [
		[2.0, func():
			for i in 5:
				GameState.register_kill(&"human", player.global_position, 100)],
		[9.0, func():
			print("TEST manager civilians=", m.get_civilians().size(), " police=", m.get_police().size(), " wanted=", GameState.wanted_level,
				" fishing=", m.get_fishing_boats().size())
			player.global_position = Vector3(0, -2, 235)],
		[13.0, func():
			print("TEST manager deep: fishing=", m.get_fishing_boats().size(), " research=", m.get_research_vessels().size())],
	]


func _process(delta: float) -> void:
	t += delta
	while _step < _steps.size() and t >= float(_steps[_step][0]):
		(_steps[_step][1] as Callable).call()
		_step += 1
