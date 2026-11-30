extends Node3D
## v1.1 research buoy / sensor dropped by the research vessel: yellow float with a
## dark band, solar panel, whip antenna and a blinking amber lamp (emissive +
## budgeted OmniLight). Falls from the deck, splashes in and then rides the waves.
## Group "damageable": a bite breaks it → debris, Sfx metal_hit,
## EventBus.buoy_destroyed(position). Sinks away after `lifetime` seconds.

const Kit := preload("res://boats/scripts/mesh_kit.gd")

var velocity := Vector3.ZERO
var lifetime: float = 120.0
var max_hp: float = 12.0
var hp: float = 12.0

var _in_water: bool = false
var _t: float = 0.0
var _blink_t: float = 0.0
var _lamp_mat: StandardMaterial3D
var _light: OmniLight3D
var _dead: bool = false
var _phase: float = 0.0
var _sinking: bool = false

static var _mesh_cache: ArrayMesh = null
static var _lamp_mesh: CylinderMesh = null


func _ready() -> void:
	add_to_group(Edibles.GROUP_DAMAGEABLE)
	add_to_group(&"research_buoy")
	_phase = randf() * TAU
	var mi := MeshInstance3D.new()
	mi.mesh = _get_mesh()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.albedo_color = Color(0.5, 0.3, 0.05)
	_lamp_mat.emission_enabled = true
	_lamp_mat.emission = Color(1.0, 0.6, 0.1)
	_lamp_mat.emission_energy_multiplier = 0.2
	var lamp := MeshInstance3D.new()
	if _lamp_mesh == null:
		_lamp_mesh = CylinderMesh.new()
		_lamp_mesh.top_radius = 0.06
		_lamp_mesh.bottom_radius = 0.07
		_lamp_mesh.height = 0.14
		_lamp_mesh.radial_segments = 8
	lamp.mesh = _lamp_mesh
	lamp.material_override = _lamp_mat
	lamp.position = Vector3(0, 1.62, 0)
	add_child(lamp)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.6, 0.15)
	_light.omni_range = 5.0
	_light.light_energy = 0.0
	_light.shadow_enabled = false
	_light.position = Vector3(0, 1.75, 0)
	add_child(_light)
	FX.register_local_light(_light, 0.4)


static func _get_mesh() -> ArrayMesh:
	if _mesh_cache != null:
		return _mesh_cache
	var b := Kit.Batch.new()
	var yellow := StandardMaterial3D.new()
	yellow.albedo_color = Color(0.98, 0.78, 0.1)
	yellow.roughness = 0.45
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.08, 0.08, 0.09)
	dark.roughness = 0.5
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.75, 0.77, 0.8)
	metal.metallic = 0.8
	metal.roughness = 0.3
	var panel := StandardMaterial3D.new()
	panel.albedo_color = Color(0.05, 0.1, 0.25)
	panel.metallic = 0.5
	panel.roughness = 0.15
	b.mats = {"y": yellow, "d": dark, "m": metal, "p": panel}
	Kit.cylinder(b.st("y"), Transform3D(Basis(), Vector3(0, 0.05, 0)), 0.36, 0.8, 14)
	Kit.cylinder(b.st("y"), Transform3D(Basis(), Vector3(0, -0.45, 0)), 0.22, 0.25, 12)
	Kit.cylinder(b.st("d"), Transform3D(Basis(), Vector3(0, 0.25, 0)), 0.365, 0.1, 14)
	Kit.cylinder(b.st("d"), Transform3D(Basis(), Vector3(0, -0.7, 0)), 0.06, 0.3, 6)
	Kit.rod(b.st("m"), Vector3(0, 0.45, 0), Vector3(0, 1.55, 0), 0.03, 5)
	Kit.box(b.st("p"), Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(0, 0.95, 0.12)), Vector3(0.36, 0.02, 0.26))
	Kit.rod(b.st("d"), Vector3(0.12, 0.45, 0), Vector3(0.16, 2.1, 0), 0.008, 3)
	Kit.box(b.st("y"), Transform3D(Basis(), Vector3(0, 1.15, 0)), Vector3(0.5, 0.06, 0.06))
	_mesh_cache = b.commit()
	return _mesh_cache


func _process(delta: float) -> void:
	_t += delta
	var p := global_position
	var wy := WorldInfo.get_water_height(p.x, p.z)
	if not _in_water:
		velocity.y -= 9.8 * delta
		p += velocity * delta
		if p.y < wy:
			_in_water = true
			velocity = Vector3(velocity.x, 0.0, velocity.z) * 0.25
			FX.splash(Vector3(p.x, wy, p.z), 0.55)
			Sfx.play(&"splash_small", p)
		global_position = p
	else:
		velocity *= maxf(1.0 - 1.5 * delta, 0.0)
		p.x += velocity.x * delta
		p.z += velocity.z * delta
		var target := wy - 0.12 + sin(_t * 1.7 + _phase) * 0.03
		if _sinking:
			target = p.y - 0.8 * delta
		p.y = lerpf(p.y, target, clampf(delta * 6.0, 0.0, 1.0))
		var n := WorldInfo.get_wave_normal(p.x, p.z, 0.6)
		var up := n.lerp(Vector3.UP, 0.4).normalized()
		var x := up.cross(Vector3.BACK).normalized()
		var z := x.cross(up).normalized()
		var b := Basis(x, up, z) * Basis(Vector3.RIGHT, sin(_t * 1.3 + _phase) * 0.06)
		global_transform = Transform3D(b, p)
	# blinking lamp: 0.15 s flash every 1.2 s
	_blink_t += delta
	var on := fmod(_blink_t + _phase, 1.2) < 0.15 and not _sinking
	_lamp_mat.emission_energy_multiplier = 6.0 if on else 0.2
	_light.light_energy = 1.6 if on else 0.0
	if _t > lifetime and not _sinking:
		_sinking = true
		FX.set_local_light_on(_light, false)
	if _sinking and p.y < wy - 3.0:
		queue_free()


# ------------------------------------------------------------------ damageable

func apply_damage(amount: float, _source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void:
	if _dead or amount <= 0.0:
		return
	hp -= amount
	var p := global_position + Vector3(0, 0.6, 0)
	if hit_position != Vector3.ZERO:
		p = hit_position
	Sfx.play(&"metal_hit", p)
	if hp > 0.0:
		FX.debris(p, 0.25, Color(0.98, 0.78, 0.1))
		return
	_dead = true
	remove_from_group(Edibles.GROUP_DAMAGEABLE)
	FX.debris(p, 0.8, Color(0.98, 0.78, 0.1))
	FX.bite_burst(p, 0.7)
	FX.splash(global_position, 0.5)
	EventBus.buoy_destroyed.emit(global_position)
	EventBus.floating_text.emit(global_position + Vector3.UP * 1.5, "+40", Color(1.0, 0.85, 0.3))
	GameState.add_score(40)
	queue_free()


func get_hit_radius() -> float:
	return 0.9


func is_dead() -> bool:
	return _dead
