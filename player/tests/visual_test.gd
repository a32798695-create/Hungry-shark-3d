extends Node3D
## Shark model showcase. Env var M2_VIEW = side | front | three_q | all | below (default three_q).

const SharkVisualScene = preload("res://player/shark_visual.tscn")

var _sharks: Array[Node3D] = []
var _cam: Camera3D
var _t := 0.0
var _view := "three_q"


func _ready() -> void:
	_view = OS.get_environment("M2_VIEW")
	if _view == "":
		_view = "three_q"
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.18, 0.42, 0.7)
	sm.sky_horizon_color = Color(0.55, 0.75, 0.9)
	sm.ground_bottom_color = Color(0.05, 0.2, 0.3)
	sm.ground_horizon_color = Color(0.3, 0.5, 0.6)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	ground.mesh = pm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.75, 0.68, 0.52)
	ground.material_override = gmat
	ground.position.y = -1.6
	add_child(ground)

	var species := [&"great_white", &"tiger", &"hammerhead", &"mako"]
	if _view == "all":
		for i in species.size():
			var s := SharkVisualScene.instantiate()
			s.species = species[i]
			s.body_length = 4.5
			s.position = Vector3(0, 0, -6.0 + i * 4.0)
			s.rotation_degrees.y = 90
			add_child(s)
			_sharks.append(s)
	else:
		var sp := OS.get_environment("M2_SPECIES")
		var s := SharkVisualScene.instantiate()
		s.species = StringName(sp) if sp != "" else &"great_white"
		s.body_length = 4.5
		add_child(s)
		_sharks.append(s)
	_cam = Camera3D.new()
	_cam.fov = 45
	add_child(_cam)
	match _view:
		"side":
			_cam.position = Vector3(7.5, 0.3, 0.0)
			_cam.look_at(Vector3(0, 0, 0))
		"front":
			_cam.position = Vector3(1.2, -0.25, -4.2)
			_cam.look_at(Vector3(0, -0.1, -1.6))
		"below":
			_cam.position = Vector3(2.5, -3.5, -1.0)
			_cam.look_at(Vector3(0, 0, -0.5))
		"top":
			_cam.position = Vector3(0.01, 7.0, 0.0)
			_cam.look_at(Vector3(0, 0, 0))
		"all":
			_cam.position = Vector3(15.0, 4.0, 0.0)
			_cam.look_at(Vector3(0, 0, 0))
		_:
			_cam.position = Vector3(4.6, 1.6, -4.4)
			_cam.look_at(Vector3(0, 0, -0.3))
	_cam.make_current()


func _process(delta: float) -> void:
	_t += delta
	for s in _sharks:
		s.call("set_swim", 1.0)
		s.call("set_turn", sin(_t * 0.7) * 0.4)
		if _view == "front":
			s.call("set_mouth_open", 1.0)
		else:
			s.call("set_mouth_open", 0.5 + 0.5 * sin(_t * 2.0))
