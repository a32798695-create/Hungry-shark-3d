extends "res://ecosystem/creatures/creature_base.gd"
## Crab: scuttles sideways over the shallow seabed, hides from the shark.

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const CRAB_SHADER := preload("res://ecosystem/creatures/crab.gdshader")

static var _mesh: Mesh

var _mat: ShaderMaterial
var _idle: float = 0.0
var _side: float = 1.0


func _init() -> void:
	kind = &"crab"
	hit_radius = 0.3
	cruise_speed = 0.7
	flee_speed = 2.2
	flee_radius = 5.0
	turn_rate = 3.0


func _build() -> void:
	if _mesh == null:
		_mesh = _build_mesh()
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	_mat = ShaderMaterial.new()
	_mat.shader = CRAB_SHADER
	_mat.set_shader_parameter("time_offset", _rng.randf() * 10.0)
	mi.material_override = _mat
	mi.visibility_range_end = 60.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var s := _rng.randf_range(0.8, 1.3)
	mi.scale = Vector3.ONE * s
	add_child(mi)
	_idle = _rng.randf_range(1.0, 5.0)


static func _build_mesh() -> Mesh:
	var mb := MeshBuilder.new()
	mb.use_uv2 = true
	var shell := Color(0.85, 0.32, 0.12)
	var under := Color(0.98, 0.78, 0.55)
	mb.part = 0.0
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, 0.07, 0)), Vector3(0.15, 0.06, 0.11), under, 7, 12, shell, -0.1)
	for s in [-1.0, 1.0]:
		# eye stalks
		mb.cylinder(Transform3D(Basis(), Vector3(s * 0.04, 0.1, -0.08)), 0.05, 0.008, 0.007, shell, 4, false)
		mb.ellipsoid(Transform3D(Basis(), Vector3(s * 0.04, 0.155, -0.08)), Vector3.ONE * 0.014, Color(0.05, 0.05, 0.05), 4, 6)
	# legs: 4 per side, two segments each
	mb.part = 1.0
	for s in [-1.0, 1.0]:
		for k in 4:
			var z := lerpf(-0.06, 0.08, float(k) / 3.0)
			var hip := Vector3(s * 0.12, 0.06, z)
			var knee := Vector3(s * 0.23, 0.1, z + 0.02 * (float(k) - 1.5))
			var foot := Vector3(s * 0.3, 0.0, z + 0.04 * (float(k) - 1.5))
			var phase := fmod(float(k) * 0.5 + (0.25 if s > 0.0 else 0.0), 1.0)
			_seg(mb, hip, knee, 0.014, shell, phase)
			_seg(mb, knee, foot, 0.01, shell, phase)
	# claws
	mb.part = 2.0
	for s in [-1.0, 1.0]:
		var arm_a := Vector3(s * 0.1, 0.07, -0.08)
		var arm_b := Vector3(s * 0.17, 0.09, -0.17)
		_seg(mb, arm_a, arm_b, 0.02, shell, 0.0)
		mb.ellipsoid(Transform3D(Basis(Vector3.UP, s * 0.4), arm_b + Vector3(s * 0.01, 0.0, -0.05)), Vector3(0.035, 0.03, 0.06), shell, 5, 8)
		mb.ellipsoid(Transform3D(Basis(Vector3.UP, s * 0.2), arm_b + Vector3(s * 0.03, 0.0, -0.1)), Vector3(0.012, 0.014, 0.04), under, 4, 6)
	return mb.commit()


static func _seg(mb: MeshBuilder, a: Vector3, b: Vector3, r: float, c: Color, phase: float) -> void:
	var dir := b - a
	var up := dir.normalized()
	var side := up.cross(Vector3.FORWARD)
	if side.length_squared() < 0.001:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	var start := mb.verts.size()
	mb.cylinder(Transform3D(Basis(side, up, side.cross(up)), a), dir.length(), r, r * 0.8, c, 5, false)
	for i in range(start, mb.verts.size()):
		mb.uv2s[i] = Vector2(mb.uv2s[i].x, phase)


func _think(delta: float) -> void:
	var p := global_position
	var moving := false
	if _threat > 0.0:
		# scuttle sideways away from the shark
		var away := away_from_player()
		away.y = 0.0
		velocity = velocity.lerp(away.normalized() * flee_speed, clampf(delta * 4.0, 0.0, 1.0))
		moving = true
	else:
		_idle -= delta
		if _idle <= 0.0:
			_retarget -= delta
			if _retarget <= 0.0 or Vector2(p.x - _target.x, p.z - _target.z).length() < 0.4:
				_target = p + Vector3(_rng.randf_range(-3, 3), 0, _rng.randf_range(-3, 3))
				_retarget = _rng.randf_range(2.0, 5.0)
				if _rng.randf() < 0.4:
					_idle = _rng.randf_range(1.5, 6.0)
			var to := _target - p
			to.y = 0.0
			velocity = velocity.lerp(to.normalized() * cruise_speed, clampf(delta * 3.0, 0.0, 1.0))
			moving = true
		else:
			velocity = velocity.lerp(Vector3.ZERO, clampf(delta * 5.0, 0.0, 1.0))
	p += velocity * delta
	p = WorldInfo.clamp_to_world(p)
	var depth := WorldInfo.get_depth(p.x, p.z)
	if depth < 0.6:
		p.z += 0.03 # don't walk out on the beach
	p.y = WorldInfo.get_terrain_height(p.x, p.z) + 0.01
	global_position = p
	# crabs walk sideways: body X axis along the velocity
	if velocity.length() > 0.05:
		var dir := velocity.normalized()
		var fwd := dir.cross(Vector3.UP) * _side
		var want := Basis.looking_at(fwd, Vector3.UP)
		global_transform.basis = global_transform.basis.orthonormalized().slerp(want, clampf(delta * 3.0, 0.0, 1.0))
	_mat.set_shader_parameter("scuttle", clampf(velocity.length() / 1.5, 0.0, 1.0) if moving else 0.0)


func _animate(_delta: float) -> void:
	pass
