extends RefCounted
## Particle factories for the subs module (bubbles, underwater smoke, sparks).
## Process / draw resources are created once and shared; only the GPUParticles3D
## nodes are per owner. Amounts scale with GameSettings "particles".

const BILLBOARD_SHADER := preload("res://subs/shaders/particle_billboard.gdshader")

static var _cache: Dictionary = {}


static func quality() -> float:
	return clampf(float(GameSettings.get_q("particles", 1.0)), 0.2, 1.5)


static func _draw_mesh(style: int, size: float, tint: Color) -> QuadMesh:
	var key := "draw_%d" % style
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = BILLBOARD_SHADER
	m.set_shader_parameter(&"style", style)
	m.set_shader_parameter(&"tint", tint)
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = m
	_cache[key] = q
	return q


static func _ramp(colors: Array, offsets: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	g.offsets = PackedFloat32Array(offsets)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


static func _curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	c.max_value = 4.0
	for p in points:
		c.add_point(p)
	var t := CurveTexture.new()
	t.curve = c
	return t


static func _bubble_process() -> ParticleProcessMaterial:
	if _cache.has("p_bubble"):
		return _cache["p_bubble"]
	var p := ParticleProcessMaterial.new()
	p.direction = Vector3(0, 1, 0)
	p.spread = 35.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 1.0
	p.gravity = Vector3(0, 2.6, 0)
	p.damping_min = 1.2
	p.damping_max = 2.0
	p.scale_min = 0.35
	p.scale_max = 1.0
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.12
	p.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)], [0.0, 0.08, 0.8, 1.0])
	p.scale_curve = _curve([Vector2(0, 0.6), Vector2(1, 1.3)])
	p.turbulence_enabled = false
	_cache["p_bubble"] = p
	return p


## Continuous world-space bubble stream; control the rate with amount_ratio / emitting.
static func bubble_stream(amount: int, lifetime: float = 2.6) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.amount = maxi(2, int(round(float(amount) * quality())))
	e.lifetime = lifetime
	e.local_coords = false
	e.process_material = _bubble_process()
	e.draw_pass_1 = _draw_mesh(0, 0.13, Color(0.8, 0.95, 1.0))
	e.visibility_aabb = AABB(Vector3(-6, -3, -6), Vector3(12, 14, 12))
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.randomness = 0.6
	return e


static func _smoke_process() -> ParticleProcessMaterial:
	if _cache.has("p_smoke"):
		return _cache["p_smoke"]
	var p := ParticleProcessMaterial.new()
	p.direction = Vector3(0, 1, 0)
	p.spread = 25.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.6
	p.gravity = Vector3(0, 0.35, 0)
	p.damping_min = 0.3
	p.damping_max = 0.6
	p.scale_min = 0.7
	p.scale_max = 1.3
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.color_ramp = _ramp([Color(0.2, 0.2, 0.2, 0.0), Color(0.16, 0.16, 0.15, 0.75), Color(0.12, 0.13, 0.13, 0.45), Color(0.1, 0.12, 0.13, 0.0)], [0.0, 0.1, 0.6, 1.0])
	p.scale_curve = _curve([Vector2(0, 0.4), Vector2(1, 2.4)])
	_cache["p_smoke"] = p
	return p


## Looping dark underwater smoke plume (damaged hull). Child of the damaged object.
static func smoke(strength: float = 1.0) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.amount = maxi(4, int(round(18.0 * quality() * strength)))
	e.lifetime = 4.5
	e.local_coords = false
	e.process_material = _smoke_process()
	e.draw_pass_1 = _draw_mesh(1, 1.6, Color(0.22, 0.22, 0.21))
	e.visibility_aabb = AABB(Vector3(-8, -3, -8), Vector3(16, 16, 16))
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return e


static func _spark_process() -> ParticleProcessMaterial:
	if _cache.has("p_spark"):
		return _cache["p_spark"]
	var p := ParticleProcessMaterial.new()
	p.direction = Vector3(0, 1, 0)
	p.spread = 80.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 6.5
	p.gravity = Vector3(0, -2.0, 0)
	p.damping_min = 5.0
	p.damping_max = 8.0
	p.scale_min = 0.4
	p.scale_max = 1.0
	p.color_ramp = _ramp([Color(1.0, 0.95, 0.6, 1.0), Color(1.0, 0.55, 0.12, 1.0), Color(0.8, 0.2, 0.05, 0.0)], [0.0, 0.4, 1.0])
	_cache["p_spark"] = p
	return p


## One-shot spark burst; reposition and call restart() for every hit.
static func sparks() -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.amount = maxi(6, int(round(26.0 * quality())))
	e.lifetime = 0.55
	e.one_shot = true
	e.explosiveness = 0.95
	e.emitting = false
	e.local_coords = false
	e.process_material = _spark_process()
	e.draw_pass_1 = _draw_mesh(2, 0.12, Color(1.0, 0.7, 0.3))
	e.visibility_aabb = AABB(Vector3(-4, -4, -4), Vector3(8, 8, 8))
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return e
