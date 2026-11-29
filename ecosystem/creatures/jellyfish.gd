extends "res://ecosystem/creatures/creature_base.gd"
## Jellyfish: drifts and pulses upward, glows, stings the shark on contact.

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const JELLY_SHADER := preload("res://ecosystem/creatures/jelly.gdshader")
const STING_DAMAGE := 5.0
const PALETTES := [
	[Color(0.9, 0.55, 0.95), Color(0.7, 0.35, 1.0)],
	[Color(0.55, 0.85, 1.0), Color(0.2, 0.8, 1.0)],
	[Color(1.0, 0.6, 0.5), Color(1.0, 0.45, 0.35)],
]

static var _mesh: Mesh
static var _mats: Array = []

var _mi: MeshInstance3D
var _sting_cd: float = 0.0
var _phase: float = 0.0


func _init() -> void:
	kind = &"jellyfish"
	hit_radius = 0.45
	cruise_speed = 0.4
	flee_speed = 0.6
	flee_radius = 3.0
	turn_rate = 0.5


func _build() -> void:
	if _mesh == null:
		_mesh = _build_mesh()
		for pal in PALETTES:
			var m := ShaderMaterial.new()
			m.shader = JELLY_SHADER
			m.set_shader_parameter("bell_color", pal[0])
			m.set_shader_parameter("glow_color", pal[1])
			_mats.append(m)
	_mi = MeshInstance3D.new()
	_mi.mesh = _mesh
	_mi.material_override = _mats[_rng.randi() % _mats.size()]
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mi.visibility_range_end = 90.0
	var s := _rng.randf_range(0.7, 1.3)
	_mi.scale = Vector3.ONE * s
	hit_radius *= s
	_phase = _rng.randf() * TAU
	_mi.set_instance_shader_parameter(&"phase", _phase)
	add_child(_mi)


static func _build_mesh() -> Mesh:
	var mb := MeshBuilder.new()
	mb.use_uv2 = true
	# bell: dome from top (y=0.2) to rim (y=0), slightly flared rim
	mb.part = 0.0
	var rings: Array = []
	for i in 9:
		var t := float(i) / 8.0
		var ang := t * PI * 0.5
		var r := sin(ang) * 0.26 + t * t * 0.03
		var y := cos(ang) * 0.2
		rings.append([y, maxf(r, 0.001), maxf(r, 0.001), Color.WHITE])
	rings.reverse()
	mb.loft(Transform3D.IDENTITY, rings, 16, false, false)
	# inner bell + oral arms
	mb.part = 1.0
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, 0.06, 0)), Vector3(0.13, 0.08, 0.13), Color.WHITE, 6, 10)
	for k in 4:
		var a := float(k) / 4.0 * TAU
		var x := cos(a) * 0.05
		var z := sin(a) * 0.05
		mb.loft(Transform3D(Basis(), Vector3(x, 0.02, z)), [
			[-0.45, 0.012, 0.03, Color.WHITE], [-0.2, 0.03, 0.05, Color.WHITE], [0.0, 0.03, 0.04, Color.WHITE]], 6, false, false)
	# tentacles: thin ribbons hanging from the rim
	mb.part = 2.0
	for k in 14:
		var a2 := float(k) / 14.0 * TAU
		var rx := cos(a2) * 0.24
		var rz := sin(a2) * 0.24
		var length := 0.8 + fmod(float(k) * 0.37, 0.5)
		var base := mb.verts.size()
		var segs := 8
		var side := Vector3(-sin(a2), 0, cos(a2)) * 0.012
		for j in segs + 1:
			var t2 := float(j) / segs
			var p := Vector3(rx, -t2 * length, rz)
			var n := Vector3(cos(a2), 0, sin(a2))
			mb.add_vertex(p - side, n, Color.WHITE, Vector2(0, t2), t2)
			mb.add_vertex(p + side, n, Color.WHITE, Vector2(1, t2), t2)
		for j in segs:
			var i0 := base + j * 2
			mb.quad(i0, i0 + 1, i0 + 3, i0 + 2)
	return mb.commit()


func _think(delta: float) -> void:
	_retarget -= delta
	if _retarget <= 0.0:
		_pick_target()
	# drift + pulse-driven rise (matches the shader pulse)
	var pulse := pow(0.5 + 0.5 * sin(_time * 2.2 + _phase), 3.0)
	var drift := (_target - global_position)
	drift.y = 0.0
	drift = drift.normalized() * cruise_speed * 0.5 if drift.length() > 0.5 else Vector3.ZERO
	velocity = velocity.lerp(drift + Vector3(0, pulse * 0.5 - 0.18, 0), clampf(delta * 1.5, 0.0, 1.0))
	global_position += velocity * delta
	clamp_in_water(1.5, 0.4)
	_sting(delta)


func _sting(delta: float) -> void:
	_sting_cd -= delta
	if _sting_cd > 0.0 or not is_instance_valid(_player):
		return
	var d := _player.global_position.distance_to(global_position)
	var reach := hit_radius + 0.9
	if d < reach and _player.has_method("apply_damage"):
		var frenzy: bool = _player.has_method("is_frenzy") and _player.is_frenzy()
		if not frenzy:
			_player.apply_damage(STING_DAMAGE, self, global_position)
		_sting_cd = 0.9


func _animate(_delta: float) -> void:
	pass
