extends Node3D
## Camera-relative underwater effects: full-screen post shader, god rays and marine snow.
## Driven by world.gd / menu_scene.gd via update_camera().
## v1.1: god rays fade out and the vignette deepens with WorldInfo.cave_darkness.

const POST_SHADER := preload("res://world/shaders/underwater_post.gdshader")
const RAYS_SHADER := preload("res://world/shaders/god_rays.gdshader")

const SHAFTS := 26
const TILE := 70.0

var post_layer: CanvasLayer
var post_rect: ColorRect
var post_material: ShaderMaterial
var rays: MeshInstance3D
var rays_material: ShaderMaterial
var snow: GPUParticles3D
## Inside-out sphere just inside the camera far plane: fogged like any geometry, so the
## background never shows a brighter band between the surface and the seabed.
var fog_dome: MeshInstance3D
var fog_dome_material: StandardMaterial3D
var god_rays_enabled := true
var particle_scale := 1.0
var underwater := false


func _ready() -> void:
	_build_post()
	_build_rays()
	_build_snow()
	_build_fog_dome()
	_set_visible(false)


func _build_post() -> void:
	post_layer = CanvasLayer.new()
	post_layer.name = "UnderwaterPost"
	post_layer.layer = -5
	add_child(post_layer)
	post_rect = ColorRect.new()
	post_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_material = ShaderMaterial.new()
	post_material.shader = POST_SHADER
	post_rect.material = post_material
	post_layer.add_child(post_rect)


func _build_rays() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var seg := 5
	for s in SHAFTS:
		var anchor := Vector2(rng.randf() * TILE, rng.randf() * TILE)
		var c := Color(rng.randf_range(0.8, 3.2), rng.randf(), rng.randf_range(0.55, 1.15), 1.0)
		var base := verts.size()
		for k in seg + 1:
			var along := float(k) / seg
			for side in [-1.0, 1.0]:
				verts.append(Vector3(side, along, 0.0))
				cols.append(c)
				uv2.append(anchor)
		for k in seg:
			var a := base + k * 2
			idx.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.custom_aabb = AABB(Vector3(-5000, -200, -5000), Vector3(10000, 400, 10000))
	rays_material = ShaderMaterial.new()
	rays_material.shader = RAYS_SHADER
	rays_material.set_shader_parameter("tile", TILE)
	rays = MeshInstance3D.new()
	rays.name = "GodRays"
	rays.mesh = m
	rays.material_override = rays_material
	rays.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rays.extra_cull_margin = 16384.0
	add_child(rays)


func _build_snow() -> void:
	snow = GPUParticles3D.new()
	snow.name = "MarineSnow"
	snow.lifetime = 9.0
	snow.preprocess = 9.0
	snow.local_coords = false
	snow.visibility_aabb = AABB(Vector3(-30, -20, -30), Vector3(60, 40, 60))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(20.0, 12.0, 20.0)
	pm.direction = Vector3(0.2, -1.0, 0.1)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.03
	pm.initial_velocity_max = 0.22
	pm.gravity = Vector3(0.0, -0.05, 0.0)
	pm.scale_min = 0.4
	pm.scale_max = 1.5
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.15, Color(1, 1, 1, 1))
	fade.add_point(0.85, Color(1, 1, 1, 1))
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	snow.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.85, 0.96, 1.0, 0.55)
	q.material = mat
	snow.draw_pass_1 = q
	add_child(snow)
	set_particle_scale(particle_scale)


func _build_fog_dome() -> void:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 24
	sm.rings = 12
	sm.flip_faces = true
	fog_dome_material = StandardMaterial3D.new()
	fog_dome_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fog_dome_material.albedo_color = Color(0.07, 0.46, 0.54)
	fog_dome = MeshInstance3D.new()
	fog_dome.name = "FogDome"
	fog_dome.mesh = sm
	fog_dome.material_override = fog_dome_material
	fog_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fog_dome.extra_cull_margin = 16384.0
	add_child(fog_dome)


func set_particle_scale(s: float) -> void:
	particle_scale = s
	if snow:
		snow.amount = maxi(16, int(240.0 * s))


func set_god_rays_enabled(on: bool) -> void:
	god_rays_enabled = on
	if rays:
		rays.visible = underwater and on


## sun_dir: direction the sunlight travels (DirectionalLight3D -Z).
func update_camera(cam_pos: Vector3, is_under: bool, depth_factor: float, tint: Color, sun_dir: Vector3) -> void:
	if is_under != underwater:
		underwater = is_under
		_set_visible(underwater)
	if not underwater:
		return
	var dk := clampf(WorldInfo.cave_darkness, 0.0, 1.0)
	post_material.set_shader_parameter("depth_factor", maxf(depth_factor, dk * 0.85))
	post_material.set_shader_parameter("tint", tint.lightened(0.45 * (1.0 - dk * 0.6)))
	snow.global_position = cam_pos
	var cam := get_viewport().get_camera_3d()
	var far := cam.far if cam else 300.0
	fog_dome.global_position = cam_pos
	fog_dome.scale = Vector3.ONE * far * 0.93
	fog_dome_material.albedo_color = tint
	# Refract the sun direction into the water (Snell: horizontal part / 1.33).
	var d := sun_dir.normalized()
	var refr := Vector3(d.x / 1.33, d.y, d.z / 1.33).normalized()
	rays_material.set_shader_parameter("light_dir", refr)
	rays_material.set_shader_parameter("intensity", (0.32 * (1.0 - smoothstep(4.0, 45.0, -cam_pos.y)) + 0.04) * (1.0 - dk))
	if rays:
		rays.visible = god_rays_enabled and dk < 0.97
	rays_material.set_shader_parameter("ray_color", Color(0.62, 0.95, 1.0).lerp(Color(0.3, 0.55, 0.9), depth_factor))


func _set_visible(v: bool) -> void:
	if post_layer:
		post_layer.visible = v
	if rays:
		rays.visible = v and god_rays_enabled
	if snow:
		snow.visible = v
		snow.emitting = v
	if fog_dome:
		fog_dome.visible = v
