extends Node3D
## Megalodon model close-up (with a 4.5 m player shark for scale).
## Env: MEGA_VIEW = three_q (default) | side | front | below | top | mouth | fin
##      MEGA_WOUNDS = 0..1 (fresh battle damage), MEGA_MOUTH = 0..1 (fixed jaw opening, else animated)

const MegalodonVisual = preload("res://boss/megalodon_visual.gd")
const SharkVisualScene = preload("res://player/shark_visual.tscn")

var _mega: Node3D
var _cam: Camera3D
var _t := 0.0
var _view := "three_q"
var _mouth := -1.0
var _L := 13.5


func _ready() -> void:
	_view = OS.get_environment("MEGA_VIEW")
	if _view == "":
		_view = "three_q"
	var mo := OS.get_environment("MEGA_MOUTH")
	if mo != "":
		_mouth = float(mo)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.16, 0.4, 0.68)
	sm.sky_horizon_color = Color(0.5, 0.7, 0.85)
	sm.ground_bottom_color = Color(0.03, 0.14, 0.22)
	sm.ground_horizon_color = Color(0.22, 0.42, 0.52)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 38, 0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(120, 120)
	ground.mesh = pm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.62, 0.58, 0.47)
	ground.material_override = gmat
	ground.position.y = -3.6
	add_child(ground)

	_mega = MegalodonVisual.new()
	_mega.set("body_length", _L)
	add_child(_mega)
	var w := OS.get_environment("MEGA_WOUNDS")
	if w != "":
		_mega.call("set_wounds", float(w))
	_mega.call("set_swim", 0.8)

	var shark := SharkVisualScene.instantiate()
	shark.set("body_length", 4.5)
	shark.position = Vector3(5.5, -1.2, -3.0)
	shark.rotation_degrees.y = 15.0
	add_child(shark)

	if _view == "fin":
		# Surface shot: the dorsal fin cutting a flat water plane.
		var water := MeshInstance3D.new()
		var wp := PlaneMesh.new()
		wp.size = Vector2(200, 200)
		water.mesh = wp
		var wm := StandardMaterial3D.new()
		wm.albedo_color = Color(0.06, 0.32, 0.42, 0.88)
		wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wm.roughness = 0.08
		wm.metallic_specular = 0.9
		water.material_override = wm
		add_child(water)
		_mega.position = Vector3(0, -2.0, 0)
		shark.visible = false
		ground.position.y = -30.0

	_cam = Camera3D.new()
	_cam.fov = 50
	add_child(_cam)
	_place_camera()


func _place_camera() -> void:
	match _view:
		"side":
			_cam.position = Vector3(21.0, 0.6, 0.0)
			_cam.look_at(Vector3(0, 0, 0))
		"front":
			_cam.position = Vector3(3.2, 0.4, -12.5)
			_cam.look_at(Vector3(0, -0.4, -5.0))
		"mouth":
			_cam.position = Vector3(1.6, -0.9, -9.6)
			_cam.look_at(Vector3(0, -0.7, -5.4))
		"below":
			_cam.position = Vector3(7.0, -9.0, -2.0)
			_cam.look_at(Vector3(0, 0, -1.0))
		"top":
			_cam.position = Vector3(0.01, 20.0, 0.0)
			_cam.look_at(Vector3(0, 0, 0))
		"fin":
			_cam.position = Vector3(26.0, 2.2, -20.0)
			_cam.look_at(Vector3(0, 0.6, 0))
		_:
			_cam.position = Vector3(13.0, 4.5, -12.0)
			_cam.look_at(Vector3(0, -0.3, -1.0))


func _process(delta: float) -> void:
	_t += delta
	if _mouth >= 0.0:
		_mega.call("set_mouth_open", _mouth)
	else:
		_mega.call("set_mouth_open", clampf(sin(_t * 1.4) * 0.8 + 0.3, 0.0, 1.0))
	_mega.call("set_turn", sin(_t * 0.5) * 0.3)
	if absf(_t - 1.2) < delta * 0.5:
		_mega.call("flash_damage")
