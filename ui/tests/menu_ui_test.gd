extends Node3D
## Main-menu UI over a simple 3D backdrop (sky + sea + a swimming shark visual).
## M2_SETTINGS=1 opens the settings panel.

func _ready() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.2, 0.5, 0.85)
	sm.sky_horizon_color = Color(0.7, 0.85, 0.95)
	sky.sky_material = sm
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	add_child(sun)
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	sea.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.55, 0.7)
	mat.roughness = 0.1
	sea.material_override = mat
	add_child(sea)
	var shark: Node3D = load("res://player/shark_visual.tscn").instantiate()
	shark.position = Vector3(6, 0.6, -14)
	shark.rotation_degrees.y = 70
	add_child(shark)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 3, 0)
	cam.rotation_degrees = Vector3(-8, 0, 0)
	add_child(cam)
	cam.make_current()
	var ui: Control = load("res://ui/main_menu_ui.tscn").instantiate()
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(ui)
	if OS.get_environment("M2_SETTINGS") == "1":
		await get_tree().create_timer(0.3).timeout
		ui.call("_open_settings")
