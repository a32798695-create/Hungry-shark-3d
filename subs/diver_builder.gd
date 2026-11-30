extends RefCounted
## Procedural scuba diver: Skeleton3D (13 bones) + one rigidly skinned mesh (one draw
## call). Geometry, material and Skin are built once and shared by every diver; the
## per-diver colours (wetsuit stripes, fins, tank) are instance uniforms of diver.gdshader.
## Rest pose: standing, facing -Z, feet at y = 0, tank on the back (+Z).

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const DIVER_SHADER := preload("res://subs/shaders/diver.gdshader")

enum { B_HIPS, B_CHEST, B_HEAD, B_UARM_L, B_FARM_L, B_UARM_R, B_FARM_R, B_THIGH_L, B_SHIN_L, B_FOOT_L,
	B_THIGH_R, B_SHIN_R, B_FOOT_R }
const BONE_NAMES := ["hips", "chest", "head", "upper_arm_l", "forearm_l", "upper_arm_r",
	"forearm_r", "thigh_l", "shin_l", "foot_l", "thigh_r", "shin_r", "foot_r"]
const BONE_PARENTS := [-1, 0, 1, 1, 3, 1, 5, 0, 7, 8, 0, 10, 11]
const BONE_OFFSETS: Array[Vector3] = [
	Vector3(0, 0.95, 0), Vector3(0, 0.22, 0), Vector3(0, 0.36, 0),
	Vector3(-0.2, 0.25, 0), Vector3(0, -0.28, 0), Vector3(0.2, 0.25, 0), Vector3(0, -0.28, 0),
	Vector3(-0.095, -0.07, 0), Vector3(0, -0.4, 0), Vector3(0, -0.42, 0),
	Vector3(0.095, -0.07, 0), Vector3(0, -0.4, 0), Vector3(0, -0.42, 0),
]
## Material ids (UV2.x) — must match diver.gdshader.
enum { M_SUIT, M_RUBBER, M_TANK, M_GLASS, M_LENS, M_FIN, M_SKIN, M_CHROME, M_BCD }

## Body centre in rest space (the diver node origin sits here).
const CENTER_Y := 1.1
## Offsets from bone rest origins (for BoneAttachment3D children).
const MOUTH_FROM_HEAD := Vector3(0.0, 0.03, -0.17)
const LENS_FROM_FOREARM := Vector3(0.0, -0.43, -0.035)

const C_SUIT := Color(0.055, 0.06, 0.07)
const C_RUBBER := Color(0.03, 0.03, 0.035)
const C_BCD := Color(0.13, 0.14, 0.16)
const C_SKIN := Color(0.84, 0.64, 0.52)
const C_STRIPE := Color(1, 1, 1, 0)      # alpha 0 → painted in stripe_color
const C_TORCH := Color(0.95, 0.72, 0.1)
const C_LEAD := Color(0.26, 0.27, 0.28)

static var _mesh: ArrayMesh
static var _material: ShaderMaterial
static var _skin: Skin


static func get_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = DIVER_SHADER
	return _material


static func create_skeleton() -> Skeleton3D:
	var sk := Skeleton3D.new()
	for i in BONE_NAMES.size():
		sk.add_bone(BONE_NAMES[i])
		var idx := sk.get_bone_count() - 1
		var parent: int = BONE_PARENTS[i]
		if parent >= 0:
			sk.set_bone_parent(idx, parent)
		sk.set_bone_rest(idx, Transform3D(Basis(), BONE_OFFSETS[i]))
	sk.reset_bone_poses()
	return sk


static func get_skin(sk: Skeleton3D) -> Skin:
	if _skin == null:
		_skin = sk.create_skin_from_rest_transforms()
	return _skin


static func rest_global(bone: int) -> Vector3:
	var p := Vector3.ZERO
	var b := bone
	while b >= 0:
		p += BONE_OFFSETS[b]
		b = int(BONE_PARENTS[b])
	return p


static func get_mesh() -> ArrayMesh:
	if _mesh == null:
		_mesh = _build()
	return _mesh


# ------------------------------------------------------------------ helpers

## Vertical loft (rings ascending in y): [y, rx, rz, stripe(bool)]; no caps (joints cover the ends).
static func _loft(mb: MeshBuilder, cx: float, cz: float, rings: Array, base: Color, side: bool, segs: int = 12) -> void:
	var start := mb.verts.size()
	var n_r := rings.size()
	for i in n_r:
		var r: Array = rings[i]
		var prev: Array = rings[maxi(i - 1, 0)]
		var next: Array = rings[mini(i + 1, n_r - 1)]
		var dy := float(next[0]) - float(prev[0])
		var dr := (float(next[1]) + float(next[2])) * 0.5 - (float(prev[1]) + float(prev[2])) * 0.5
		var slope := 0.0 if absf(dy) < 0.0001 else -dr / dy
		var col := C_STRIPE if (r.size() > 3 and bool(r[3])) else base
		for j in segs + 1:
			var th := TAU * float(j) / float(segs)
			var rx: float = r[1]
			var rz: float = r[2]
			var p := Vector3(cx + rx * cos(th), float(r[0]), cz + rz * sin(th))
			var n := Vector3(cos(th) / rx, 0.0, sin(th) / rz).normalized()
			n.y = slope
			mb.add_vertex(p, n, col, Vector2(float(j) / segs, float(r[0])), 1.0 if side else 0.0)
	mb.grid(start, n_r, segs + 1)


static func _ell(mb: MeshBuilder, mat: int, c: Vector3, radii: Vector3, col: Color, rings: int = 6, segs: int = 10) -> void:
	mb.part = mat
	mb.ellipsoid(Transform3D(Basis(), c), radii, col, rings, segs)


static func _box(mb: MeshBuilder, mat: int, c: Vector3, size: Vector3, col: Color) -> void:
	mb.part = mat
	mb.box(Transform3D(Basis(), c), size, col)


static func _cyl(mb: MeshBuilder, mat: int, a: Vector3, b: Vector3, r0: float, r1: float, col: Color, segs: int = 6) -> void:
	var d := b - a
	if d.length() < 0.001:
		return
	var y := d.normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	mb.part = mat
	mb.cylinder(Transform3D(Basis(x, y, z), a), d.length(), r0, r1, col, segs, true)


static func _hose(mb: MeshBuilder, pts: Array, r: float) -> void:
	for i in pts.size() - 1:
		_cyl(mb, M_RUBBER, pts[i], pts[i + 1], r, r, C_RUBBER, 5)
		if i > 0:
			_ell(mb, M_RUBBER, pts[i], Vector3(r, r, r), C_RUBBER, 3, 5)


# ------------------------------------------------------------------ build

static func _build() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.use_bones = true
	mb.use_uv2 = true

	# ---- hips: pelvis, weight belt
	mb.bone = B_HIPS
	mb.part = M_SUIT
	_loft(mb, 0.0, 0.0, [[0.8, 0.12, 0.095], [0.87, 0.155, 0.105], [0.95, 0.16, 0.11], [1.04, 0.15, 0.105]], C_SUIT, true, 14)
	for sx in [-1.0, 1.0]:
		_ell(mb, M_SUIT, Vector3(sx * 0.095, 0.86, 0.0), Vector3(0.085, 0.09, 0.09), C_SUIT)
	mb.part = M_RUBBER
	_loft(mb, 0.0, 0.0, [[0.955, 0.168, 0.118], [1.0, 0.168, 0.118]], C_RUBBER, false, 14)
	_box(mb, M_CHROME, Vector3(0, 0.978, -0.122), Vector3(0.065, 0.045, 0.02), Color(0.8, 0.8, 0.82))
	for wp in [Vector3(-0.12, 0.978, -0.085), Vector3(0.12, 0.978, -0.085), Vector3(-0.155, 0.978, 0.04), Vector3(0.155, 0.978, 0.04)]:
		_box(mb, M_RUBBER, wp, Vector3(0.06, 0.05, 0.04), C_LEAD)

	# ---- chest: torso, BCD, tank, hoses
	mb.bone = B_CHEST
	mb.part = M_SUIT
	_loft(mb, 0.0, 0.0, [[1.0, 0.148, 0.104], [1.12, 0.155, 0.108], [1.25, 0.18, 0.118], [1.38, 0.195, 0.112],
		[1.45, 0.16, 0.09], [1.52, 0.07, 0.068]], C_SUIT, true, 14)
	for sx in [-1.0, 1.0]:
		_ell(mb, M_SUIT, Vector3(sx * 0.19, 1.415, 0.0), Vector3(0.072, 0.068, 0.072), C_SUIT)
		_box(mb, M_BCD, Vector3(sx * 0.11, 1.432, 0.0), Vector3(0.06, 0.03, 0.24), C_STRIPE)
	mb.part = M_BCD
	_loft(mb, 0.0, 0.012, [[1.07, 0.172, 0.133, true], [1.11, 0.174, 0.135, true], [1.11, 0.174, 0.135],
		[1.22, 0.19, 0.142], [1.33, 0.204, 0.142], [1.4, 0.198, 0.128]], C_BCD, false, 14)
	_hose(mb, [Vector3(-0.12, 1.42, -0.06), Vector3(-0.175, 1.3, -0.14), Vector3(-0.16, 1.17, -0.15)], 0.013)
	_box(mb, M_CHROME, Vector3(-0.16, 1.15, -0.15), Vector3(0.03, 0.04, 0.03), Color(0.8, 0.8, 0.82))
	# tank
	_cyl(mb, M_TANK, Vector3(0, 1.02, 0.235), Vector3(0, 1.52, 0.235), 0.093, 0.093, Color.WHITE, 12)
	_ell(mb, M_TANK, Vector3(0, 1.52, 0.235), Vector3(0.093, 0.065, 0.093), Color.WHITE, 6, 12)
	_ell(mb, M_TANK, Vector3(0, 1.02, 0.235), Vector3(0.093, 0.04, 0.093), Color.WHITE, 5, 12)
	mb.part = M_BCD
	_loft(mb, 0.0, 0.235, [[1.18, 0.097, 0.097], [1.23, 0.097, 0.097]], C_RUBBER, false, 12)
	_loft(mb, 0.0, 0.235, [[1.38, 0.097, 0.097], [1.42, 0.097, 0.097]], C_RUBBER, false, 12)
	_cyl(mb, M_CHROME, Vector3(0, 1.55, 0.235), Vector3(0, 1.63, 0.235), 0.022, 0.02, Color(0.82, 0.82, 0.84), 8)
	_ell(mb, M_RUBBER, Vector3(0, 1.64, 0.235), Vector3(0.032, 0.012, 0.032), C_RUBBER, 3, 8)
	_ell(mb, M_CHROME, Vector3(0.045, 1.6, 0.235), Vector3(0.035, 0.03, 0.035), Color(0.82, 0.82, 0.84), 4, 8)
	_hose(mb, [Vector3(0.06, 1.6, 0.235), Vector3(0.15, 1.62, 0.12), Vector3(0.15, 1.58, -0.06), Vector3(0.05, 1.575, -0.13)], 0.012)
	_hose(mb, [Vector3(-0.04, 1.59, 0.235), Vector3(-0.18, 1.42, 0.16), Vector3(-0.21, 1.14, 0.06)], 0.011)
	_box(mb, M_RUBBER, Vector3(-0.215, 1.09, 0.05), Vector3(0.055, 0.085, 0.035), C_RUBBER)
	_ell(mb, M_GLASS, Vector3(-0.215, 1.095, 0.03), Vector3(0.022, 0.03, 0.006), Color.WHITE, 3, 8)

	# ---- head: hood, mask, regulator
	mb.bone = B_HEAD
	_ell(mb, M_SUIT, Vector3(0, 1.635, 0.005), Vector3(0.098, 0.125, 0.11), C_SUIT, 8, 12)
	_ell(mb, M_SKIN, Vector3(0, 1.6, -0.08), Vector3(0.068, 0.072, 0.05), C_SKIN, 6, 10)
	_ell(mb, M_RUBBER, Vector3(0, 1.645, -0.098), Vector3(0.09, 0.054, 0.042), C_STRIPE, 6, 12)
	_ell(mb, M_GLASS, Vector3(0, 1.645, -0.122), Vector3(0.076, 0.042, 0.024), Color.WHITE, 6, 12)
	_box(mb, M_RUBBER, Vector3(0, 1.645, -0.14), Vector3(0.01, 0.04, 0.016), C_RUBBER)
	mb.part = M_RUBBER
	_loft(mb, 0.0, 0.005, [[1.632, 0.104, 0.117], [1.658, 0.104, 0.117]], C_RUBBER, false, 14)
	_box(mb, M_RUBBER, Vector3(0.01, 1.555, -0.136), Vector3(0.056, 0.05, 0.04), C_RUBBER)
	_ell(mb, M_RUBBER, Vector3(0.01, 1.556, -0.158), Vector3(0.023, 0.023, 0.012), C_STRIPE, 4, 8)
	_box(mb, M_RUBBER, Vector3(0.01, 1.524, -0.13), Vector3(0.075, 0.016, 0.026), C_RUBBER)

	# ---- arms
	for side in 2:
		var sx := -1.0 if side == 0 else 1.0
		var x := 0.2 * sx
		mb.bone = B_UARM_L if side == 0 else B_UARM_R
		mb.part = M_SUIT
		_loft(mb, x, 0.0, [[1.14, 0.046, 0.046], [1.3, 0.05, 0.05], [1.33, 0.051, 0.051, true], [1.37, 0.053, 0.053, true],
			[1.37, 0.053, 0.053], [1.43, 0.056, 0.056]], C_SUIT, true, 10)
		mb.bone = B_FARM_L if side == 0 else B_FARM_R
		_ell(mb, M_SUIT, Vector3(x, 1.14, 0.0), Vector3(0.046, 0.046, 0.046), C_SUIT, 5, 8)
		mb.part = M_SUIT
		_loft(mb, x, 0.0, [[0.87, 0.035, 0.035], [0.9, 0.037, 0.037, true], [0.93, 0.038, 0.038, true],
			[0.93, 0.038, 0.038], [1.14, 0.046, 0.046]], C_SUIT, true, 10)
		_ell(mb, M_RUBBER, Vector3(x, 0.83, -0.005), Vector3(0.037, 0.06, 0.028), C_RUBBER, 5, 8)
		if side == 1:
			_cyl(mb, M_RUBBER, Vector3(x, 0.93, -0.035), Vector3(x, 0.76, -0.035), 0.026, 0.026, C_TORCH, 8)
			_cyl(mb, M_RUBBER, Vector3(x, 0.765, -0.035), Vector3(x, 0.72, -0.035), 0.027, 0.037, C_RUBBER, 10)
			_ell(mb, M_LENS, Vector3(x, 0.718, -0.035), Vector3(0.032, 0.006, 0.032), Color.WHITE, 3, 10)
		else:
			_box(mb, M_RUBBER, Vector3(x, 0.96, -0.04), Vector3(0.05, 0.055, 0.025), C_RUBBER)
			_box(mb, M_GLASS, Vector3(x, 0.96, -0.054), Vector3(0.036, 0.04, 0.004), Color.WHITE)

	# ---- legs + fins
	for side in 2:
		var sx2 := -1.0 if side == 0 else 1.0
		var lx := 0.095 * sx2
		mb.bone = B_THIGH_L if side == 0 else B_THIGH_R
		mb.part = M_SUIT
		_loft(mb, lx, 0.0, [[0.49, 0.058, 0.06], [0.53, 0.06, 0.062, true], [0.58, 0.063, 0.066, true],
			[0.58, 0.063, 0.066], [0.72, 0.073, 0.077], [0.88, 0.086, 0.089]], C_SUIT, true, 12)
		mb.bone = B_SHIN_L if side == 0 else B_SHIN_R
		_ell(mb, M_SUIT, Vector3(lx, 0.48, 0.0), Vector3(0.058, 0.06, 0.06), C_SUIT, 5, 8)
		mb.part = M_SUIT
		_loft(mb, lx, 0.0, [[0.09, 0.038, 0.042], [0.3, 0.05, 0.055], [0.47, 0.056, 0.06]], C_SUIT, true, 12)
		mb.bone = B_FOOT_L if side == 0 else B_FOOT_R
		_ell(mb, M_RUBBER, Vector3(lx, 0.06, -0.02), Vector3(0.045, 0.07, 0.058), C_RUBBER, 5, 8)
		_ell(mb, M_FIN, Vector3(lx, 0.01, -0.028), Vector3(0.052, 0.085, 0.064), Color(0.55, 0.55, 0.55), 5, 8)
		mb.part = M_FIN
		var fz := -0.03
		var pts := [Vector3(lx, -0.26, fz),
			Vector3(lx - 0.05, 0.0, fz), Vector3(lx - 0.11, -0.25, fz), Vector3(lx - 0.125, -0.57, fz),
			Vector3(lx, -0.5, fz), Vector3(lx + 0.125, -0.57, fz), Vector3(lx + 0.11, -0.25, fz),
			Vector3(lx + 0.05, 0.0, fz), Vector3(lx - 0.05, 0.0, fz)]
		mb.polygon(Transform3D.IDENTITY, pts, Color.WHITE, Vector3(0, 0, 1), true)
		for ex in [-1.0, 1.0]:
			_cyl(mb, M_FIN, Vector3(lx + ex * 0.05, 0.0, fz), Vector3(lx + ex * 0.122, -0.56, fz), 0.009, 0.006, Color(0.45, 0.45, 0.45), 4)

	return mb.commit(get_material())
