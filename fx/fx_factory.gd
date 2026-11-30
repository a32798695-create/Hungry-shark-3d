extends RefCounted
## Builds the GPU particle emitters / materials used by the FX autoload.
## All particle "textures" are procedural (shapes computed in the billboard shader,
## colour ramps from GradientTexture1D, size curves from CurveTexture).

const SPRAY_SHADER := preload("res://fx/shaders/spray.gdshader")
const BUBBLE_SHADER := preload("res://fx/shaders/bubbles.gdshader")
const DEBRIS_SHADER := preload("res://fx/shaders/debris.gdshader")
const BB_MIX := preload("res://fx/shaders/billboard_mix.gdshader")
const BB_ADD := preload("res://fx/shaders/billboard_add.gdshader")

enum Shape { SOFT, PUFF, BUBBLE, DROPLET, FLARE }

static var _draw_cache: Dictionary = {}
static var _debris_mesh: BoxMesh = null


## Camera-facing quad with one of the procedural shapes. Cached per parameter set.
static func billboard_mesh(shape: int, additive: bool, emission: float = 1.0, softness: float = 1.5,
		depth_darken: float = 0.6, tint: Color = Color.WHITE, near_fade: float = 1.6, sparkle: float = 0.0) -> QuadMesh:
	var key := "%d|%s|%.2f|%.2f|%.2f|%s|%.2f|%.2f" % [shape, additive, emission, softness, depth_darken, tint.to_html(), near_fade, sparkle]
	if _draw_cache.has(key):
		return _draw_cache[key]
	var mat := ShaderMaterial.new()
	mat.shader = BB_ADD if additive else BB_MIX
	mat.set_shader_parameter(&"shape", shape)
	mat.set_shader_parameter(&"emission", emission)
	mat.set_shader_parameter(&"softness", softness)
	mat.set_shader_parameter(&"depth_darken", depth_darken)
	mat.set_shader_parameter(&"tint", tint)
	mat.set_shader_parameter(&"near_fade", near_fade)
	mat.set_shader_parameter(&"sparkle", sparkle)
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = mat
	_draw_cache[key] = q
	return q


static func debris_mesh() -> BoxMesh:
	if _debris_mesh == null:
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.85
		_debris_mesh = BoxMesh.new()
		_debris_mesh.size = Vector3.ONE
		_debris_mesh.material = m
	return _debris_mesh


static func emitter(amount: int, lifetime: float, process: Material, draw: Mesh,
		explosiveness: float = 1.0, one_shot: bool = true) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	p.one_shot = one_shot
	p.explosiveness = explosiveness
	p.emitting = false
	p.process_material = process
	p.draw_pass_1 = draw
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-14.0, -10.0, -14.0), Vector3(28.0, 28.0, 28.0))
	p.fixed_fps = 30
	p.visible = false
	return p


static func shader_material(shader: Shader, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


static func gradient(colors: Array, offsets: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	var t := GradientTexture1D.new()
	t.gradient = g
	t.width = 64
	return t


## Points are Vector2(offset 0..1, value 0..1).
static func curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for pt in points:
		c.add_point(pt)
	var t := CurveTexture.new()
	t.curve = c
	t.width = 64
	return t


## Soft billboard puffs (mist, smoke, fire, blood cloud, sand).
static func puff_material(o: Dictionary) -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = float(o.get("radius", 0.4))
	m.direction = o.get("direction", Vector3.UP)
	m.spread = float(o.get("spread", 180.0))
	m.initial_velocity_min = float(o.get("vel_min", 0.5))
	m.initial_velocity_max = float(o.get("vel_max", 1.5))
	m.gravity = o.get("gravity", Vector3.ZERO)
	m.damping_min = float(o.get("damping", 0.5))
	m.damping_max = float(o.get("damping", 0.5)) * 1.3
	m.scale_min = float(o.get("scale_min", 0.5))
	m.scale_max = float(o.get("scale_max", 1.0))
	m.scale_curve = curve(o.get("scale_curve", [Vector2(0.0, 0.5), Vector2(1.0, 1.0)]))
	m.color_ramp = gradient(o.get("colors", [Color.WHITE, Color(1, 1, 1, 0)]), o.get("offsets", [0.0, 1.0]))
	m.angle_min = -180.0
	m.angle_max = 180.0
	var spin := float(o.get("spin", 40.0))
	m.angular_velocity_min = -spin
	m.angular_velocity_max = spin
	return m


## Emitters by kind. `q` = particle quality multiplier.
static func create(kind: StringName, q: float) -> GPUParticles3D:
	var e: GPUParticles3D = null
	match kind:
		&"spray":
			# v1.1: translucent, sparkling droplets (they used to be opaque white).
			e = emitter(_n(60, q), 1.7, shader_material(SPRAY_SHADER, {
				"color_a": Color(0.94, 0.98, 1.0, 0.6), "color_b": Color(0.7, 0.88, 1.0, 0.45),
				"speed_min": 3.5, "speed_max": 9.5, "spread": 0.6, "emit_radius": 0.5,
				"gravity": 11.0, "drag": 0.4, "size_min": 0.07, "size_max": 0.2,
			}), billboard_mesh(Shape.DROPLET, false, 1.15, 1.0, 0.25, Color.WHITE, 2.2, 1.0))
		&"column":
			e = emitter(_n(14, q), 1.0, shader_material(SPRAY_SHADER, {
				"color_a": Color(0.95, 0.98, 1.0, 0.6), "color_b": Color(0.8, 0.92, 1.0, 0.5),
				"speed_min": 3.0, "speed_max": 6.5, "spread": 0.12, "emit_radius": 0.08,
				"gravity": 12.0, "drag": 0.3, "size_min": 0.05, "size_max": 0.11,
			}), billboard_mesh(Shape.DROPLET, false, 1.15, 1.0, 0.25, Color.WHITE, 2.2, 1.0))
		&"mist":
			# v1.1: few, small, faint puffs that fade near the camera.
			e = emitter(_n(5, q), 1.3, puff_material({
				"radius": 0.5, "spread": 70.0, "vel_min": 0.6, "vel_max": 2.0,
				"gravity": Vector3(0, -0.8, 0), "damping": 1.4, "scale_min": 0.8, "scale_max": 1.5,
				"scale_curve": [Vector2(0, 0.4), Vector2(1, 1)],
				"colors": [Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.16), Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.0)],
				"offsets": [0.0, 0.12, 0.45, 1.0],
			}), billboard_mesh(Shape.PUFF, false, 1.0, 1.5, 0.3, Color.WHITE, 4.0), 0.9)
		&"bubbles":
			e = emitter(_n(30, q), 3.6, shader_material(BUBBLE_SHADER, {}),
				billboard_mesh(Shape.BUBBLE, false, 1.0, 1.5, 0.35), 0.75)
		&"blood_cloud":
			e = emitter(_n(14, q), 4.0, puff_material({
				"radius": 0.35, "spread": 180.0, "vel_min": 0.15, "vel_max": 0.7,
				"gravity": Vector3(0, 0.12, 0), "damping": 0.6, "scale_min": 0.9, "scale_max": 1.8,
				"scale_curve": [Vector2(0, 0.35), Vector2(0.4, 0.8), Vector2(1, 1)],
				"colors": [Color(0.45, 0.02, 0.03, 0.0), Color(0.42, 0.02, 0.03, 0.75), Color(0.3, 0.0, 0.02, 0.45), Color(0.2, 0.0, 0.02, 0.0)],
				"offsets": [0.0, 0.08, 0.5, 1.0], "spin": 15.0,
			}), billboard_mesh(Shape.PUFF, false, 1.0, 1.5, 0.45), 0.8)
		&"blood_spray":
			e = emitter(_n(26, q), 1.2, shader_material(SPRAY_SHADER, {
				"color_a": Color(0.75, 0.03, 0.05, 0.95), "color_b": Color(0.5, 0.0, 0.02, 0.9),
				"speed_min": 2.0, "speed_max": 6.0, "spread": 0.9, "up_bias": 0.6, "emit_radius": 0.25,
				"gravity": 10.0, "drag": 0.5, "size_min": 0.05, "size_max": 0.13,
			}), billboard_mesh(Shape.DROPLET, false, 1.0, 1.0, 0.3))
		&"bite_flash":
			e = emitter(2, 0.22, puff_material({
				"radius": 0.01, "vel_min": 0.0, "vel_max": 0.0, "damping": 0.0,
				"scale_min": 2.2, "scale_max": 2.6, "spin": 0.0,
				"scale_curve": [Vector2(0, 0.3), Vector2(0.3, 1.0), Vector2(1, 0.9)],
				"colors": [Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)], "offsets": [0.0, 1.0],
			}), billboard_mesh(Shape.FLARE, true, 1.4, 1.5, 0.2))
		&"bite_chunks":
			e = emitter(_n(14, q), 0.9, shader_material(SPRAY_SHADER, {
				"color_a": Color(1, 0.9, 0.88, 1), "color_b": Color(0.8, 0.15, 0.15, 1),
				"speed_min": 1.5, "speed_max": 4.5, "up_bias": 0.1, "spread": 1.0, "emit_radius": 0.2,
				"gravity": 3.0, "drag": 2.5, "size_min": 0.05, "size_max": 0.12, "kill_in_water": false,
			}), billboard_mesh(Shape.DROPLET, false, 1.0, 1.0, 0.4))
		&"debris":
			e = emitter(_n(22, q), 9.0, shader_material(DEBRIS_SHADER, {}), debris_mesh())
			e.visibility_aabb = AABB(Vector3(-20, -16, -20), Vector3(40, 32, 40))
		&"fire":
			e = emitter(_n(22, q), 0.8, puff_material({
				"radius": 0.6, "spread": 180.0, "vel_min": 1.5, "vel_max": 5.0,
				"gravity": Vector3(0, 4.0, 0), "damping": 3.5, "scale_min": 1.0, "scale_max": 2.2,
				"scale_curve": [Vector2(0, 0.6), Vector2(0.25, 1.0), Vector2(1, 0.2)],
				"colors": [Color(1, 0.82, 0.45, 1), Color(1, 0.45, 0.08, 0.85), Color(0.55, 0.1, 0.02, 0.5), Color(0.15, 0.04, 0.02, 0.0)],
				"offsets": [0.0, 0.3, 0.65, 1.0], "spin": 90.0,
			}), billboard_mesh(Shape.PUFF, true, 1.15, 1.5, 0.0), 0.95)
		&"smoke":
			e = emitter(_n(16, q), 3.6, smoke_process(), billboard_mesh(Shape.PUFF, false, 1.0, 1.5, 0.2), 0.55)
		&"sparks":
			e = emitter(_n(24, q), 1.0, shader_material(SPRAY_SHADER, {
				"color_a": Color(1, 0.9, 0.5, 1), "color_b": Color(1, 0.55, 0.15, 1),
				"speed_min": 5.0, "speed_max": 13.0, "up_bias": 0.45, "spread": 1.0, "emit_radius": 0.3,
				"gravity": 12.0, "drag": 0.6, "size_min": 0.035, "size_max": 0.08,
			}), billboard_mesh(Shape.SOFT, true, 2.2, 0.7, 0.0))
		&"impact_sparks":
			e = emitter(_n(8, q), 0.5, shader_material(SPRAY_SHADER, {
				"color_a": Color(1, 0.9, 0.5, 1), "color_b": Color(1, 0.6, 0.2, 1),
				"speed_min": 3.0, "speed_max": 7.0, "up_bias": 0.3, "spread": 1.0, "emit_radius": 0.05,
				"gravity": 12.0, "drag": 0.5, "size_min": 0.03, "size_max": 0.05, "kill_in_water": false,
			}), billboard_mesh(Shape.SOFT, true, 2.2, 0.7, 0.0))
		&"sand":
			e = emitter(_n(14, q), 1.3, puff_material({
				"radius": 0.45, "spread": 70.0, "vel_min": 1.0, "vel_max": 2.8,
				"gravity": Vector3(0, -3.0, 0), "damping": 2.0, "scale_min": 0.6, "scale_max": 1.2,
				"scale_curve": [Vector2(0, 0.4), Vector2(1, 1)],
				"colors": [Color(0.87, 0.78, 0.6, 0.75), Color(0.87, 0.78, 0.6, 0.0)], "offsets": [0.0, 1.0],
			}), billboard_mesh(Shape.PUFF, false, 1.0, 1.5, 0.0), 0.9)
	if e:
		var pm := e.process_material
		if pm is ParticleProcessMaterial:
			e.set_meta(&"base_scale", Vector2((pm as ParticleProcessMaterial).scale_min, (pm as ParticleProcessMaterial).scale_max))
	return e


static func smoke_process() -> ParticleProcessMaterial:
	return puff_material({
		"radius": 0.7, "spread": 35.0, "vel_min": 1.2, "vel_max": 3.2,
		"gravity": Vector3(0, 1.0, 0), "damping": 0.8, "scale_min": 1.4, "scale_max": 2.8,
		"scale_curve": [Vector2(0, 0.35), Vector2(1, 1)],
		"colors": [Color(0.1, 0.09, 0.09, 0.0), Color(0.13, 0.12, 0.11, 0.75), Color(0.3, 0.29, 0.28, 0.45), Color(0.45, 0.45, 0.45, 0.0)],
		"offsets": [0.0, 0.12, 0.6, 1.0], "spin": 25.0,
	})


## Looping smoke column for a damaged boat (caller adds it as a child).
static func looping_smoke(q: float, strength: float = 1.0) -> GPUParticles3D:
	var pm := puff_material({
		"radius": 0.25, "spread": 20.0, "vel_min": 1.0, "vel_max": 2.2,
		"gravity": Vector3(0.4, 1.3, 0.0), "damping": 0.5, "scale_min": 0.7 * strength, "scale_max": 1.6 * strength,
		"scale_curve": [Vector2(0, 0.3), Vector2(1, 1)],
		"colors": [Color(0.08, 0.075, 0.07, 0.0), Color(0.12, 0.11, 0.1, 0.7), Color(0.32, 0.31, 0.3, 0.35), Color(0.45, 0.45, 0.45, 0.0)],
		"offsets": [0.0, 0.1, 0.6, 1.0], "spin": 20.0,
	})
	var e := emitter(_n(14, q), 3.2, pm, billboard_mesh(Shape.PUFF, false, 1.0, 1.5, 0.2), 0.0, false)
	e.visible = true
	e.emitting = true
	return e


## Looping flames (burning engine).
static func looping_fire(q: float, strength: float = 1.0) -> GPUParticles3D:
	var pm := puff_material({
		"radius": 0.2, "spread": 25.0, "vel_min": 0.8, "vel_max": 2.0,
		"gravity": Vector3(0, 2.5, 0), "damping": 1.5, "scale_min": 0.5 * strength, "scale_max": 1.0 * strength,
		"scale_curve": [Vector2(0, 0.7), Vector2(0.3, 1.0), Vector2(1, 0.1)],
		"colors": [Color(1, 0.95, 0.7, 1), Color(1, 0.55, 0.12, 0.9), Color(0.6, 0.1, 0.02, 0.0)],
		"offsets": [0.0, 0.4, 1.0], "spin": 60.0,
	})
	var e := emitter(_n(16, q), 0.7, pm, billboard_mesh(Shape.PUFF, true, 1.8, 1.5, 0.0), 0.0, false)
	e.visible = true
	e.emitting = true
	return e


static func _n(base: int, q: float) -> int:
	return maxi(2, int(round(float(base) * q)))
