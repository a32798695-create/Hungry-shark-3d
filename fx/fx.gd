extends Node
## Visual effects service (autoload "FX"). OWNED BY MODULE 4 (boats/police/fx).
## Every function is fire-and-forget and safe to call at any time (main menu, no
## camera, paused, during scene changes). Particle amounts scale with
## GameSettings.get_q("particles").
##
## Implementation notes:
##  * Pooled one-shot GPUParticles3D emitters per effect kind, created lazily
##    under a pausable Node3D (effects freeze while the game is paused).
##  * Water-aware particle shaders (spray, bubbles, debris) read the shared wave
##    function, so droplets die when they fall back in, bubbles pop at the surface
##    and debris floats on the waves.
##  * Foam / rings / oil / blood slicks on the surface are one MultiMesh whose
##    vertex shader rides the waves and animates by `wave_time` (CPU only writes
##    an instance when a patch is spawned).
##  * Camera shake writes ONLY Camera3D.h_offset / v_offset.
##  * v1.1: budgeted local lights (register_local_light): distance fade from
##    GameSettings "local_light_distance", at most "max_local_lights" lit at once
##    (nearest / highest priority win), shadows only if "local_light_shadows".
##    Splash mist is sparse and faint, droplets are translucent sparkles, and every
##    billboard particle fades out near the camera so a splash never covers the view.

const Factory := preload("res://fx/fx_factory.gd")
const FOAM_SHADER := preload("res://fx/shaders/surface_foam.gdshader")
const TRACER_SHADER := preload("res://fx/shaders/tracer.gdshader")
const SONIC_SHADER := preload("res://fx/shaders/sonic_ring.gdshader")

const POOL_SIZES := {
	&"spray": 8, &"column": 8, &"mist": 5, &"bubbles": 10, &"blood_cloud": 6, &"blood_spray": 4,
	&"bite_flash": 4, &"bite_chunks": 4, &"debris": 6, &"fire": 3, &"smoke": 3, &"sparks": 3,
	&"impact_sparks": 6, &"sand": 6,
}
const FOAM_INSTANCES := 256
const TRACER_POOL := 16
const MUZZLE_POOL := 8
const LIGHT_POOL := 3
const FLARE_POOL := 4
const SONIC_POOL := 3
const SHAKE_MAX_OFFSET := Vector2(0.55, 0.4)
## Surface patch types for surface_patch().
enum Patch { FOAM, RING, OIL, BLOOD }

var _root: Node3D
var _pools: Dictionary = {}          # kind -> {"items": Array, "next": int}
var _q: float = 1.0
var _last_scene: Node = null

var _foam: MultiMeshInstance3D
var _foam_next: int = 0
var _wake_budget: float = 0.0

var _tracers: Array = []             # {"node": MeshInstance3D, "head", "speed", "seg", "active"}
var _tracer_next: int = 0
var _muzzles: Array = []             # {"node": MeshInstance3D, "t"}
var _muzzle_next: int = 0
var _lights: Array = []              # {"node": OmniLight3D, "t", "dur", "energy"}
var _light_next: int = 0
var _flares: Array = []              # {"node": MeshInstance3D, "t"} white camera flashes
var _flare_next: int = 0
var _sonics: Array = []              # {"node": MeshInstance3D, "t", "dur", "radius"}
var _sonic_next: int = 0
var _local_lights: Array[Light3D] = []
var _ll_timer: float = 0.0

var _trauma: float = 0.0
var _trauma_decay: float = 1.5
var _shake_t: float = 0.0
var _shake_noise := FastNoiseLite.new()
var _shaken_cam: Camera3D = null
var _shake_dirty: bool = false

var _hit_stop_active: bool = false
var _hit_stop_end_ms: int = 0

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_shake_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_shake_noise.frequency = 1.0
	_shake_noise.seed = 77
	_root = Node3D.new()
	_root.name = "FXWorld"
	_root.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_root)
	_q = _quality()
	_build_foam()
	_build_tracers()
	EventBus.camera_shake_requested.connect(shake)
	EventBus.quality_changed.connect(_on_quality_changed)


func _exit_tree() -> void:
	Factory._draw_cache.clear()
	Factory._debris_mesh = null


func _process(delta: float) -> void:
	var cs := get_tree().current_scene
	if cs != _last_scene:
		_last_scene = cs
		_clear_all()
	_update_hit_stop()
	if get_tree().paused:
		return
	_wake_budget = minf(_wake_budget + delta * 90.0, 30.0)
	_update_shake(delta)
	_update_tracers(delta)
	_update_lights(delta)
	_update_sonics(delta)
	_update_local_lights(delta)


# =================================================================== public API

## Water splash at the surface (breach, splashdown, people falling in, sinking boats).
func splash(pos: Vector3, size: float = 1.0) -> void:
	if not _ok():
		return
	var s := clampf(size, 0.15, 5.0)
	var wy := WorldInfo.get_water_height(pos.x, pos.z)
	var p := Vector3(pos.x, wy + 0.05, pos.z)
	_fire(&"spray", p, sqrt(s), 0.3 + 0.25 * s, 0.7 + 0.25 * s)
	# Thin, sparse mist only for real splashes (v1.1: it used to fill the screen).
	if s >= 0.9:
		_fire(&"mist", p + Vector3.UP * 0.25 * sqrt(s), sqrt(s), clampf(0.25 + 0.2 * s, 0.2, 0.8), 0.55 + 0.2 * s)
	if s >= 1.6:
		_fire(&"column", p, sqrt(s) * 1.15, 0.8, 0.9 + 0.2 * s)
	surface_patch(p, 0.6 + 0.9 * s, 1.6 + 0.6 * s, Patch.RING, 0.9)
	surface_patch(p, 0.5 + 0.6 * s, 2.5 + 0.8 * s, Patch.FOAM, 0.75)


## Rising air bubbles (underwater movement, bites, sinking objects).
func bubbles(pos: Vector3, amount: float = 1.0) -> void:
	if not _ok():
		return
	var wy := WorldInfo.get_water_height(pos.x, pos.z)
	var p := pos
	if p.y > wy - 0.3:
		p.y = wy - 0.3
	if WorldInfo.get_terrain_height(p.x, p.z) > p.y:
		return
	_fire(&"bubbles", p, clampf(sqrt(amount), 0.5, 2.0), clampf(0.25 + 0.35 * amount, 0.1, 1.0), 1.0)


## Red cloud underwater / red spray above water when something is eaten.
func blood(pos: Vector3, amount: float = 1.0) -> void:
	if not _ok():
		return
	var a := clampf(amount, 0.1, 4.0)
	var wy := WorldInfo.get_water_height(pos.x, pos.z)
	if pos.y < wy:
		_fire(&"blood_cloud", pos, sqrt(a), clampf(0.4 + 0.3 * a, 0.1, 1.0), 0.7 + 0.35 * a)
	else:
		_fire(&"blood_spray", pos, sqrt(a), clampf(0.4 + 0.3 * a, 0.1, 1.0), 0.8 + 0.3 * a)
	if absf(pos.y - wy) < 1.5 and not WorldInfo.is_land(pos.x, pos.z):
		surface_patch(Vector3(pos.x, wy, pos.z), 0.6 + 0.7 * a, 6.0, Patch.BLOOD, 0.8)


## Short white "chomp" burst + small chunks at the bite point.
func bite_burst(pos: Vector3, size: float = 1.0) -> void:
	if not _ok():
		return
	var s := clampf(size, 0.3, 3.0)
	_fire(&"bite_flash", pos, 1.0, 1.0, s)
	_fire(&"bite_chunks", pos, sqrt(s), clampf(0.5 + 0.3 * s, 0.2, 1.0), 0.8 + 0.3 * s)
	if WorldInfo.is_underwater(pos):
		_fire(&"bubbles", pos, 0.8, 0.45, 1.0)


## Wood / fibreglass chunks (boat damage).
func debris(pos: Vector3, amount: float = 1.0, color: Color = Color(0.5, 0.34, 0.2)) -> void:
	if not _ok():
		return
	var a := clampf(amount, 0.1, 4.0)
	var e := _fire(&"debris", pos, clampf(sqrt(a), 0.6, 2.0), clampf(0.3 + 0.35 * a, 0.1, 1.0), clampf(0.8 + 0.2 * a, 0.6, 1.6))
	if e:
		(e.process_material as ShaderMaterial).set_shader_parameter(&"tint", color)


## Fire + smoke burst (boat engine destroyed).
func explosion(pos: Vector3, size: float = 1.0) -> void:
	if not _ok():
		return
	var s := clampf(size, 0.3, 4.0)
	_fire(&"fire", pos, s, 1.0, s)
	_fire(&"smoke", pos + Vector3.UP * 0.4 * s, s, 1.0, s)
	_fire(&"sparks", pos, sqrt(s), 1.0, 1.0)
	_flash(pos + Vector3.UP * 0.5, Color(1.0, 0.6, 0.25), 7.0 * s, 5.0 + 5.0 * s, 0.4)
	var wy := WorldInfo.get_water_height(pos.x, pos.z)
	if absf(pos.y - wy) < 2.0 and not WorldInfo.is_land(pos.x, pos.z):
		splash(pos, s * 0.8)


## Bullet tracer line from muzzle to impact (also shows a muzzle flash).
func tracer(from: Vector3, to: Vector3) -> void:
	if not _ok() or _tracers.is_empty():
		return
	var d := to - from
	var length := d.length()
	if length < 0.2:
		return
	var t: Dictionary = _tracers[_tracer_next]
	_tracer_next = (_tracer_next + 1) % _tracers.size()
	var z := d
	var x := z.cross(Vector3.UP)
	if x.length() < 0.001:
		x = z.cross(Vector3.RIGHT)
	x = x.normalized()
	var y := z.cross(x).normalized()
	var node: MeshInstance3D = t["node"]
	node.global_transform = Transform3D(Basis(x, y, z), from)
	t["head"] = 0.0
	t["seg"] = clampf(9.0 / length, 0.08, 0.75)
	t["speed"] = 110.0 / length
	t["active"] = true
	node.set_instance_shader_parameter(&"head", 0.0)
	node.set_instance_shader_parameter(&"seg", t["seg"])
	node.visible = true
	muzzle_flash(from)


## Small spurt where a bullet hits (water column or sparks).
func bullet_impact(pos: Vector3, on_water: bool = true) -> void:
	if not _ok():
		return
	if on_water:
		var p := Vector3(pos.x, WorldInfo.get_water_height(pos.x, pos.z) + 0.03, pos.z)
		_fire(&"column", p, 0.55, 0.75, 0.75)
		surface_patch(p, 0.35, 0.9, Patch.RING, 0.85)
	else:
		_fire(&"impact_sparks", pos, 0.6, 1.0, 1.0)
		_fire(&"sand", pos, 0.45, 0.3, 0.45)


## Foam wake on the water surface; call repeatedly (~10 Hz) while something moves at the surface.
func wake(pos: Vector3, direction: Vector3, strength: float = 1.0) -> void:
	if not _ok() or _wake_budget < 1.0:
		return
	_wake_budget -= 1.0
	var s := clampf(strength, 0.1, 3.0)
	var dir := Vector3(direction.x, 0.0, direction.z)
	if dir.length() < 0.01:
		dir = Vector3.FORWARD
	dir = dir.normalized()
	var side := Vector3(-dir.z, 0.0, dir.x)
	var life := (2.4 + 1.6 * s) * (0.6 + 0.4 * minf(_q, 1.0))
	var spread := 0.22 * s + _rng.randf_range(-0.05, 0.05)
	surface_patch(pos + side * spread, 0.45 + 0.5 * s, life, Patch.FOAM, 0.55 + 0.2 * s, side, 0.5 * s)
	surface_patch(pos - side * spread, 0.45 + 0.5 * s, life, Patch.FOAM, 0.55 + 0.2 * s, -side, 0.5 * s)
	if s > 0.8 and _rng.randf() < 0.5:
		surface_patch(pos + dir * 0.3, 0.35 * s, life * 0.6, Patch.FOAM, 0.6)


## Sand puff (shark flopping on the beach, people running).
func sand_puff(pos: Vector3, amount: float = 1.0) -> void:
	if not _ok():
		return
	var a := clampf(amount, 0.1, 3.0)
	_fire(&"sand", pos, sqrt(a), clampf(0.3 + 0.35 * a, 0.1, 1.0), 0.7 + 0.3 * a)


## Camera shake: adds trauma (0..1) that decays over `duration` seconds.
## Implemented on the current Camera3D via h_offset / v_offset only.
func shake(trauma: float, duration: float = 0.4) -> void:
	if trauma <= 0.0:
		return
	_trauma = clampf(_trauma + trauma, 0.0, 1.0)
	_trauma_decay = maxf(_trauma / maxf(duration, 0.05), 0.4)
	if trauma >= 0.45:
		GameSettings.vibrate(int(25.0 + 60.0 * minf(trauma, 1.0)))


## Brief slow-motion "hit stop" for heavy impacts (always restored).
func hit_stop(duration: float = 0.05, time_scale: float = 0.15) -> void:
	var d := clampf(duration, 0.0, 0.3)
	if d <= 0.0:
		return
	var end_ms := Time.get_ticks_msec() + int(d * 1000.0)
	if _hit_stop_active:
		_hit_stop_end_ms = maxi(_hit_stop_end_ms, end_ms)
		return
	if not is_equal_approx(Engine.time_scale, 1.0):
		return
	_hit_stop_active = true
	_hit_stop_end_ms = end_ms
	Engine.time_scale = clampf(time_scale, 0.02, 1.0)


# ------------------------------------------------------------------ extras (module 4 helpers)

## Patch on the water surface: type = Patch.FOAM / RING / OIL / BLOOD.
## `radius` in metres, `drift_dir` / `drift_speed` move the patch over its life.
func surface_patch(pos: Vector3, radius: float, life: float, type: int = Patch.FOAM, strength: float = 1.0,
		drift_dir: Vector3 = Vector3.ZERO, drift_speed: float = 0.0) -> void:
	if _foam == null or WorldInfo.is_land(pos.x, pos.z):
		return
	var mm := _foam.multimesh
	var i := _foam_next
	_foam_next = (_foam_next + 1) % mm.instance_count
	var theta := _rng.randf() * TAU
	if Vector2(drift_dir.x, drift_dir.z).length() > 0.01:
		theta = atan2(-drift_dir.z, drift_dir.x)
	var d := maxf(radius, 0.05) * 2.0
	var basis := Basis(Vector3.UP, theta).scaled(Vector3(d, 1.0, d))
	mm.set_instance_transform(i, Transform3D(basis, Vector3(pos.x, 0.0, pos.z)))
	mm.set_instance_custom_data(i, Color(WorldInfo.time, maxf(life, 0.1), float(type) * 10.0 + clampf(strength, 0.0, 9.9), drift_speed))


## Muzzle flash billboard at `pos`.
func muzzle_flash(pos: Vector3) -> void:
	if _muzzles.is_empty():
		return
	var m: Dictionary = _muzzles[_muzzle_next]
	_muzzle_next = (_muzzle_next + 1) % _muzzles.size()
	var node: MeshInstance3D = m["node"]
	var sc := _rng.randf_range(0.45, 0.75)
	node.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * sc), pos)
	node.visible = true
	m["t"] = 0.06
	_flash(pos, Color(1.0, 0.75, 0.35), 2.5, 4.0, 0.07)


## Looping smoke column for damaged objects. Caller adds it as a child and frees it.
func create_smoke_emitter(strength: float = 1.0) -> GPUParticles3D:
	return Factory.looping_smoke(_q, strength)


## Looping flames for burning objects. Caller adds it as a child and frees it.
func create_fire_emitter(strength: float = 1.0) -> GPUParticles3D:
	return Factory.looping_fire(_q, strength)


## v1.1: short puff of dark exhaust smoke (engine start attempts, sputtering motors).
func smoke_puff(pos: Vector3, amount: float = 1.0) -> void:
	if not _ok():
		return
	var a := clampf(amount, 0.2, 2.0)
	_fire(&"smoke", pos, 0.45 * a, clampf(0.25 * a, 0.1, 0.6), 0.45 * a)


## v1.1: short point-light flash (explosions, camera flashes, lamps). Budgeted.
func light_flash(pos: Vector3, color: Color = Color.WHITE, energy: float = 4.0, light_range: float = 8.0,
		duration: float = 0.12) -> void:
	if not _ok():
		return
	_flash(pos, color, energy, light_range, duration)


## v1.1: photo camera flash: white star billboard + a brief cold light.
func camera_flash(pos: Vector3, strength: float = 1.0) -> void:
	if not _ok() or _flares.is_empty():
		return
	var f: Dictionary = _flares[_flare_next]
	_flare_next = (_flare_next + 1) % _flares.size()
	var node: MeshInstance3D = f["node"]
	node.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * 0.55 * clampf(strength, 0.3, 2.0)), pos)
	node.visible = true
	f["t"] = 0.09
	_flash(pos, Color(0.92, 0.96, 1.0), 5.0 * strength, 9.0, 0.12)


## v1.1: ultrasonic repeller pulse: expanding translucent shell (above and below
## water) + a ring on the surface + bubbles at the emitter.
func sonic_ring(origin: Vector3, radius: float = 25.0, duration: float = 1.2) -> void:
	if not _ok() or _sonics.is_empty():
		return
	var d: Dictionary = _sonics[_sonic_next]
	_sonic_next = (_sonic_next + 1) % _sonics.size()
	var node: MeshInstance3D = d["node"]
	node.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * 0.5), origin)
	node.set_instance_shader_parameter(&"progress", 0.0)
	node.visible = true
	d["t"] = 0.0
	d["dur"] = maxf(duration, 0.2)
	d["radius"] = maxf(radius, 1.0)
	var wy := WorldInfo.get_water_height(origin.x, origin.z)
	surface_patch(Vector3(origin.x, wy, origin.z), radius * 0.75, duration * 1.6, Patch.RING, 1.0)
	if origin.y < wy:
		bubbles(origin, 1.4)


## v1.1: registers a Light3D owned by the caller into the shared local-light budget.
## FX only toggles `visible` (+ distance fade / shadows from the preset); the owner
## keeps colour / energy. light.set_meta(&"lb_on", false) (or set_local_light_on)
## releases the slot while the lamp is off. Freed lights are dropped automatically.
func register_local_light(light: Light3D, priority: float = 1.0) -> void:
	if light == null or _local_lights.has(light):
		return
	light.set_meta(&"lb_prio", maxf(priority, 0.01))
	_apply_light_preset(light)
	light.visible = false
	_local_lights.append(light)
	_ll_timer = 0.0


func set_local_light_on(light: Light3D, on: bool) -> void:
	if is_instance_valid(light):
		light.set_meta(&"lb_on", on)
		if not on:
			light.visible = false
		_ll_timer = 0.0


# =================================================================== internals

func _ok() -> bool:
	return is_instance_valid(_root) and _root.is_inside_tree()


func _quality() -> float:
	return clampf(float(GameSettings.get_q("particles", 1.0)), 0.2, 1.5)


func _get_emitter(kind: StringName) -> GPUParticles3D:
	if not _pools.has(kind):
		_pools[kind] = {"items": [], "next": 0}
	var pool: Dictionary = _pools[kind]
	var items: Array = pool["items"]
	if items.size() < int(POOL_SIZES.get(kind, 4)):
		var e := Factory.create(kind, _q)
		if e == null:
			return null
		_root.add_child(e)
		items.append(e)
		return e
	var idx: int = pool["next"]
	pool["next"] = (idx + 1) % items.size()
	return items[idx]


func _fire(kind: StringName, pos: Vector3, node_scale: float = 1.0, ratio: float = 1.0, size_mult: float = 1.0) -> GPUParticles3D:
	var e := _get_emitter(kind)
	if e == null:
		return null
	e.visible = true
	e.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * maxf(node_scale, 0.05)), pos)
	e.amount_ratio = clampf(ratio, 0.05, 1.0)
	var pm := e.process_material
	if pm is ShaderMaterial:
		(pm as ShaderMaterial).set_shader_parameter(&"size_mult", size_mult)
	elif pm is ParticleProcessMaterial:
		var base: Vector2 = e.get_meta(&"base_scale", Vector2.ONE)
		(pm as ParticleProcessMaterial).scale_min = base.x * size_mult
		(pm as ParticleProcessMaterial).scale_max = base.y * size_mult
	e.restart()
	return e


func _build_foam() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = FOAM_SHADER
	plane.material = mat
	mm.mesh = plane
	mm.instance_count = FOAM_INSTANCES
	_foam = MultiMeshInstance3D.new()
	_foam.name = "SurfacePatches"
	_foam.multimesh = mm
	_foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_foam.custom_aabb = AABB(Vector3(-2000.0, -60.0, -2000.0), Vector3(4000.0, 120.0, 4000.0))
	_root.add_child(_foam)
	_reset_foam()


func _reset_foam() -> void:
	if _foam == null:
		return
	var mm := _foam.multimesh
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(0.0, -500.0, 0.0)))
		mm.set_instance_custom_data(i, Color(-100000.0, 1.0, 0.0, 0.0))


func _build_tracers() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(0.5, 0, 1), Vector3(-0.5, 0, 1)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = TRACER_SHADER
	mesh.surface_set_material(0, mat)
	for i in TRACER_POOL:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3(-2.0, -2.0, -0.5), Vector3(4.0, 4.0, 2.0))
		mi.visible = false
		_root.add_child(mi)
		_tracers.append({"node": mi, "head": 0.0, "speed": 1.0, "seg": 0.2, "active": false})
	var flash_mesh := Factory.billboard_mesh(Factory.Shape.FLARE, true, 2.2, 1.5, 0.0, Color(1.0, 0.8, 0.45))
	for i in MUZZLE_POOL:
		var m := MeshInstance3D.new()
		m.mesh = flash_mesh
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		_root.add_child(m)
		_muzzles.append({"node": m, "t": 0.0})
	for i in LIGHT_POOL:
		var l := OmniLight3D.new()
		l.shadow_enabled = false
		l.light_energy = 0.0
		l.visible = false
		l.set_meta(&"lb_on", false)
		_root.add_child(l)
		_lights.append({"node": l, "t": 0.0, "dur": 0.1, "energy": 0.0})
		register_local_light(l, 3.0)
	var flare_mesh := Factory.billboard_mesh(Factory.Shape.FLARE, true, 3.0, 1.5, 0.0, Color(0.9, 0.95, 1.0))
	for i in FLARE_POOL:
		var m := MeshInstance3D.new()
		m.mesh = flare_mesh
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		_root.add_child(m)
		_flares.append({"node": m, "t": 0.0})
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 28
	sphere.rings = 14
	var smat := ShaderMaterial.new()
	smat.shader = SONIC_SHADER
	sphere.material = smat
	for i in SONIC_POOL:
		var sm := MeshInstance3D.new()
		sm.mesh = sphere
		sm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sm.visible = false
		_root.add_child(sm)
		_sonics.append({"node": sm, "t": 0.0, "dur": 1.0, "radius": 25.0})


func _flash(pos: Vector3, color: Color, energy: float, light_range: float, duration: float) -> void:
	if _lights.is_empty():
		return
	var d: Dictionary = _lights[_light_next]
	_light_next = (_light_next + 1) % _lights.size()
	var l: OmniLight3D = d["node"]
	l.global_position = pos
	l.light_color = color
	l.omni_range = light_range
	l.light_energy = energy
	l.set_meta(&"lb_on", true)
	_ll_timer = 0.0
	d["t"] = duration
	d["dur"] = duration
	d["energy"] = energy


func _update_tracers(delta: float) -> void:
	for t in _tracers:
		if not t["active"]:
			continue
		var node: MeshInstance3D = t["node"]
		var head: float = t["head"] + delta * float(t["speed"])
		t["head"] = head
		node.set_instance_shader_parameter(&"head", head)
		if head > 1.0 + float(t["seg"]):
			t["active"] = false
			node.visible = false
	for m in _muzzles:
		if m["t"] > 0.0:
			m["t"] -= delta
			if m["t"] <= 0.0:
				(m["node"] as MeshInstance3D).visible = false
	for f in _flares:
		if f["t"] > 0.0:
			f["t"] -= delta
			if f["t"] <= 0.0:
				(f["node"] as MeshInstance3D).visible = false


func _update_sonics(delta: float) -> void:
	for d in _sonics:
		var node: MeshInstance3D = d["node"]
		if not node.visible:
			continue
		d["t"] = float(d["t"]) + delta
		var p := float(d["t"]) / float(d["dur"])
		if p >= 1.0:
			node.visible = false
			continue
		var r := float(d["radius"]) * (1.0 - pow(1.0 - p, 2.2))
		node.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * maxf(r, 0.3)), node.global_position)
		node.set_instance_shader_parameter(&"progress", p)


func _apply_light_preset(l: Light3D) -> void:
	var dist := float(GameSettings.get_q("local_light_distance", 40.0))
	l.distance_fade_enabled = true
	l.distance_fade_begin = dist
	l.distance_fade_length = dist * 0.3
	l.distance_fade_shadow = dist * 0.5
	if not bool(GameSettings.get_q("local_light_shadows", false)):
		l.shadow_enabled = false


## Keeps at most max_local_lights registered lights visible: nearest (÷ priority)
## lights that are switched on and inside the fade distance.
func _update_local_lights(delta: float) -> void:
	_ll_timer -= delta
	if _ll_timer > 0.0:
		return
	_ll_timer = 0.2
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	var budget := int(GameSettings.get_q("max_local_lights", 4))
	var max_d := float(GameSettings.get_q("local_light_distance", 40.0)) * 1.3
	var cands: Array = []
	var keep: Array[Light3D] = []
	for l in _local_lights:
		if not is_instance_valid(l):
			continue
		keep.append(l)
		if not l.is_inside_tree() or not bool(l.get_meta(&"lb_on", true)):
			l.visible = false
			continue
		var d := 0.0
		if cam:
			d = cam.global_position.distance_to(l.global_position)
		if d > max_d:
			l.visible = false
			continue
		cands.append([d / float(l.get_meta(&"lb_prio", 1.0)), l])
	_local_lights = keep
	cands.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for i in cands.size():
		(cands[i][1] as Light3D).visible = i < budget


func _update_lights(delta: float) -> void:
	for d in _lights:
		if d["t"] <= 0.0:
			continue
		d["t"] -= delta
		var l: OmniLight3D = d["node"]
		if d["t"] <= 0.0:
			l.visible = false
			l.set_meta(&"lb_on", false)
			l.light_energy = 0.0
		else:
			l.light_energy = float(d["energy"]) * (float(d["t"]) / float(d["dur"]))


func _update_shake(delta: float) -> void:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam != _shaken_cam:
		_reset_cam(_shaken_cam)
		_shaken_cam = cam
	if cam == null:
		_trauma = 0.0
		return
	if _trauma <= 0.0:
		if _shake_dirty:
			_reset_cam(cam)
		return
	_shake_t += delta
	_trauma = maxf(_trauma - _trauma_decay * delta, 0.0)
	var amt := _trauma * _trauma
	cam.h_offset = SHAKE_MAX_OFFSET.x * amt * _shake_noise.get_noise_2d(_shake_t * 18.0, 0.0)
	cam.v_offset = SHAKE_MAX_OFFSET.y * amt * _shake_noise.get_noise_2d(0.0, _shake_t * 18.0 + 100.0)
	_shake_dirty = true


func _reset_cam(cam: Camera3D) -> void:
	if is_instance_valid(cam):
		cam.h_offset = 0.0
		cam.v_offset = 0.0
	_shake_dirty = false


func _update_hit_stop() -> void:
	if _hit_stop_active and Time.get_ticks_msec() >= _hit_stop_end_ms:
		_hit_stop_active = false
		Engine.time_scale = 1.0


func _clear_all() -> void:
	for kind in _pools:
		for e in (_pools[kind] as Dictionary)["items"]:
			if is_instance_valid(e):
				(e as GPUParticles3D).emitting = false
				(e as GPUParticles3D).visible = false
	_reset_foam()
	for t in _tracers:
		t["active"] = false
		(t["node"] as MeshInstance3D).visible = false
	for m in _muzzles:
		m["t"] = 0.0
		(m["node"] as MeshInstance3D).visible = false
	for d in _lights:
		d["t"] = 0.0
		(d["node"] as OmniLight3D).visible = false
		(d["node"] as OmniLight3D).set_meta(&"lb_on", false)
	for f in _flares:
		f["t"] = 0.0
		(f["node"] as MeshInstance3D).visible = false
	for d in _sonics:
		(d["node"] as MeshInstance3D).visible = false
	_trauma = 0.0
	_shaken_cam = null
	_shake_dirty = false
	if _hit_stop_active:
		_hit_stop_active = false
		Engine.time_scale = 1.0


func _on_quality_changed(_level: int) -> void:
	_q = _quality()
	for l in _local_lights:
		if is_instance_valid(l):
			_apply_light_preset(l)
	_ll_timer = 0.0
	for kind in _pools:
		for e in (_pools[kind] as Dictionary)["items"]:
			if is_instance_valid(e):
				(e as Node).queue_free()
	_pools.clear()

