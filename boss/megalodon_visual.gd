extends Node3D
## Procedural, animated MEGALODON (visual only, original design). Faces -Z, origin at the
## body centre; the unit-length model is scaled by `body_length` (metres).
##
## API: set_body_length(m), set_swim(speed_ratio), set_turn(turn), set_mouth_open(amount),
##      play_bite(), play_thrash(), flash_damage(), set_wounds(ratio), set_eye_glow(amount),
##      set_dead(dead), get_mouth_marker(), get_mouth_center(), get_dorsal_tip(),
##      get_dorsal_root(), get_mouth_amount()

const Builder = preload("res://boss/visual/megalodon_mesh_builder.gd")
const SKIN_SHADER = preload("res://boss/shaders/megalodon_skin.gdshader")
const TEETH_SHADER = preload("res://boss/shaders/megalodon_teeth.gdshader")
const CAVITY_SHADER = preload("res://boss/shaders/megalodon_cavity.gdshader")
const EYE_SHADER = preload("res://boss/shaders/megalodon_eye.gdshader")

## Max jaw rotation (radians) and upper-head lift at full gape.
const JAW_MAX := 0.95
const LIFT_MAX := 0.1

@export var body_length: float = 13.5:
	set(value):
		body_length = maxf(value, 0.5)
		if _model:
			_model.scale = Vector3.ONE * body_length
@export var cast_shadows: bool = true

static var _detail_tex: NoiseTexture2D
static var _pattern_tex: NoiseTexture2D
static var _glow_tex: GradientTexture2D
static var _rust_mat: StandardMaterial3D
static var _rope_mat: StandardMaterial3D

var _info: Dictionary
var _model: Node3D
var _head: Node3D
var _jaw_pivot: Node3D
var _mouth_marker: Marker3D
var _upper_marker: Marker3D
var _dorsal_tip: Marker3D
var _dorsal_root: Marker3D
var _skin: ShaderMaterial
var _skin_jaw: ShaderMaterial
var _teeth_up: ShaderMaterial
var _teeth_low: ShaderMaterial
var _cavity: ShaderMaterial
var _eye_mat: ShaderMaterial
var _glow_mat: StandardMaterial3D
var _deform: Array[ShaderMaterial] = []
var _hinge := Vector3.ZERO

var _swim_target := 0.6
var _swim := 0.6
var _phase := 0.0
var _turn_target := 0.0
var _turn := 0.0
var _mouth_target := 0.0
var _mouth := 0.0
var _bite_t := -1.0
var _bite_from := 0.0
var _thrash_t := -1.0
var _flash := 0.0
var _wounds := 0.0
var _eye_target := 1.0
var _eye := 1.0
var _dead := false
var _time := 0.0


func _ready() -> void:
	_build()


# ------------------------------------------------------------------ public API

func set_body_length(length_m: float) -> void:
	body_length = length_m


## 0 idle … 1 cruise … 2+ charge. Controls tail-beat frequency and amplitude.
func set_swim(speed_ratio: float) -> void:
	_swim_target = clampf(speed_ratio, 0.0, 2.5)


## -1..1 lateral bend (positive bends the tail towards +X).
func set_turn(turn: float) -> void:
	_turn_target = clampf(turn, -1.0, 1.0)


func set_mouth_open(amount: float) -> void:
	_mouth_target = clampf(amount, 0.0, 1.0)


## Jaw snaps shut (opening first if it was closed).
func play_bite() -> void:
	_bite_from = _mouth
	_bite_t = 0.12 if _mouth > 0.55 else 0.0


## Violent head shake (after a bite / when hurt).
func play_thrash() -> void:
	_thrash_t = 0.0


func flash_damage() -> void:
	_flash = 1.0


## 0..1 fresh battle wounds (usually 1 - hp ratio).
func set_wounds(ratio: float) -> void:
	_wounds = clampf(ratio, 0.0, 1.0)
	if _skin:
		_skin.set_shader_parameter(&"wounds", _wounds)
		_skin_jaw.set_shader_parameter(&"wounds", _wounds)


func set_eye_glow(amount: float) -> void:
	_eye_target = maxf(amount, 0.0)


func set_dead(dead: bool) -> void:
	_dead = dead
	_eye_target = 0.04 if dead else 1.0


func get_mouth_marker() -> Marker3D:
	return _mouth_marker


## World position in the middle of the (open) mouth.
func get_mouth_center() -> Vector3:
	if _mouth_marker == null:
		return global_position - global_transform.basis.z * body_length * 0.46
	var a := _mouth_marker.global_position
	var b := _upper_marker.global_position
	var hinge := _model.to_global(_hinge)
	return ((a + b) * 0.5).lerp(hinge, 0.2)


func get_dorsal_tip() -> Vector3:
	return _dorsal_tip.global_position if _dorsal_tip else global_position + Vector3.UP * body_length * 0.3


func get_dorsal_root() -> Vector3:
	return _dorsal_root.global_position if _dorsal_root else global_position + Vector3.UP * body_length * 0.12


func get_mouth_amount() -> float:
	return _current_mouth()


# ------------------------------------------------------------------ build

static func _ensure_shared() -> void:
	if _detail_tex == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.frequency = 0.08
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		_detail_tex = NoiseTexture2D.new()
		_detail_tex.width = 256
		_detail_tex.height = 256
		_detail_tex.seamless = true
		_detail_tex.as_normal_map = true
		_detail_tex.bump_strength = 7.0
		_detail_tex.noise = n
	if _pattern_tex == null:
		var pn := FastNoiseLite.new()
		pn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		pn.frequency = 0.012
		pn.fractal_octaves = 4
		pn.seed = 77
		_pattern_tex = NoiseTexture2D.new()
		_pattern_tex.width = 256
		_pattern_tex.height = 256
		_pattern_tex.seamless = true
		_pattern_tex.noise = pn
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.25, Color(1, 1, 1, 0.55))
		_glow_tex = GradientTexture2D.new()
		_glow_tex.gradient = g
		_glow_tex.fill = GradientTexture2D.FILL_RADIAL
		_glow_tex.fill_from = Vector2(0.5, 0.5)
		_glow_tex.fill_to = Vector2(0.5, 0.0)
		_glow_tex.width = 64
		_glow_tex.height = 64
	if _rust_mat == null:
		_rust_mat = StandardMaterial3D.new()
		_rust_mat.albedo_color = Color(0.36, 0.2, 0.11)
		_rust_mat.metallic = 0.55
		_rust_mat.roughness = 0.72
		_rope_mat = StandardMaterial3D.new()
		_rope_mat.albedo_color = Color(0.42, 0.38, 0.28)
		_rope_mat.roughness = 0.95


func _deform_material(shader: Shader, lift: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	var p: Dictionary = _info["params"]
	m.set_shader_parameter(&"hinge_yz", Vector2(_hinge.y, _hinge.z))
	var lift_u0 := float(p["jt1"]) * float(p["trunk"]) - 0.045
	m.set_shader_parameter(&"lift_range", Vector2(lift_u0, lift_u0 + 0.095))
	m.set_shader_parameter(&"lift_enable", 1.0 if lift else 0.0)
	_deform.append(m)
	return m


func _mesh(mesh: Mesh, mat: Material, parent: Node3D, node_name: String, shadow: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (shadow and cast_shadows) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build() -> void:
	_ensure_shared()
	_info = Builder.get_meshes()
	_hinge = _info["hinge"]
	var p: Dictionary = _info["params"]
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	_model.scale = Vector3.ONE * body_length

	_skin = _deform_material(SKIN_SHADER, true)
	_skin.set_shader_parameter(&"gill_u0", p["gill_u0"])
	_skin.set_shader_parameter(&"gill_sp", p["gill_sp"])
	_skin.set_shader_parameter(&"gill_slant", p["gill_slant"])
	_skin.set_shader_parameter(&"detail_normal", _detail_tex)
	_skin.set_shader_parameter(&"pattern_noise", _pattern_tex)
	_skin_jaw = _skin.duplicate() as ShaderMaterial
	_skin_jaw.set_shader_parameter(&"lift_enable", 0.0)
	_deform.append(_skin_jaw)
	_teeth_up = _deform_material(TEETH_SHADER, true)
	_teeth_low = _deform_material(TEETH_SHADER, false)
	_cavity = _deform_material(CAVITY_SHADER, true)

	_mesh(_info["body"], _skin, _model, "Body", true)
	_mesh(_info["upper_teeth"], _teeth_up, _model, "UpperTeeth", false)
	_mesh(_info["cavity"], _cavity, _model, "MouthCavity", false)

	_jaw_pivot = Node3D.new()
	_jaw_pivot.name = "JawPivot"
	_jaw_pivot.position = _hinge
	_model.add_child(_jaw_pivot)
	var jaw := _mesh(_info["jaw"], _skin_jaw, _jaw_pivot, "Jaw", true)
	jaw.position = -_hinge
	var lower := _mesh(_info["lower_teeth"], _teeth_low, _jaw_pivot, "LowerTeeth", false)
	lower.position = -_hinge
	_mouth_marker = Marker3D.new()
	_mouth_marker.name = "MouthMarker"
	_mouth_marker.position = (_info["mouth_tip"] as Vector3) - _hinge
	_jaw_pivot.add_child(_mouth_marker)

	# Upper head pivot: rigid parts that rise with the snout when the jaw gapes.
	_head = Node3D.new()
	_head.name = "HeadPivot"
	_head.position = _hinge
	_model.add_child(_head)
	_upper_marker = Marker3D.new()
	_upper_marker.position = (_info["palate_front"] as Vector3) - _hinge
	_head.add_child(_upper_marker)
	_build_eyes()
	_build_relics()

	_dorsal_tip = Marker3D.new()
	_dorsal_tip.name = "DorsalTip"
	_dorsal_tip.position = _info["dorsal_tip"]
	_model.add_child(_dorsal_tip)
	_dorsal_root = Marker3D.new()
	_dorsal_root.name = "DorsalRoot"
	_dorsal_root.position = _info["dorsal_root"]
	_model.add_child(_dorsal_root)
	set_wounds(_wounds)


func _build_eyes() -> void:
	_eye_mat = ShaderMaterial.new()
	_eye_mat.shader = EYE_SHADER
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_glow_mat.billboard_keep_scale = true
	_glow_mat.albedo_texture = _glow_tex
	_glow_mat.albedo_color = Color(1.0, 0.42, 0.1, 0.85)
	_glow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_glow_mat.disable_receive_shadows = true
	var r: float = _info["eye_radius"]
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = r
	eye_mesh.height = r * 2.0
	eye_mesh.radial_segments = 20
	eye_mesh.rings = 10
	var halo := QuadMesh.new()
	halo.size = Vector2(r * 7.0, r * 7.0)
	var eyes: Array = _info["eyes"]
	var normals: Array = _info["eye_normals"]
	for i in eyes.size():
		var pos: Vector3 = eyes[i]
		var nrm: Vector3 = normals[i]
		var eye := MeshInstance3D.new()
		eye.name = "Eye%d" % i
		eye.mesh = eye_mesh
		eye.material_override = _eye_mat
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Local +X looks along the outward eye normal.
		var x := nrm.normalized()
		var y := Vector3.UP - x * x.dot(Vector3.UP)
		y = y.normalized()
		var z := x.cross(y)
		eye.transform = Transform3D(Basis(x, y, z), pos - _hinge)
		_head.add_child(eye)
		var glow := MeshInstance3D.new()
		glow.name = "EyeGlow%d" % i
		glow.mesh = halo
		glow.material_override = _glow_mat
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		glow.position = pos - _hinge + nrm * r * 1.6
		_head.add_child(glow)


func _build_relics() -> void:
	# Broken harpoon + frayed line (rigid; the body barely bends there).
	var hp: Dictionary = _info["harpoon"]
	var shaft := Builder.tube(hp["shaft"], 0.0017, 0.0013, 7)
	_mesh(shaft, _rust_mat, _model, "Harpoon", true)
	var barb_pts := PackedVector3Array()
	var a: Vector3 = hp["anchor"]
	var d: Vector3 = hp["dir"]
	var side := d.cross(Vector3.UP).normalized()
	barb_pts.append(a + d * 0.006)
	barb_pts.append(a + d * 0.014 + side * 0.006)
	_mesh(Builder.tube(barb_pts, 0.0011, 0.0004, 5), _rust_mat, _model, "HarpoonBarb", false)
	_mesh(Builder.tube(hp["rope"], 0.0008, 0.0005, 5), _rope_mat, _model, "HarpoonLine", false)
	# Rusty hooks with broken line at the corner of the mouth (ride with the head lift).
	var hooks: Array = _info["hooks"]
	for i in hooks.size():
		var h: Dictionary = hooks[i]
		var hm := MeshInstance3D.new()
		hm.mesh = Builder.tube(h["hook"], 0.0007, 0.0004, 5)
		hm.material_override = _rust_mat
		hm.position = -_hinge
		hm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_head.add_child(hm)
		var lm := MeshInstance3D.new()
		lm.mesh = Builder.tube(h["line"], 0.00035, 0.00025, 4)
		lm.material_override = _rope_mat
		lm.position = -_hinge
		lm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_head.add_child(lm)


# ------------------------------------------------------------------ animation

func _current_mouth() -> float:
	var m := _mouth
	if _bite_t >= 0.0:
		if _bite_t < 0.12:
			m = lerpf(_bite_from, 1.0, _bite_t / 0.12)
		elif _bite_t < 0.22:
			m = lerpf(1.0, 0.0, (_bite_t - 0.12) / 0.1)
		elif _bite_t < 0.5:
			m = 0.0
		else:
			m = lerpf(0.0, _mouth, smoothstep(0.5, 0.8, _bite_t))
	return m


func _process(delta: float) -> void:
	if _skin == null:
		return
	_time += delta
	_swim = lerpf(_swim, _swim_target, clampf(delta * 2.0, 0.0, 1.0))
	_turn = lerpf(_turn, _turn_target, clampf(delta * 2.5, 0.0, 1.0))
	_mouth = lerpf(_mouth, _mouth_target, clampf(delta * 5.0, 0.0, 1.0))
	_flash = maxf(0.0, _flash - delta * 3.5)
	_eye = lerpf(_eye, _eye_target, clampf(delta * (0.8 if _dead else 3.0), 0.0, 1.0))
	if _bite_t >= 0.0:
		_bite_t += delta
		if _bite_t > 0.8:
			_bite_t = -1.0
	var thrash := 0.0
	if _thrash_t >= 0.0:
		_thrash_t += delta
		thrash = sin(_thrash_t * 19.0) * 0.55 * exp(-_thrash_t * 3.0)
		if _thrash_t > 1.4:
			_thrash_t = -1.0

	var s1 := minf(_swim, 1.0)
	var s2 := maxf(_swim - 1.0, 0.0)
	var freq := 0.16 + 0.42 * s1 + 0.28 * s2
	_phase = fmod(_phase + TAU * freq * delta, TAU * 1000.0)
	var amp := 0.016 + 0.03 * s1 + 0.008 * s2
	var m := _current_mouth()
	var lift := m * LIFT_MAX
	for mat in _deform:
		mat.set_shader_parameter(&"swim_phase", _phase)
		mat.set_shader_parameter(&"swim_amp", amp)
		mat.set_shader_parameter(&"turn_bend", clampf(_turn + thrash, -1.2, 1.2))
		mat.set_shader_parameter(&"head_lift", lift)
	_skin.set_shader_parameter(&"flash", _flash)
	_skin_jaw.set_shader_parameter(&"flash", _flash)
	var pulse := 1.0 + 0.12 * sin(_time * 2.3)
	_eye_mat.set_shader_parameter(&"glow", _eye * pulse)
	_glow_mat.albedo_color = Color(1.0, 0.42, 0.1, clampf(0.85 * _eye * pulse, 0.0, 1.0))
	_jaw_pivot.rotation.x = -m * JAW_MAX
	_head.rotation.x = lift
	# The whole head swings a little with the thrash.
	_model.rotation.y = thrash * 0.12
