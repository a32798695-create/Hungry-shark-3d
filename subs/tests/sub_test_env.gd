extends Node3D
## Underwater test environment for the subs module: dark-blue fog, dim sun, a terrain
## patch built from WorldInfo heights, the water surface seen from below and a camera.

var camera: Camera3D


func build(center: Vector3, size: float = 140.0) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.1, 0.15)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.2, 0.38, 0.45)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.03, 0.16, 0.22)
	env.fog_density = 0.022
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62, -30, 0)
	sun.light_energy = 0.55
	sun.light_color = Color(0.6, 0.85, 1.0)
	add_child(sun)
	_build_terrain(center, size)
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size * 2.0, size * 2.0)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.35, 0.65, 0.75, 0.75)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	wm.emission_enabled = true
	wm.emission = Color(0.1, 0.3, 0.38)
	pm.material = wm
	water.mesh = pm
	water.position = Vector3(center.x, 0.0, center.z)
	add_child(water)
	camera = Camera3D.new()
	camera.far = 400.0
	camera.fov = 62.0
	add_child(camera)
	camera.make_current()


func _build_terrain(center: Vector3, size: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 2.0
	var n := int(size / step)
	var x0 := center.x - size * 0.5
	var z0 := center.z - size * 0.5
	for i in n:
		for j in n:
			var xa := x0 + i * step
			var za := z0 + j * step
			var quad := [Vector2(xa, za), Vector2(xa + step, za), Vector2(xa + step, za + step), Vector2(xa, za + step)]
			for k in [0, 1, 2, 0, 2, 3]:
				var q: Vector2 = quad[k]
				var h := WorldInfo.get_terrain_height(q.x, q.y)
				var t := clampf(-h / 40.0, 0.0, 1.0)
				st.set_color(Color(0.62, 0.56, 0.42).lerp(Color(0.25, 0.3, 0.3), t))
				st.set_normal(WorldInfo.get_terrain_normal(q.x, q.y))
				st.add_vertex(Vector3(q.x, h, q.y))
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)


func look(from: Vector3, at: Vector3) -> void:
	camera.global_position = from
	camera.look_at(at, Vector3.UP)
