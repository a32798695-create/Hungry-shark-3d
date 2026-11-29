extends Node3D
## Shared environment for module-4 test scenes: sky, sun, simple wavy water, seabed
## and a free camera helper. Centre the scenes around z ≈ 120 (reef, ~15 m deep).

const WATER_SHADER := preload("res://boats/tests/test_water.gdshader")

var camera: Camera3D


func build(center: Vector3 = Vector3(0, 0, 120)) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.25, 0.5, 0.85)
	sm.sky_horizon_color = Color(0.7, 0.82, 0.92)
	sm.ground_bottom_color = Color(0.05, 0.2, 0.3)
	sm.ground_horizon_color = Color(0.5, 0.7, 0.8)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 80.0
	add_child(sun)
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(320, 320)
	pm.subdivide_width = 160
	pm.subdivide_depth = 160
	var mat := ShaderMaterial.new()
	mat.shader = WATER_SHADER
	pm.material = mat
	water.mesh = pm
	water.position = Vector3(center.x, 0, center.z)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	var floor_mi := MeshInstance3D.new()
	var fm := PlaneMesh.new()
	fm.size = Vector2(320, 320)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.55, 0.5, 0.38)
	fm.material = fmat
	floor_mi.mesh = fm
	floor_mi.position = Vector3(center.x, -16, center.z)
	add_child(floor_mi)
	camera = Camera3D.new()
	camera.far = 600.0
	camera.fov = 60.0
	add_child(camera)
	camera.make_current()


func look(from: Vector3, at: Vector3) -> void:
	camera.global_position = from
	camera.look_at(at, Vector3.UP)
