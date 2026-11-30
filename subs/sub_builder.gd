extends RefCounted
## Procedural submarine meshes, built once and cached (static). Local frame: bow towards
## -Z, origin = hull centre, +Y up. Part ids (UV2.x) must match sub_hull.gdshader.
## Moving parts (propeller, dive planes, rudders, searchlights, operator heads) are
## separate meshes; their pivot positions are the constants below.

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const HULL_SHADER := preload("res://subs/shaders/sub_hull.gdshader")
const DOME_SHADER := preload("res://subs/shaders/sub_dome.gdshader")
const BEAM_SHADER := preload("res://subs/shaders/beam.gdshader")
const GLOW_SHADER := preload("res://subs/shaders/glow.gdshader")

enum { P_HULL, P_METAL, P_PAINT, P_PORT, P_NAV_RED, P_NAV_GREEN, P_STROBE, P_ALARM, P_SCREEN,
	P_INTERIOR, P_BRONZE, P_LENS }

const LENGTH := 13.0
const HALF := 6.5
const R := 1.35
const RY := 0.97                      # vertical flattening of the hull section
const SAIL_S := 7.6
const SAIL_Z := HALF - SAIL_S
const SAIL_BASE := R * 0.75
const SAIL_H := 1.95
const SAIL_TOP := SAIL_BASE + SAIL_H
const DOME_S := 11.5
const DOME_LEN := 1.4

const PROP_POS := Vector3(0.0, 0.0, HALF - 0.28)
const STERN_POS := Vector3(0.0, 0.0, HALF - 1.75)
const SAIL_PLANE_POS := Vector3(0.0, SAIL_BASE + 1.05, SAIL_Z - 0.55)
const LAMP_POS: Array[Vector3] = [Vector3(-1.12, -0.98, HALF - 11.2), Vector3(1.12, -0.98, HALF - 11.2)]
const HEAD_POS: Array[Vector3] = [Vector3(-0.42, 0.2, HALF - 11.41), Vector3(0.42, 0.2, HALF - 11.41)]
const BEACON_POS: Array[Vector3] = [Vector3(0.0, SAIL_TOP + 0.09, SAIL_Z - 0.75), Vector3(0.0, SAIL_TOP + 0.09, SAIL_Z + 0.95)]
const SMOKE_POS: Array[Vector3] = [Vector3(0.3, 1.2, HALF - 4.6), Vector3(-0.2, SAIL_TOP - 0.3, SAIL_Z + 0.4)]

const C_DARK := Color(0.08, 0.085, 0.095)
const C_SAIL := Color(0.19, 0.235, 0.285)
const C_ORANGE := Color(0.95, 0.43, 0.06)
const C_NAVY := Color(0.12, 0.17, 0.34)
const C_SKIN := Color(0.86, 0.64, 0.5)
const C_BRONZE := Color(0.74, 0.53, 0.26)
const C_CABIN := Color(0.24, 0.26, 0.29)

static var _cache: Dictionary = {}


# ------------------------------------------------------------------ materials

static func hull_material() -> ShaderMaterial:
	if not _cache.has("m_hull"):
		var m := ShaderMaterial.new()
		m.shader = HULL_SHADER
		m.set_shader_parameter(&"hull_radius", R)
		_cache["m_hull"] = m
	return _cache["m_hull"]


static func dome_material() -> ShaderMaterial:
	if not _cache.has("m_dome"):
		var m := ShaderMaterial.new()
		m.shader = DOME_SHADER
		_cache["m_dome"] = m
	return _cache["m_dome"]


static func beam_material() -> ShaderMaterial:
	if not _cache.has("m_beam"):
		var m := ShaderMaterial.new()
		m.shader = BEAM_SHADER
		_cache["m_beam"] = m
	return _cache["m_beam"]


static func glow_material() -> ShaderMaterial:
	if not _cache.has("m_glow"):
		var m := ShaderMaterial.new()
		m.shader = GLOW_SHADER
		_cache["m_glow"] = m
	return _cache["m_glow"]


# ------------------------------------------------------------------ helpers

## Hull basis: loft +Y → -Z (towards the bow); loft "rz" → vertical.
static func _hull_xf() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.0, 0.0, HALF))


static func hull_radius(s: float) -> float:
	if s < 0.4:
		return R * 0.27
	if s < 3.9:
		var t := (s - 0.4) / 3.5
		return R * (0.27 + 0.73 * sin(t * PI * 0.5))
	if s > 10.6:
		var t2 := clampf((s - 10.6) / 0.95, 0.0, 1.0)
		return R * (1.0 - 0.035 * t2 * t2)
	return R


static func basis_y(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


static func basis_x(n: Vector3) -> Basis:
	var x := n.normalized()
	var ref := Vector3.FORWARD if absf(x.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var y := (ref - x * ref.dot(x)).normalized()
	var z := x.cross(y)
	return Basis(x, y, z)


static func cyl(mb: MeshBuilder, a: Vector3, b: Vector3, r0: float, r1: float, c: Color, segs: int = 8,
		caps: bool = true) -> void:
	var d := b - a
	if d.length() < 0.001:
		return
	mb.cylinder(Transform3D(basis_y(d), a), d.length(), r0, r1, c, segs, caps)


## Flat ellipsoidal "disc" lying on a surface with outward normal n (portholes, lenses).
static func disc(mb: MeshBuilder, center: Vector3, n: Vector3, radius: float, depth: float, c: Color,
		segs: int = 10) -> void:
	mb.ellipsoid(Transform3D(basis_x(n), center), Vector3(depth, radius, radius), c, 5, segs)


## Tube with inward-facing normals (lining, shroud inner wall).
static func tube_in(mb: MeshBuilder, xf: Transform3D, s0: float, s1: float, rx: float, rz: float, c: Color,
		segs: int = 20) -> void:
	var start := mb.verts.size()
	for i in 2:
		var y := s0 if i == 0 else s1
		for j in segs + 1:
			var th := TAU * float(j) / float(segs)
			var p := Vector3(rx * cos(th), y, rz * sin(th))
			var n := -Vector3(cos(th), 0.0, sin(th))
			mb.add_vertex(xf * p, xf.basis * n, c, Vector2(float(j) / segs, float(i)))
	mb.grid(start, 2, segs + 1)


## Tapered slab (dive plane / rudder / fin). chord_dir points from leading to trailing edge.
static func fin(mb: MeshBuilder, root: Vector3, span_dir: Vector3, span: float, chord_root: float,
		chord_tip: float, thick: float, c: Color, chord_dir: Vector3 = Vector3(0, 0, 1), sweep: float = 0.0) -> void:
	var n := span_dir.cross(chord_dir).normalized()
	var tip := root + span_dir * span + chord_dir * sweep
	var rl := root - chord_dir * chord_root * 0.4
	var rt := root + chord_dir * chord_root * 0.6
	var tl := tip - chord_dir * chord_tip * 0.4
	var tt := tip + chord_dir * chord_tip * 0.6
	var hr := n * thick * 0.5
	var ht := n * thick * 0.25
	var faces := [
		[[rl + hr, rt + hr, tt + ht, tl + ht], n],
		[[rl - hr, rt - hr, tt - ht, tl - ht], -n],
		[[rl + hr, tl + ht, tl - ht, rl - hr], -chord_dir],
		[[rt + hr, rt - hr, tt - ht, tt + ht], chord_dir],
		[[tl + ht, tt + ht, tt - ht, tl - ht], span_dir],
	]
	for f in faces:
		var pts: Array = f[0]
		var fn: Vector3 = f[1]
		var i0 := mb.add_vertex(pts[0], fn, c)
		var i1 := mb.add_vertex(pts[1], fn, c)
		var i2 := mb.add_vertex(pts[2], fn, c)
		var i3 := mb.add_vertex(pts[3], fn, c)
		mb.quad(i0, i1, i2, i3)


static func _new_mb() -> MeshBuilder:
	var mb := MeshBuilder.new()
	mb.use_uv2 = true
	return mb


# ------------------------------------------------------------------ hull (+ sail, interior, dome)

static func get_hull_mesh() -> ArrayMesh:
	if _cache.has("hull"):
		return _cache["hull"]
	var mb := _new_mb()
	var hx := _hull_xf()
	var w := Color.WHITE

	# --- pressure hull
	mb.part = P_HULL
	var s_list: Array[float] = [0.4, 0.6, 0.85, 1.15, 1.5, 1.9, 2.35, 2.85, 3.4, 3.9]
	var s := 4.25
	while s < 10.6:
		s_list.append(s)
		s += 0.35
	for extra in [10.6, 10.85, 11.1, 11.32, 11.56]:
		s_list.append(float(extra))
	var rings: Array = []
	for sv in s_list:
		var r := hull_radius(sv)
		rings.append([sv, r, r * RY, w])
	mb.loft(hx, rings, 30, true, false)

	# --- keel skid, deck hatch, rails
	mb.part = P_METAL
	mb.box(Transform3D(Basis(), Vector3(0, -R * RY - 0.06, HALF - 7.0)), Vector3(0.22, 0.2, 7.0), C_DARK)
	mb.cylinder(Transform3D(Basis(), Vector3(0, R * RY - 0.03, HALF - 5.1)), 0.1, 0.34, 0.34, C_DARK, 14)
	for sx in [-0.45, 0.45]:
		var top := R * RY * sqrt(1.0 - pow(0.45 / R, 2.0))
		var z0 := HALF - 2.9
		var z1 := HALF - 5.7
		cyl(mb, Vector3(sx, top + 0.3, z0), Vector3(sx, top + 0.3, z1), 0.022, 0.022, C_DARK, 6, false)
		var k := 0
		while k < 5:
			var zz := lerpf(z0, z1, float(k) / 4.0)
			cyl(mb, Vector3(sx, top - 0.05, zz), Vector3(sx, top + 0.3, zz), 0.018, 0.018, C_DARK, 5, false)
			k += 1

	# --- bow thruster tunnels and portholes
	for side in [-1.0, 1.0]:
		var ty := -0.35
		var tx := R * sqrt(1.0 - pow(ty / (R * RY), 2.0))
		mb.part = P_METAL
		disc(mb, Vector3(side * tx, ty, HALF - 10.0), Vector3(side * tx / (R * R), ty / pow(R * RY, 2.0), 0), 0.2, 0.025, Color(0.02, 0.02, 0.025))
		for ps in [4.3, 5.0, 9.7, 10.25]:
			var py := 0.3
			var px := R * sqrt(1.0 - pow(py / (R * RY), 2.0))
			var pn := Vector3(side * px / (R * R), py / pow(R * RY, 2.0), 0.0)
			var pc := Vector3(side * px, py, HALF - float(ps))
			mb.part = P_METAL
			disc(mb, pc, pn, 0.2, 0.035, C_DARK)
			mb.part = P_PORT
			disc(mb, pc, pn, 0.155, 0.052, w)
		# bow alarm strobes beside the dome frame
		mb.part = P_ALARM
		mb.ellipsoid(Transform3D(Basis(), Vector3(side * 0.98, 0.72, HALF - 11.25)), Vector3(0.07, 0.07, 0.07), w, 5, 8)

	# --- searchlight brackets
	mb.part = P_METAL
	for lp in LAMP_POS:
		var root := Vector3(signf(lp.x) * 0.92, -0.85, lp.z + 0.1)
		cyl(mb, root, lp + Vector3(0, 0, 0.12), 0.06, 0.05, C_DARK, 6)
		mb.ellipsoid(Transform3D(Basis(), lp + Vector3(0, 0, 0.12)), Vector3(0.09, 0.09, 0.09), C_DARK, 5, 8)

	# --- sail / conning tower
	mb.part = P_PAINT
	var sx0 := Transform3D(Basis(), Vector3(0, SAIL_BASE, SAIL_Z))
	mb.loft(sx0, [
		[0.0, 0.46, 1.75, C_SAIL],
		[0.7, 0.44, 1.68, C_SAIL],
		[1.3, 0.41, 1.58, C_SAIL],
		[1.62, 0.38, 1.5, C_SAIL],
		[1.62, 0.38, 1.5, C_ORANGE],
		[1.85, 0.34, 1.42, C_ORANGE],
		[SAIL_H, 0.25, 1.2, C_SAIL],
	], 22, false, true)
	# sail windows (side + front)
	for side in [-1.0, 1.0]:
		for zr in [-1.2, -0.8]:
			var ry := 1.42
			var rx := 0.4
			var rz := 1.55
			var xx := rx * sqrt(maxf(1.0 - pow(zr / rz, 2.0), 0.0))
			var nn := Vector3(side * xx / (rx * rx), 0.0, zr / (rz * rz))
			mb.part = P_METAL
			disc(mb, Vector3(side * xx, SAIL_BASE + ry, SAIL_Z + zr), nn, 0.1, 0.025, C_DARK)
			mb.part = P_PORT
			disc(mb, Vector3(side * xx, SAIL_BASE + ry, SAIL_Z + zr), nn, 0.075, 0.035, w)
		mb.part = P_PORT
		disc(mb, Vector3(side * 0.12, SAIL_BASE + 1.42, SAIL_Z - 1.53), Vector3(side * 0.25, 0, -1), 0.07, 0.03, w)
		# nav lights
		mb.part = P_METAL
		mb.ellipsoid(Transform3D(Basis(), Vector3(side * 0.37, SAIL_BASE + 1.15, SAIL_Z - 0.9)), Vector3(0.05, 0.07, 0.09), C_DARK, 5, 8)
		mb.part = P_NAV_RED if side < 0.0 else P_NAV_GREEN
		mb.ellipsoid(Transform3D(Basis(), Vector3(side * 0.41, SAIL_BASE + 1.15, SAIL_Z - 0.9)), Vector3(0.035, 0.05, 0.06), w, 5, 8)
	# masts, periscope, antenna, strobe, alarm beacons
	mb.part = P_METAL
	cyl(mb, Vector3(0, SAIL_TOP - 0.05, SAIL_Z + 0.15), Vector3(0, SAIL_TOP + 0.9, SAIL_Z + 0.15), 0.07, 0.06, C_DARK, 8)
	mb.box(Transform3D(Basis(), Vector3(0, SAIL_TOP + 0.95, SAIL_Z + 0.12)), Vector3(0.13, 0.17, 0.22), C_DARK)
	cyl(mb, Vector3(0, SAIL_TOP - 0.05, SAIL_Z + 0.55), Vector3(0, SAIL_TOP + 1.25, SAIL_Z + 0.55), 0.045, 0.035, C_DARK, 6)
	mb.box(Transform3D(Basis(), Vector3(0, SAIL_TOP + 1.25, SAIL_Z + 0.55)), Vector3(0.55, 0.05, 0.08), C_DARK)
	cyl(mb, Vector3(0, SAIL_TOP - 0.05, SAIL_Z - 0.3), Vector3(0, SAIL_TOP + 1.6, SAIL_Z - 0.3), 0.018, 0.01, C_DARK, 5)
	mb.part = P_STROBE
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, SAIL_TOP + 1.62, SAIL_Z - 0.3)), Vector3(0.045, 0.045, 0.045), w, 4, 6)
	for bp in BEACON_POS:
		mb.part = P_METAL
		mb.cylinder(Transform3D(Basis(), bp - Vector3(0, 0.1, 0)), 0.06, 0.08, 0.08, C_DARK, 10)
		mb.part = P_ALARM
		mb.ellipsoid(Transform3D(Basis(), bp), Vector3(0.09, 0.08, 0.09), w, 5, 10)

	# --- propeller shroud (duct) + struts
	mb.part = P_PAINT
	mb.loft(hx, [
		[-0.25, 0.86, 0.86, C_DARK],
		[0.0, 0.925, 0.925, C_DARK],
		[0.0, 0.925, 0.925, C_ORANGE],
		[0.3, 0.94, 0.94, C_ORANGE],
		[0.3, 0.94, 0.94, C_DARK],
		[0.8, 0.88, 0.88, C_DARK],
	], 26, false, false)
	tube_in(mb, hx, -0.25, 0.8, 0.82, 0.82, C_DARK, 26)
	mb.loft(hx, [[0.8, 0.82, 0.82, C_DARK], [0.8, 0.88, 0.88, C_DARK]], 26, false, false)
	mb.loft(hx, [[-0.25, 0.82, 0.82, C_DARK], [-0.25, 0.86, 0.86, C_DARK]], 26, false, false)
	mb.part = P_METAL
	for k in 4:
		var a := PI * 0.25 + float(k) * PI * 0.5
		var dir := Vector3(cos(a), sin(a), 0.0)
		cyl(mb, dir * 0.45 + Vector3(0, 0, HALF - 0.62), dir * 0.84 + Vector3(0, 0, HALF - 0.55), 0.04, 0.035, C_DARK, 5, false)

	# --- dome frame, cabin lining, bulkhead, floor
	var rd := hull_radius(DOME_S)
	mb.part = P_METAL
	mb.loft(hx, [
		[DOME_S - 0.12, rd * 0.99, rd * 0.99 * RY, C_DARK],
		[DOME_S - 0.12, rd * 1.03, rd * 1.03 * RY, C_DARK],
		[DOME_S + 0.1, rd * 1.03, rd * 1.03 * RY, C_DARK],
		[DOME_S + 0.1, rd * 0.99, rd * 0.99 * RY, C_DARK],
	], 30, false, false)
	mb.part = P_INTERIOR
	tube_in(mb, hx, 10.6, DOME_S + 0.12, rd * 0.985, rd * 0.985 * RY, C_CABIN, 24)
	mb.loft(hx, [[10.6, R * 0.99, R * 0.99 * RY, Color(0.2, 0.22, 0.25)], [10.66, R * 0.99, R * 0.99 * RY, Color(0.2, 0.22, 0.25)]], 24, true, true)
	mb.box(Transform3D(Basis(), Vector3(0, -0.66, HALF - 11.38)), Vector3(1.8, 0.08, 1.45), Color(0.2, 0.2, 0.22))
	# bulkhead panels
	mb.part = P_SCREEN
	mb.box(Transform3D(Basis(), Vector3(-0.55, 0.45, HALF - 10.67)), Vector3(0.35, 0.22, 0.02), w)
	mb.box(Transform3D(Basis(), Vector3(0.55, 0.45, HALF - 10.67)), Vector3(0.35, 0.22, 0.02), w)
	# console
	mb.part = P_INTERIOR
	mb.box(Transform3D(Basis(), Vector3(0, -0.45, HALF - 12.12)), Vector3(1.5, 0.34, 0.3), Color(0.16, 0.17, 0.19))
	var pb := Basis(Vector3.RIGHT, 0.6)
	var pc := Vector3(0, -0.24, HALF - 12.06)
	mb.box(Transform3D(pb, pc), Vector3(1.5, 0.06, 0.34), Color(0.13, 0.14, 0.16))
	var pn := pb * Vector3.UP
	mb.part = P_SCREEN
	mb.box(Transform3D(pb, pc + pn * 0.035 + Vector3(-0.42, 0, 0)), Vector3(0.42, 0.02, 0.24), w)
	mb.box(Transform3D(pb, pc + pn * 0.035 + Vector3(0.42, 0, 0)), Vector3(0.42, 0.02, 0.24), w)
	mb.box(Transform3D(pb, pc + pn * 0.035), Vector3(0.28, 0.02, 0.2), w)
	# seats + operator bodies
	for hp in HEAD_POS:
		var x := hp.x
		var z0 := HALF - 11.38
		mb.part = P_INTERIOR
		mb.box(Transform3D(Basis(), Vector3(x, -0.42, z0)), Vector3(0.46, 0.1, 0.44), Color(0.12, 0.12, 0.14))
		mb.box(Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3(x, -0.1, z0 + 0.24)), Vector3(0.44, 0.6, 0.08), Color(0.12, 0.12, 0.14))
		mb.loft(Transform3D(Basis(Vector3.RIGHT, -0.12), Vector3(x, 0.0, z0)), [
			[-0.37, 0.15, 0.11, C_NAVY],
			[-0.12, 0.16, 0.115, C_NAVY],
			[0.06, 0.19, 0.11, C_NAVY],
			[0.15, 0.15, 0.09, C_NAVY],
			[0.21, 0.055, 0.055, C_NAVY],
		], 12, true, true)
		for lx in [-0.09, 0.09]:
			var hip := Vector3(x + lx, -0.36, z0)
			var knee := Vector3(x + lx, -0.33, z0 - 0.42)
			var foot := Vector3(x + lx, -0.6, z0 - 0.48)
			cyl(mb, hip, knee, 0.075, 0.06, C_NAVY, 8)
			cyl(mb, knee, foot, 0.055, 0.045, C_NAVY, 8)
			mb.box(Transform3D(Basis(), foot + Vector3(0, -0.02, -0.06)), Vector3(0.1, 0.07, 0.2), Color(0.05, 0.05, 0.05))
		for ax in [-1.0, 1.0]:
			var sh := Vector3(x + ax * 0.2, 0.1, z0 - 0.03)
			var el := Vector3(x + ax * 0.24, -0.1, z0 - 0.24)
			var ha := Vector3(x + ax * 0.15, -0.17, z0 - 0.55)
			cyl(mb, sh, el, 0.055, 0.047, C_NAVY, 7)
			cyl(mb, el, ha, 0.045, 0.038, C_NAVY, 7)
			mb.ellipsoid(Transform3D(Basis(), ha), Vector3(0.04, 0.03, 0.05), C_SKIN, 4, 6)
			mb.ellipsoid(Transform3D(Basis(), sh + Vector3(ax * 0.02, 0.0, 0.0)), Vector3(0.06, 0.05, 0.06), C_ORANGE, 4, 6)

	var mesh := mb.commit(hull_material())

	# --- transparent dome (second surface)
	var md := _new_mb()
	var dr: Array = []
	for i in 11:
		var phi := PI * 0.5 * float(i) / 10.0
		var rr := maxf(rd * cos(phi), 0.001)
		dr.append([DOME_S + DOME_LEN * sin(phi), rr, rr * RY, Color.WHITE])
	md.loft(hx, dr, 30, false, false)
	md.commit(dome_material(), mesh)
	_cache["hull"] = mesh
	return mesh


# ------------------------------------------------------------------ moving parts

static func get_prop_mesh() -> ArrayMesh:
	if _cache.has("prop"):
		return _cache["prop"]
	var mb := _new_mb()
	mb.part = P_BRONZE
	mb.ellipsoid(Transform3D.IDENTITY, Vector3(0.21, 0.21, 0.3), C_BRONZE, 6, 12)
	cyl(mb, Vector3(0, 0, 0.12), Vector3(0, 0, 0.5), 0.17, 0.02, C_BRONZE, 10, false)
	for k in 5:
		var a := float(k) * TAU / 5.0
		var u := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var v := (t * cos(0.62) + Vector3(0, 0, 1) * sin(0.62)).normalized()
		var pts := [
			u * 0.17 - v * 0.13,
			u * 0.48 - v * 0.2 + t * 0.03,
			u * 0.76 - v * 0.04,
			u * 0.72 + v * 0.07,
			u * 0.45 + v * 0.16,
			u * 0.17 + v * 0.12,
		]
		mb.polygon(Transform3D.IDENTITY, pts, C_BRONZE, u.cross(v).normalized(), true)
	_cache["prop"] = mb.commit(hull_material())
	return _cache["prop"]


static func get_sail_planes_mesh() -> ArrayMesh:
	if _cache.has("sail_planes"):
		return _cache["sail_planes"]
	var mb := _new_mb()
	mb.part = P_PAINT
	for side in [-1.0, 1.0]:
		var sd := Vector3(side, 0, 0)
		fin(mb, sd * 0.3, sd, 0.98, 0.8, 0.55, 0.1, C_SAIL, Vector3(0, 0, 1), 0.1)
		fin(mb, sd * 1.27, sd, 0.18, 0.55, 0.45, 0.06, C_ORANGE, Vector3(0, 0, 1), 0.03)
	_cache["sail_planes"] = mb.commit(hull_material())
	return _cache["sail_planes"]


static func get_stern_planes_mesh() -> ArrayMesh:
	if _cache.has("stern_planes"):
		return _cache["stern_planes"]
	var mb := _new_mb()
	mb.part = P_PAINT
	for side in [-1.0, 1.0]:
		var sd := Vector3(side, 0, 0)
		fin(mb, sd * 0.55, sd, 1.25, 1.05, 0.66, 0.13, C_SAIL, Vector3(0, 0, 1), 0.22)
		fin(mb, sd * 1.79, sd, 0.22, 0.66, 0.55, 0.07, C_ORANGE, Vector3(0, 0, 1), 0.05)
	_cache["stern_planes"] = mb.commit(hull_material())
	return _cache["stern_planes"]


static func get_rudder_mesh() -> ArrayMesh:
	if _cache.has("rudder"):
		return _cache["rudder"]
	var mb := _new_mb()
	mb.part = P_PAINT
	fin(mb, Vector3(0, 0.55, 0), Vector3.UP, 1.1, 1.05, 0.62, 0.13, C_SAIL, Vector3(0, 0, 1), 0.25)
	fin(mb, Vector3(0, 1.64, 0), Vector3.UP, 0.2, 0.62, 0.52, 0.07, C_ORANGE, Vector3(0, 0, 1), 0.05)
	fin(mb, Vector3(0, -0.55, 0), Vector3.DOWN, 1.0, 1.0, 0.62, 0.13, C_SAIL, Vector3(0, 0, 1), 0.22)
	_cache["rudder"] = mb.commit(hull_material())
	return _cache["rudder"]


## Searchlight housing; faces -Z, origin at the pivot.
static func get_lamp_mesh() -> ArrayMesh:
	if _cache.has("lamp"):
		return _cache["lamp"]
	var mb := _new_mb()
	mb.part = P_METAL
	var lx := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO)
	mb.loft(lx, [
		[-0.18, 0.11, 0.11, C_DARK],
		[-0.04, 0.155, 0.155, C_DARK],
		[0.17, 0.185, 0.185, C_DARK],
		[0.24, 0.195, 0.195, Color(0.25, 0.26, 0.28)],
	], 14, true, false)
	for k in 4:
		var zz := -0.02 - float(k) * 0.045
		mb.loft(lx, [[-zz - 0.01, 0.16, 0.16, C_DARK], [-zz - 0.01, 0.18, 0.18, C_DARK]], 14, false, false)
	mb.part = P_LENS
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, 0, -0.235)), Vector3(0.17, 0.17, 0.03), Color.WHITE, 5, 14)
	_cache["lamp"] = mb.commit(hull_material())
	return _cache["lamp"]


## Operator head with headset; origin at the neck, faces -Z.
static func get_head_mesh() -> ArrayMesh:
	if _cache.has("head"):
		return _cache["head"]
	var mb := _new_mb()
	mb.part = P_INTERIOR
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, 0.11, 0)), Vector3(0.09, 0.115, 0.1), C_SKIN, 7, 10)
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, 0.155, 0.018)), Vector3(0.096, 0.085, 0.1), Color(0.18, 0.11, 0.06), 6, 10)
	for sx in [-1.0, 1.0]:
		mb.ellipsoid(Transform3D(Basis(), Vector3(sx * 0.095, 0.1, 0)), Vector3(0.03, 0.045, 0.045), Color(0.06, 0.06, 0.07), 4, 8)
		mb.ellipsoid(Transform3D(Basis(), Vector3(sx * 0.034, 0.13, -0.092)), Vector3(0.014, 0.01, 0.008), Color(0.05, 0.04, 0.04), 3, 5)
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, 0.228, 0)), Vector3(0.1, 0.018, 0.025), Color(0.06, 0.06, 0.07), 3, 8)
	cyl(mb, Vector3(-0.1, 0.09, -0.02), Vector3(-0.03, 0.06, -0.11), 0.008, 0.008, Color(0.06, 0.06, 0.07), 4, false)
	_cache["head"] = mb.commit(hull_material())
	return _cache["head"]


## Unit cone along -Z (apex at origin, radius 1 at z = -1). UV.y = 0..1 along the beam.
## Scale x/y by the end radius and z by the length.
static func get_beam_mesh() -> ArrayMesh:
	if _cache.has("beam"):
		return _cache["beam"]
	var mb := MeshBuilder.new()
	var vs: Array[float] = [0.0, 0.04, 0.1, 0.2, 0.34, 0.5, 0.7, 1.0]
	var segs := 18
	var start := mb.verts.size()
	for v in vs:
		var r := 0.035 + 0.965 * v
		for j in segs + 1:
			var th := TAU * float(j) / float(segs)
			var n := Vector3(cos(th), sin(th), 0.965).normalized()
			mb.add_vertex(Vector3(r * cos(th), r * sin(th), -v), n, Color.WHITE, Vector2(float(j) / segs, v))
	mb.grid(start, vs.size(), segs + 1)
	_cache["beam"] = mb.commit(beam_material())
	return _cache["beam"]


static func get_glow_mesh() -> QuadMesh:
	if _cache.has("glow"):
		return _cache["glow"]
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = glow_material()
	_cache["glow"] = q
	return q
