extends "res://ecosystem/creatures/creature_base.gd"
## Giant glowing jellyfish (Edibles kind &"giant_jellyfish"): 1.6–2 m translucent pulsing bell,
## glowing organs, long glowing tentacles (≈5 m) that give a mild sting. Lives inside / next to
## the caves (spawned by res://caves/cave_fauna.gd); drifts slowly in 3D around `home`.

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const GIANT_SHADER := preload("res://ecosystem/creatures/giant_jelly.gdshader")
const STING_DAMAGE := 7.0
const STING_COOLDOWN := 1.4
const TENTACLE_LENGTH := 5.2
const PALETTES := [
	[Color(0.55, 0.72, 1.0), Color(0.3, 0.85, 1.0), Color(0.85, 0.4, 1.0)],
	[Color(0.9, 0.6, 1.0), Color(0.8, 0.35, 1.0), Color(0.35, 0.95, 0.9)],
	[Color(0.6, 1.0, 0.85), Color(0.25, 1.0, 0.7), Color(1.0, 0.6, 0.3)],
]

static var _mesh: Mesh
static var _mats: Array = []

var _mi: MeshInstance3D
var _sting_cd: float = 0.0
var _phase: float = 0.0
var _scale: float = 1.0


func _init() -> void:
	kind = &"giant_jellyfish"
	hit_radius = 1.0
	cruise_speed = 0.35
	flee_speed = 0.5
	flee_radius = 4.0
	turn_rate = 0.4
	home_radius = 6.0
	solid_clearance = 1.8


func _build() -> void:
	if _mesh == null:
		_mesh = _build_mesh()
		for pal in PALETTES:
			var m := ShaderMaterial.new()
			m.shader = GIANT_SHADER
			m.set_shader_parameter("bell_color", pal[0])
			m.set_shader_parameter("glow_color", pal[1])
			m.set_shader_parameter("glow_color2", pal[2])
			_mats.append(m)
	_mi = MeshInstance3D.new()
	_mi.mesh = _mesh
	_mi.material_override = _mats[_rng.randi() % _mats.size()]
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mi.extra_cull_margin = 3.0
	_mi.visibility_range_end = 110.0
	_scale = _rng.randf_range(0.82, 1.0)
	_mi.scale = Vector3.ONE * _scale
	hit_radius = _scale
	_phase = _rng.randf() * TAU
	_mi.set_instance_shader_parameter(&"phase", _phase)
	add_child(_mi)


func _pick_target() -> void:
	_target = home
	for i in 8:
		var q := home + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.35, 0.35), _rng.randf_range(-1, 1)) * home_radius
		if WorldInfo.is_open_water(q, solid_clearance + 0.5):
			_target = q
			break
	_retarget = _rng.randf_range(10.0, 18.0)


func _think(delta: float) -> void:
	_retarget -= delta
	if _retarget <= 0.0 or global_position.distance_to(_target) < 1.0:
		_pick_target()
	var pulse := pow(0.5 + 0.5 * sin(_time * 1.4 + _phase), 3.0)
	var to := _target - global_position
	var drift := to.normalized() * cruise_speed if to.length() > 0.5 else Vector3.ZERO
	drift.y *= 0.5
	if _threat > 0.0:
		drift = drift.lerp(away_from_player() * flee_speed, _threat)
	velocity = velocity.lerp(drift + Vector3(0, pulse * 0.32 - 0.1, 0), clampf(delta * 1.2, 0.0, 1.0))
	global_position += velocity * delta
	# keep the long tentacles off the floor
	clamp_in_water(TENTACLE_LENGTH * _scale * 0.55, 1.5)
	var below := WorldInfo.get_solid_distance(global_position - Vector3(0, TENTACLE_LENGTH * _scale * 0.5, 0))
	if below < 0.8:
		global_position.y += (0.8 - below) * 0.5
	_mi.set_instance_shader_parameter(&"drift", velocity * 0.6)
	rotation.y += delta * 0.05
	_sting(delta)


func _sting(delta: float) -> void:
	_sting_cd -= delta
	if _sting_cd > 0.0 or not is_instance_valid(_player):
		return
	var pp := _player.global_position
	var top := global_position
	var bottom := global_position - Vector3(0, TENTACLE_LENGTH * _scale, 0)
	var seg := bottom - top
	var t := clampf((pp - top).dot(seg) / seg.length_squared(), 0.0, 1.0)
	var d := pp.distance_to(top + seg * t)
	if d < hit_radius + 0.9 and _player.has_method("apply_damage"):
		var frenzy: bool = _player.has_method("is_frenzy") and _player.is_frenzy()
		if not frenzy:
			_player.apply_damage(STING_DAMAGE, self, pp)
			if _player.has_method("apply_knockback"):
				var away := (pp - (top + seg * t))
				away.y *= 0.3
				_player.apply_knockback(away.normalized() * 3.0 if away.length() > 0.01 else Vector3.UP * 2.0)
		_sting_cd = STING_COOLDOWN


static func _build_mesh() -> Mesh:
	var mb := MeshBuilder.new()
	mb.use_uv2 = true
	var w := Color.WHITE
	var rings := 12
	var segs := 32
	var h := 0.75
	# bell (apex → scalloped rim)
	mb.part = 0.0
	var start := mb.verts.size()
	for i in rings + 1:
		var t := float(i) / rings
		var ang := t * PI * 0.5
		for j in segs + 1:
			var a := TAU * float(j) / segs
			var scal := 1.0 + 0.07 * sin(a * 16.0) * t * t
			var r := (sin(ang) * 1.0 + t * t * 0.05) * scal
			var y := cos(ang) * h
			var n := Vector3(cos(a) * sin(ang), cos(ang) * 1.3, sin(a) * sin(ang)).normalized()
			mb.add_vertex(Vector3(cos(a) * r, y, sin(a) * r), n, w, Vector2(float(j) / segs, t), t)
	mb.grid(start, rings + 1, segs + 1)
	# glowing organs (four lobes inside the bell)
	mb.part = 1.0
	for k in 4:
		var a2 := TAU * (float(k) + 0.5) / 4.0
		mb.ellipsoid(Transform3D(Basis(Vector3.UP, -a2), Vector3(cos(a2) * 0.3, 0.38, sin(a2) * 0.3)), Vector3(0.12, 0.08, 0.26), w, 5, 8)
	# frilly oral arms
	mb.part = 2.0
	for k in 4:
		var a3 := TAU * float(k) / 4.0
		var base := mb.verts.size()
		var n2 := 18
		for j in n2 + 1:
			var t2 := float(j) / n2
			var tw := a3 + t2 * 1.8
			var c := Vector3(cos(tw) * 0.13, 0.15 - t2 * 3.0, sin(tw) * 0.13)
			var wd := (0.22 + 0.08 * sin(t2 * 24.0)) * (1.0 - t2 * 0.6)
			var side := Vector3(-sin(tw), 0, cos(tw)) * wd
			var nn := Vector3(cos(tw), 0, sin(tw))
			mb.add_vertex(c - side, nn, w, Vector2(0, t2), t2)
			mb.add_vertex(c + side, nn, w, Vector2(1, t2), t2)
		for j in n2:
			var i0 := base + j * 2
			mb.quad(i0, i0 + 1, i0 + 3, i0 + 2)
	# long tentacles from the rim
	mb.part = 3.0
	for k in 28:
		var a4 := TAU * float(k) / 28.0
		var rx := cos(a4) * 0.97
		var rz := sin(a4) * 0.97
		var length := TENTACLE_LENGTH * (0.75 + fmod(float(k) * 0.618, 1.0) * 0.35)
		var base2 := mb.verts.size()
		var n3 := 14
		var side2 := Vector3(-sin(a4), 0, cos(a4)) * 0.022
		for j in n3 + 1:
			var t3 := float(j) / n3
			var p := Vector3(rx * (1.0 - t3 * 0.25), 0.02 - t3 * length, rz * (1.0 - t3 * 0.25))
			var nn2 := Vector3(cos(a4), 0, sin(a4))
			mb.add_vertex(p - side2, nn2, w, Vector2(0, t3), t3)
			mb.add_vertex(p + side2, nn2, w, Vector2(1, t3), t3)
		for j in n3:
			var i1 := base2 + j * 2
			mb.quad(i1, i1 + 1, i1 + 3, i1 + 2)
	return mb.commit()
