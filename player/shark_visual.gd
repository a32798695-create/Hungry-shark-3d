extends Node3D
## Procedural, animated shark (visual only). Faces -Z, origin at the body centre.
## Reused by the player, enemy sharks (ecosystem) and the main-menu scene (world).
##
## API: set_swim(speed_ratio), set_turn(turn), set_mouth_open(amount), play_bite(),
##      flash_damage(), set_tint(color), set_glow(amount, color), get_mouth_marker()

const Builder = preload("res://player/visual/shark_mesh_builder.gd")
const SKIN_SHADER = preload("res://player/shaders/shark_skin.gdshader")

## &"great_white", &"tiger", &"hammerhead", &"mako"
@export var species: StringName = &"great_white":
	set(value):
		species = value
		if _built:
			_rebuild()
@export var body_length: float = 4.5:
	set(value):
		body_length = maxf(value, 0.2)
		if _model:
			_model.scale = Vector3.ONE * body_length
@export var cast_shadows: bool = true

## Max jaw rotation (radians).
const JAW_MAX := 0.62

const COLORS := {
	&"great_white": {
		"top": Color(0.29, 0.34, 0.39), "mid": Color(0.46, 0.51, 0.56), "belly": Color(0.94, 0.94, 0.91),
		"belly_line": 0.56, "belly_noise": 0.11, "stripes": 0.0, "scars": 0.55, "metal": 0.0, "rough": 0.34,
	},
	&"tiger": {
		"top": Color(0.36, 0.37, 0.31), "mid": Color(0.52, 0.52, 0.45), "belly": Color(0.9, 0.89, 0.83),
		"belly_line": 0.6, "belly_noise": 0.06, "stripes": 0.75, "scars": 0.35, "metal": 0.0, "rough": 0.4,
	},
	&"hammerhead": {
		"top": Color(0.4, 0.43, 0.42), "mid": Color(0.56, 0.58, 0.57), "belly": Color(0.93, 0.92, 0.88),
		"belly_line": 0.6, "belly_noise": 0.05, "stripes": 0.0, "scars": 0.3, "metal": 0.05, "rough": 0.36,
	},
	&"mako": {
		"top": Color(0.07, 0.2, 0.5), "mid": Color(0.2, 0.42, 0.74), "belly": Color(0.95, 0.96, 0.98),
		"belly_line": 0.52, "belly_noise": 0.025, "stripes": 0.0, "scars": 0.2, "metal": 0.35, "rough": 0.26,
	},
}

static var _denticle_tex: NoiseTexture2D
static var _pattern_tex: NoiseTexture2D
static var _eye_mat: StandardMaterial3D
static var _teeth_mat: StandardMaterial3D
static var _cavity_mat: StandardMaterial3D

var _built := false
var _model: Node3D
var _body_mi: MeshInstance3D
var _jaw_pivot: Node3D
var _jaw_mi: MeshInstance3D
var _mouth_marker: Marker3D
var _material: ShaderMaterial
var _info: Dictionary

var _swim_target := 0.6
var _swim := 0.6
var _phase := 0.0
var _turn_target := 0.0
var _turn := 0.0
var _mouth_target := 0.0
var _mouth := 0.0
var _bite_t := -1.0
var _flash := 0.0
var _glow_target := 0.0
var _glow := 0.0
var _glow_color := Color(1.0, 0.62, 0.12)
var _tint := Color.WHITE


func _ready() -> void:
	_rebuild()
	_built = true


# ------------------------------------------------------------------ public API

## 0 idle … 1 cruise … 2 boost. Controls tail-beat frequency and amplitude.
func set_swim(speed_ratio: float) -> void:
	_swim_target = clampf(speed_ratio, 0.0, 2.5)


## -1..1 lateral bend (positive bends the tail to +X, i.e. the shark turns left... used as visual only).
func set_turn(turn: float) -> void:
	_turn_target = clampf(turn, -1.0, 1.0)


func set_mouth_open(amount: float) -> void:
	_mouth_target = clampf(amount, 0.0, 1.0)


func play_bite() -> void:
	_bite_t = 0.0


func flash_damage() -> void:
	_flash = 1.0


func set_tint(color: Color) -> void:
	_tint = color
	if _material:
		_material.set_shader_parameter(&"tint", color)


## Emissive rim glow (frenzy, buffs). amount 0..1.
func set_glow(amount: float, color: Color = Color(1.0, 0.62, 0.12)) -> void:
	_glow_target = clampf(amount, 0.0, 1.0)
	_glow_color = color
	if _material:
		_material.set_shader_parameter(&"glow_color", color)


## Marker at the tip of the lower jaw (follows the jaw). Prey attaches here.
func get_mouth_marker() -> Marker3D:
	return _mouth_marker


## Current mouth opening (0..1), including bite snaps.
func get_mouth_amount() -> float:
	return _current_mouth()


# ------------------------------------------------------------------ build

static func _ensure_shared_resources() -> void:
	if _denticle_tex == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.frequency = 0.09
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		_denticle_tex = NoiseTexture2D.new()
		_denticle_tex.width = 256
		_denticle_tex.height = 256
		_denticle_tex.seamless = true
		_denticle_tex.as_normal_map = true
		_denticle_tex.bump_strength = 6.0
		_denticle_tex.noise = n
	if _pattern_tex == null:
		var pn := FastNoiseLite.new()
		pn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		pn.frequency = 0.012
		pn.fractal_octaves = 4
		_pattern_tex = NoiseTexture2D.new()
		_pattern_tex.width = 256
		_pattern_tex.height = 256
		_pattern_tex.seamless = true
		_pattern_tex.noise = pn
	if _eye_mat == null:
		_eye_mat = StandardMaterial3D.new()
		_eye_mat.albedo_color = Color(0.015, 0.016, 0.02)
		_eye_mat.roughness = 0.04
		_eye_mat.metallic_specular = 1.0
		_eye_mat.clearcoat_enabled = true
		_eye_mat.clearcoat = 1.0
		_eye_mat.rim_enabled = true
		_eye_mat.rim = 0.4
	if _teeth_mat == null:
		_teeth_mat = StandardMaterial3D.new()
		_teeth_mat.albedo_color = Color(0.96, 0.94, 0.86)
		_teeth_mat.roughness = 0.28
		_teeth_mat.metallic_specular = 0.7
	if _cavity_mat == null:
		_cavity_mat = StandardMaterial3D.new()
		_cavity_mat.albedo_color = Color(0.26, 0.03, 0.05)
		_cavity_mat.roughness = 0.55
		_cavity_mat.cull_mode = BaseMaterial3D.CULL_DISABLED


func _rebuild() -> void:
	if _model:
		_model.queue_free()
	_ensure_shared_resources()
	_info = Builder.get_meshes(species)
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	_model.scale = Vector3.ONE * body_length

	_material = ShaderMaterial.new()
	_material.shader = SKIN_SHADER
	var c: Dictionary = COLORS.get(species, COLORS[&"great_white"])
	_material.set_shader_parameter(&"top_color", c["top"])
	_material.set_shader_parameter(&"mid_color", c["mid"])
	_material.set_shader_parameter(&"belly_color", c["belly"])
	_material.set_shader_parameter(&"belly_line", c["belly_line"])
	_material.set_shader_parameter(&"belly_noise", c["belly_noise"])
	_material.set_shader_parameter(&"stripe_strength", c["stripes"])
	_material.set_shader_parameter(&"scar_amount", c["scars"])
	_material.set_shader_parameter(&"metallic_amount", c["metal"])
	_material.set_shader_parameter(&"roughness_base", c["rough"])
	var p: Dictionary = _info["params"]
	var gill := float(p["jt1"]) * float(p["trunk"]) + 0.012
	_material.set_shader_parameter(&"gill_start", gill)
	_material.set_shader_parameter(&"denticle_normal", _denticle_tex)
	_material.set_shader_parameter(&"pattern_noise", _pattern_tex)
	_material.set_shader_parameter(&"tint", _tint)
	_material.set_shader_parameter(&"glow_color", _glow_color)

	var shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_body_mi = MeshInstance3D.new()
	_body_mi.name = "Body"
	_body_mi.mesh = _info["body"]
	_body_mi.material_override = _material
	_body_mi.cast_shadow = shadow
	_model.add_child(_body_mi)

	var upper := MeshInstance3D.new()
	upper.name = "UpperTeeth"
	upper.mesh = _info["upper_teeth"]
	upper.material_override = _teeth_mat
	upper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(upper)

	var cavity := MeshInstance3D.new()
	cavity.name = "MouthCavity"
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 16
	sm.rings = 8
	cavity.mesh = sm
	cavity.material_override = _cavity_mat
	cavity.position = _info["cavity_center"]
	cavity.scale = _info["cavity_size"]
	cavity.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(cavity)

	var hinge: Vector3 = _info["hinge"]
	_jaw_pivot = Node3D.new()
	_jaw_pivot.name = "JawPivot"
	_jaw_pivot.position = hinge
	_model.add_child(_jaw_pivot)
	_jaw_mi = MeshInstance3D.new()
	_jaw_mi.name = "Jaw"
	_jaw_mi.mesh = _info["jaw"]
	_jaw_mi.material_override = _material
	_jaw_mi.position = -hinge
	_jaw_mi.cast_shadow = shadow
	_jaw_pivot.add_child(_jaw_mi)
	var lower := MeshInstance3D.new()
	lower.name = "LowerTeeth"
	lower.mesh = _info["lower_teeth"]
	lower.material_override = _teeth_mat
	lower.position = -hinge
	lower.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_jaw_pivot.add_child(lower)
	_mouth_marker = Marker3D.new()
	_mouth_marker.name = "MouthMarker"
	_mouth_marker.position = (_info["mouth_tip"] as Vector3) - hinge + Vector3(0.0, 0.02, 0.03)
	_jaw_pivot.add_child(_mouth_marker)

	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = float(_info["eye_radius"])
	eye_mesh.height = float(_info["eye_radius"]) * 1.7
	eye_mesh.radial_segments = 16
	eye_mesh.rings = 8
	for e in _info["eyes"]:
		var eye := MeshInstance3D.new()
		eye.mesh = eye_mesh
		eye.material_override = _eye_mat
		eye.position = e
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pos: Vector3 = e
		eye.rotation = Vector3(0.0, 0.0, PI * 0.5 if pos.x > 0.0 else -PI * 0.5)
		_model.add_child(eye)


# ------------------------------------------------------------------ animation

func _current_mouth() -> float:
	var m := _mouth
	if _bite_t >= 0.0:
		var b := 0.0
		if _bite_t < 0.07:
			b = _bite_t / 0.07
		else:
			b = 1.0 - smoothstep(0.07, 0.3, _bite_t)
		m = maxf(m, b)
	return m


func _process(delta: float) -> void:
	if _material == null:
		return
	_swim = lerpf(_swim, _swim_target, clampf(delta * 3.0, 0.0, 1.0))
	_turn = lerpf(_turn, _turn_target, clampf(delta * 4.0, 0.0, 1.0))
	_mouth = lerpf(_mouth, _mouth_target, clampf(delta * 9.0, 0.0, 1.0))
	_glow = lerpf(_glow, _glow_target, clampf(delta * 4.0, 0.0, 1.0))
	_flash = maxf(0.0, _flash - delta * 4.0)
	if _bite_t >= 0.0:
		_bite_t += delta
		if _bite_t > 0.3:
			_bite_t = -1.0

	var freq := 0.35 + 0.8 * minf(_swim, 1.0) + 0.45 * maxf(_swim - 1.0, 0.0)
	_phase = fmod(_phase + TAU * freq * delta, TAU * 1000.0)
	var amp := 0.022 + 0.045 * minf(_swim, 1.0) + 0.012 * maxf(_swim - 1.0, 0.0)
	_material.set_shader_parameter(&"swim_phase", _phase)
	_material.set_shader_parameter(&"swim_amp", amp)
	_material.set_shader_parameter(&"turn_bend", _turn)
	_material.set_shader_parameter(&"flash", _flash)
	_material.set_shader_parameter(&"glow", _glow)

	if _jaw_pivot:
		_jaw_pivot.rotation.x = -_current_mouth() * JAW_MAX
