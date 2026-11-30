extends "res://ecosystem/creatures/creature_base.gd"
## Sea turtle: paddles with the front flippers, surfaces to breathe, flees the shark.

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const SHELL_SHADER := preload("res://ecosystem/creatures/shell.gdshader")

static var _shell_mesh: Mesh
static var _body_mesh: Mesh
static var _front_flipper: Mesh
static var _rear_flipper: Mesh
static var _skin_mat: StandardMaterial3D
static var _shell_mat: ShaderMaterial

var _flippers: Array[Node3D] = []
var _visual: Node3D
var _breathe_timer: float = 20.0
var _surfacing: bool = false


func _init() -> void:
	kind = &"turtle"
	hit_radius = 0.7
	cruise_speed = 1.3
	flee_speed = 3.6
	flee_radius = 8.0
	turn_rate = 1.3


func _build() -> void:
	_ensure_meshes()
	_visual = Node3D.new()
	add_child(_visual)
	var s := _rng.randf_range(0.85, 1.15)
	_visual.scale = Vector3.ONE * s
	hit_radius *= s
	var shell := MeshInstance3D.new()
	shell.mesh = _shell_mesh
	shell.material_override = _shell_mat
	_visual.add_child(shell)
	var body := MeshInstance3D.new()
	body.mesh = _body_mesh
	body.material_override = _skin_mat
	_visual.add_child(body)
	for i in 4:
		var front := i < 2
		var side := -1.0 if i % 2 == 0 else 1.0
		var pivot := Node3D.new()
		pivot.position = Vector3(side * 0.3, -0.03, -0.28) if front else Vector3(side * 0.24, -0.04, 0.4)
		_visual.add_child(pivot)
		var fm := MeshInstance3D.new()
		fm.mesh = _front_flipper if front else _rear_flipper
		fm.material_override = _skin_mat
		fm.scale = Vector3(side, 1.0, 1.0)
		pivot.add_child(fm)
		_flippers.append(pivot)
	for c in _visual.get_children():
		if c is GeometryInstance3D:
			(c as GeometryInstance3D).visibility_range_end = 140.0
	_breathe_timer = _rng.randf_range(12.0, 40.0)


static func _ensure_meshes() -> void:
	if _shell_mesh:
		return
	_skin_mat = make_vc_material(0.55)
	_shell_mat = ShaderMaterial.new()
	_shell_mat.shader = SHELL_SHADER
	var mb := MeshBuilder.new()
	# Domed carapace with a slight ridge, flat plastron below.
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, 0.02, 0.02)), Vector3(0.42, 0.17, 0.56), Color.WHITE, 10, 18)
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, -0.03, 0.02)), Vector3(0.38, 0.06, 0.5), Color.WHITE, 6, 14)
	_shell_mesh = mb.commit()
	var skin := Color(0.42, 0.5, 0.3)
	var light := Color(0.78, 0.74, 0.52)
	var b := MeshBuilder.new()
	# neck + head + beak + eyes + tail
	b.ellipsoid(Transform3D(Basis(), Vector3(0, 0.0, -0.5)), Vector3(0.1, 0.08, 0.16), skin, 6, 10)
	b.ellipsoid(Transform3D(Basis(), Vector3(0, 0.03, -0.68)), Vector3(0.1, 0.085, 0.13), light, 8, 12, skin, -0.25)
	b.ellipsoid(Transform3D(Basis(), Vector3(0, 0.0, -0.79)), Vector3(0.05, 0.04, 0.05), Color(0.55, 0.5, 0.35), 5, 8)
	for side in [-1.0, 1.0]:
		b.ellipsoid(Transform3D(Basis(), Vector3(side * 0.075, 0.06, -0.72)), Vector3(0.022, 0.025, 0.025), Color(0.03, 0.03, 0.03), 5, 8)
	b.ellipsoid(Transform3D(Basis(), Vector3(0, -0.02, 0.6)), Vector3(0.05, 0.03, 0.12), skin, 5, 8)
	_body_mesh = b.commit()
	# Paddle flippers extend along +X (mirrored with scale.x = -1 for the left side).
	var f := MeshBuilder.new()
	f.ellipsoid(Transform3D(Basis(Vector3.UP, -0.35), Vector3(0.3, 0, 0.05)), Vector3(0.34, 0.025, 0.1), skin, 6, 12, Color(0.3, 0.38, 0.2), 0.3)
	_front_flipper = f.commit()
	var r := MeshBuilder.new()
	r.ellipsoid(Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.1, 0, 0.06)), Vector3(0.14, 0.02, 0.08), skin, 5, 10)
	_rear_flipper = r.commit()


func _think(delta: float) -> void:
	_retarget -= delta
	_breathe_timer -= delta
	if _breathe_timer <= 0.0 and not _surfacing:
		_surfacing = true
		_target = global_position + Vector3(_rng.randf_range(-6, 6), 0, _rng.randf_range(-6, 6))
		_target.y = WorldInfo.WATER_LEVEL - 0.35
	if _surfacing and not SolidAvoid.is_free(global_position + Vector3(0, 3.0, 0), 1.0):
		# under a cave roof: swim on and try to breathe later
		_surfacing = false
		_breathe_timer = 6.0
		_pick_target()
	if _surfacing and global_position.y > WorldInfo.WATER_LEVEL - 0.6:
		_surfacing = false
		_breathe_timer = _rng.randf_range(25.0, 50.0)
		_pick_target()
	elif _retarget <= 0.0 or global_position.distance_to(_target) < 1.5:
		if not _surfacing:
			_pick_target()
	var desired := (_target - global_position).normalized() * cruise_speed
	if _threat > 0.0:
		var away := away_from_player()
		away.y -= 0.3
		desired = desired.lerp(away.normalized() * flee_speed, _threat)
	steer(desired, delta, false)
	clamp_in_water(0.5, 0.25)


func _animate(_delta: float) -> void:
	var sp := velocity.length()
	var w := _time * (2.0 + sp * 1.2)
	for i in _flippers.size():
		var pivot: Node3D = _flippers[i]
		var side := -1.0 if i % 2 == 0 else 1.0
		if i < 2:
			pivot.rotation = Vector3(0.0, cos(w) * 0.45 * side, sin(w) * 0.65 * side)
		else:
			pivot.rotation = Vector3(0.0, sin(w * 0.8) * 0.3 * side, sin(w) * 0.2 * side)
	_visual.position.y = sin(w) * 0.03
	_visual.rotation.x = sin(w + 1.0) * 0.04
