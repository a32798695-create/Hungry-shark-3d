extends RefCounted
## Procedural geometry helpers on top of SurfaceTool (module 4).
## Godot front faces are CLOCKWISE when seen from the outside; every helper here
## follows that rule so SurfaceTool.generate_normals() produces outward normals.
## Smooth groups: vertices sharing a position AND a smooth group get averaged
## normals; each helper call gets its own group (crisp seams between parts),
## boxes use group -1 (flat shading).

static var _group: int = 100


static func next_group() -> int:
	_group += 1
	if _group > 2000000:
		_group = 100
	return _group


static func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## Quad a-b-c-d given clockwise as seen from the front side.
static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	tri(st, a, b, c)
	tri(st, a, c, d)


## Grid surface: rows[i] are PackedVector3Array of equal length. With flip=false the
## front side is the one where (d col) x (d row) points.
static func strip(st: SurfaceTool, rows: Array, flip: bool) -> void:
	for i in rows.size() - 1:
		var r0: PackedVector3Array = rows[i]
		var r1: PackedVector3Array = rows[i + 1]
		for j in r0.size() - 1:
			if flip:
				quad(st, r0[j], r0[j + 1], r1[j + 1], r1[j])
			else:
				quad(st, r1[j], r1[j + 1], r0[j + 1], r0[j])


## Closed ring around an axis. Points run counter-clockwise when seen from +axis.
## `n` is a reference direction perpendicular to the axis. exponent 2 = ellipse,
## larger = squarer (superellipse).
static func ring_axis(center: Vector3, axis: Vector3, n: Vector3, r1: float, r2: float,
		exponent: float = 2.0, segments: int = 12) -> PackedVector3Array:
	var t := axis.normalized()
	var nn := (n - t * t.dot(n)).normalized()
	var b := t.cross(nn)
	var pts := PackedVector3Array()
	var e := 2.0 / maxf(exponent, 0.1)
	for m in segments:
		var th := TAU * float(m) / float(segments)
		var c := cos(th)
		var s := sin(th)
		var x := r1 * signf(c) * pow(absf(c), e)
		var z := r2 * signf(s) * pow(absf(s), e)
		pts.append(center + nn * x + b * z)
	return pts


## Horizontal ring (around +Y), rx along X, rz along Z.
static func ring(center: Vector3, rx: float, rz: float, exponent: float = 2.0, segments: int = 12) -> PackedVector3Array:
	return ring_axis(center, Vector3.UP, Vector3.RIGHT, rx, rz, exponent, segments)


static func centroid(pts: PackedVector3Array) -> Vector3:
	var c := Vector3.ZERO
	for p in pts:
		c += p
	return c / maxf(float(pts.size()), 1.0)


## Skin consecutive rings (same point count, CCW seen from the loft direction).
static func loft(st: SurfaceTool, rings: Array, cap_start: bool = false, cap_end: bool = false, group: int = -2) -> void:
	st.set_smooth_group(next_group() if group == -2 else group)
	for k in rings.size() - 1:
		var a: PackedVector3Array = rings[k]
		var b: PackedVector3Array = rings[k + 1]
		var n := a.size()
		for m in n:
			var m1 := (m + 1) % n
			quad(st, a[m], b[m], b[m1], a[m1])
	if cap_start:
		var r0: PackedVector3Array = rings[0]
		var c0 := centroid(r0)
		st.set_smooth_group(-1)
		for m in r0.size():
			tri(st, c0, r0[m], r0[(m + 1) % r0.size()])
	if cap_end:
		var r1: PackedVector3Array = rings[rings.size() - 1]
		var c1 := centroid(r1)
		st.set_smooth_group(-1)
		for m in r1.size():
			tri(st, c1, r1[(m + 1) % r1.size()], r1[m])


static func xform_points(pts: PackedVector3Array, xf: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = xf * pts[i]
	return out


## Flat-shaded box.
static func box(st: SurfaceTool, xf: Transform3D, size: Vector3) -> void:
	var h := size * 0.5
	var r0 := PackedVector3Array([Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z)])
	var r1 := PackedVector3Array([Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, h.y, h.z)])
	loft(st, [xform_points(r0, xf), xform_points(r1, xf)], true, true, -1)


## Soft "cushion" box: squircle cross-section with bevelled top and bottom.
static func rounded_box(st: SurfaceTool, xf: Transform3D, size: Vector3, bevel: float = 0.25, segments: int = 16) -> void:
	var h := size * 0.5
	var bv := clampf(bevel, 0.02, 0.45)
	var levels := [
		[-h.y, 1.0 - bv * 0.6],
		[-h.y + size.y * bv * 0.5, 1.0],
		[h.y - size.y * bv * 0.5, 1.0],
		[h.y, 1.0 - bv * 0.6],
	]
	var rings := []
	for lv in levels:
		rings.append(xform_points(ring(Vector3(0, lv[0], 0), h.x * lv[1], h.z * lv[1], 4.0, segments), xf))
	loft(st, rings, true, true)


## Vertical cylinder centred at the transform origin.
static func cylinder(st: SurfaceTool, xf: Transform3D, radius: float, height: float, segments: int = 12, caps: bool = true) -> void:
	var r0 := ring(Vector3(0, -height * 0.5, 0), radius, radius, 2.0, segments)
	var r1 := ring(Vector3(0, height * 0.5, 0), radius, radius, 2.0, segments)
	loft(st, [xform_points(r0, xf), xform_points(r1, xf)], caps, caps)


## Tube swept along a polyline (parallel-transport frames).
static func tube(st: SurfaceTool, path: PackedVector3Array, radius: float, sides: int = 6, caps: bool = false) -> void:
	if path.size() < 2:
		return
	var rings := []
	var n := Vector3.ZERO
	for i in path.size():
		var t: Vector3
		if i == 0:
			t = path[1] - path[0]
		elif i == path.size() - 1:
			t = path[i] - path[i - 1]
		else:
			t = path[i + 1] - path[i - 1]
		t = t.normalized()
		if i == 0:
			var ref := Vector3.UP if absf(t.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
			n = (ref - t * t.dot(ref)).normalized()
		else:
			n = (n - t * t.dot(n))
			if n.length() < 0.0001:
				n = (Vector3.RIGHT - t * t.dot(Vector3.RIGHT))
			n = n.normalized()
		rings.append(ring_axis(path[i], t, n, radius, radius, 2.0, sides))
	loft(st, rings, caps, caps)


## Straight tube between two points.
static func rod(st: SurfaceTool, a: Vector3, b: Vector3, radius: float, sides: int = 6) -> void:
	tube(st, PackedVector3Array([a, b]), radius, sides, true)


## Collects one SurfaceTool per material and commits them into one ArrayMesh.
class Batch:
	var tools: Dictionary = {}
	var mats: Dictionary = {}

	func st(mat_name: String) -> SurfaceTool:
		if not tools.has(mat_name):
			var s := SurfaceTool.new()
			s.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[mat_name] = s
		return tools[mat_name]

	func commit(mesh: ArrayMesh = null) -> ArrayMesh:
		var out := mesh if mesh else ArrayMesh.new()
		for mat_name in tools:
			var s: SurfaceTool = tools[mat_name]
			s.generate_normals()
			s.index()
			out = s.commit(out)
			if mats.has(mat_name):
				out.surface_set_material(out.get_surface_count() - 1, mats[mat_name])
		return out
