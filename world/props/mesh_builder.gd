extends RefCounted
## Tiny procedural mesh builder used by the world module.
## Geometry is appended with an optional current transform; every vertex carries
## a colour (vertex-colour albedo) and UV2 = (sway weight, flutter weight).
## Usage:  var mb := MeshBuilder.new(); mb.add_box(...); var mesh := mb.commit()

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
var indices := PackedInt32Array()

## Transform applied to everything added afterwards.
var xform := Transform3D.IDENTITY
## Sway / flutter weights applied to vertices added afterwards (UV2).
var sway := Vector2.ZERO
## If > 0, sway weight is computed from vertex height: clamp(y / sway_height, 0, 1) * sway.x
var sway_height := 0.0


func vertex_count() -> int:
	return verts.size()


func _push(p: Vector3, n: Vector3, c: Color, uv := Vector2.ZERO) -> int:
	var wp := xform * p
	var wn := (xform.basis * n).normalized()
	verts.append(wp)
	normals.append(wn)
	colors.append(c)
	uvs.append(uv)
	var s := sway
	if sway_height > 0.0:
		var k := clampf(wp.y / sway_height, 0.0, 1.0)
		s = Vector2(sway.x * k * k, sway.y)
	uv2s.append(s)
	return verts.size() - 1


## Appends a triangle, auto-correcting the winding so the face points along the
## vertex normals (Godot front faces are clockwise).
func _tri(i0: int, i1: int, i2: int) -> void:
	var a := verts[i0]
	var gn := -(verts[i1] - a).cross(verts[i2] - a)
	var vn := normals[i0] + normals[i1] + normals[i2]
	if gn.dot(vn) < 0.0:
		indices.append_array([i0, i2, i1])
	else:
		indices.append_array([i0, i1, i2])


## Triangle; `n` = outward normal (if zero, computed assuming clockwise front winding).
func add_tri(a: Vector3, b: Vector3, c: Vector3, col: Color, n := Vector3.ZERO) -> void:
	if n == Vector3.ZERO:
		n = -((b - a).cross(c - a)).normalized()
	var i0 := _push(a, n, col)
	var i1 := _push(b, n, col)
	var i2 := _push(c, n, col)
	_tri(i0, i1, i2)


## Quad a-b-c-d (perimeter order); `n` = outward normal (if zero, clockwise front assumed).
func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, n := Vector3.ZERO) -> void:
	if n == Vector3.ZERO:
		n = -((b - a).cross(c - a)).normalized()
	var i0 := _push(a, n, col, Vector2(0, 0))
	var i1 := _push(b, n, col, Vector2(1, 0))
	var i2 := _push(c, n, col, Vector2(1, 1))
	var i3 := _push(d, n, col, Vector2(0, 1))
	_tri(i0, i1, i2)
	_tri(i0, i2, i3)


## Axis-aligned box centred at `center` (in current transform space).
func add_box(center: Vector3, size: Vector3, col: Color, col_top: Color = Color(0, 0, 0, 0)) -> void:
	var h := size * 0.5
	var top := col_top if col_top.a > 0.0 else col
	var p := [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z),
		center + Vector3(h.x, h.y, -h.z), center + Vector3(-h.x, h.y, -h.z),
		center + Vector3(-h.x, -h.y, h.z), center + Vector3(h.x, -h.y, h.z),
		center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z),
	]
	add_quad(p[3], p[2], p[1], p[0], col, Vector3.FORWARD)
	add_quad(p[6], p[7], p[4], p[5], col, Vector3.BACK)
	add_quad(p[7], p[3], p[0], p[4], col, Vector3.LEFT)
	add_quad(p[2], p[6], p[5], p[1], col, Vector3.RIGHT)
	add_quad(p[7], p[6], p[2], p[3], top, Vector3.UP)
	add_quad(p[0], p[1], p[5], p[4], col, Vector3.DOWN)


## Oriented box: centre, half extents along the 3 given axes.
func add_obox(center: Vector3, ax: Vector3, ay: Vector3, az: Vector3, col: Color) -> void:
	var c := [
		center - ax - ay - az, center + ax - ay - az, center + ax + ay - az, center - ax + ay - az,
		center - ax - ay + az, center + ax - ay + az, center + ax + ay + az, center - ax + ay + az,
	]
	var nx := ax.normalized()
	var ny := ay.normalized()
	var nz := az.normalized()
	add_quad(c[3], c[2], c[1], c[0], col, -nz)
	add_quad(c[6], c[7], c[4], c[5], col, nz)
	add_quad(c[7], c[3], c[0], c[4], col, -nx)
	add_quad(c[2], c[6], c[5], c[1], col, nx)
	add_quad(c[7], c[6], c[2], c[3], col, ny)
	add_quad(c[0], c[1], c[5], c[4], col, -ny)


static func _basis_from_dir(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var ref := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


## Tapered cylinder / cone between two points with smooth side normals.
func add_cylinder(a: Vector3, b: Vector3, r0: float, r1: float, segs: int, col0: Color, col1: Color,
		cap_top := false, cap_bottom := false) -> void:
	var bas := _basis_from_dir(b - a)
	var slope := (r0 - r1) / maxf((b - a).length(), 0.001)
	var base_i := verts.size()
	for i in segs + 1:
		var ang := TAU * float(i) / float(segs)
		var dir := bas.x * cos(ang) + bas.z * sin(ang)
		var n := (dir + bas.y * slope).normalized()
		_push(a + dir * r0, n, col0, Vector2(float(i) / segs, 0.0))
		_push(b + dir * r1, n, col1, Vector2(float(i) / segs, 1.0))
	for i in segs:
		var i0 := base_i + i * 2
		_tri(i0, i0 + 2, i0 + 1)
		_tri(i0 + 1, i0 + 2, i0 + 3)
	if cap_top and r1 > 0.0:
		_add_disc(b, bas, r1, segs, col1, true)
	if cap_bottom and r0 > 0.0:
		_add_disc(a, bas, r0, segs, col0, false)


func _add_disc(c: Vector3, bas: Basis, r: float, segs: int, col: Color, up: bool) -> void:
	var n := bas.y if up else -bas.y
	var ci := _push(c, n, col)
	var start := verts.size()
	for i in segs + 1:
		var ang := TAU * float(i) / float(segs)
		_push(c + (bas.x * cos(ang) + bas.z * sin(ang)) * r, n, col)
	for i in segs:
		_tri(ci, start + i + 1, start + i)


## Tube along a polyline with per-point radius and colour (smooth).
func add_tube(points: Array, radii: Array, cols: Array, segs: int, cap_end := true) -> void:
	var n_pts := points.size()
	if n_pts < 2:
		return
	var base_i := verts.size()
	var prev_x := Vector3.ZERO
	for p_i in n_pts:
		var p: Vector3 = points[p_i]
		var dir: Vector3
		if p_i == 0:
			dir = (points[1] - points[0])
		elif p_i == n_pts - 1:
			dir = (points[p_i] - points[p_i - 1])
		else:
			dir = (points[p_i + 1] - points[p_i - 1])
		var bas := _basis_from_dir(dir)
		if p_i > 0:
			# parallel transport-ish: keep x axis consistent
			var x := prev_x - bas.y * prev_x.dot(bas.y)
			if x.length() > 0.01:
				x = x.normalized()
				bas = Basis(x, bas.y, x.cross(bas.y).normalized())
		prev_x = bas.x
		var r: float = radii[p_i]
		var c: Color = cols[p_i]
		for i in segs + 1:
			var ang := TAU * float(i) / float(segs)
			var d := bas.x * cos(ang) + bas.z * sin(ang)
			_push(p + d * r, d, c, Vector2(float(i) / segs, float(p_i) / (n_pts - 1)))
	var ring := segs + 1
	for p_i in n_pts - 1:
		for i in segs:
			var i0 := base_i + p_i * ring + i
			var i1 := i0 + ring
			_tri(i0, i1, i0 + 1)
			_tri(i0 + 1, i1, i1 + 1)
	if cap_end:
		var last: Vector3 = points[n_pts - 1]
		var lb := _basis_from_dir(last - points[n_pts - 2])
		_add_disc(last, lb, radii[n_pts - 1], segs, cols[n_pts - 1], true)


## UV sphere / ellipsoid. `deform` (optional Callable(dir: Vector3) -> float) scales the radius.
func add_sphere(c: Vector3, radius: Vector3, rings: int, segs: int, col: Color,
		deform: Callable = Callable(), col_bottom: Color = Color(0, 0, 0, 0), hemisphere := false) -> void:
	var base_i := verts.size()
	var bottom := col_bottom if col_bottom.a > 0.0 else col
	var ring_count := rings
	for r in ring_count + 1:
		var v := float(r) / ring_count
		var phi := (v * 0.5 if hemisphere else v) * PI
		for s in segs + 1:
			var theta := TAU * float(s) / segs
			var dir := Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
			var k := 1.0
			if deform.is_valid():
				k = deform.call(dir)
			var p := c + Vector3(dir.x * radius.x, dir.y * radius.y, dir.z * radius.z) * k
			var n := Vector3(dir.x / radius.x, dir.y / radius.y, dir.z / radius.z).normalized()
			var cc := col.lerp(bottom, clampf(0.5 - dir.y * 0.5, 0.0, 1.0))
			_push(p, n, cc, Vector2(float(s) / segs, v))
	var row := segs + 1
	for r in ring_count:
		for s in segs:
			var i0 := base_i + r * row + s
			var i1 := i0 + row
			_tri(i0, i0 + 1, i1)
			_tri(i0 + 1, i1 + 1, i1)


## Double-sided flat strip (leaf / ribbon) following a centre polyline.
## `widths` per point, `side` = unit vector giving the strip's width direction per point.
func add_ribbon(points: Array, sides: Array, widths: Array, cols: Array) -> void:
	var n := points.size()
	var base_i := verts.size()
	for i in n:
		var p: Vector3 = points[i]
		var s: Vector3 = sides[i]
		var w: float = widths[i]
		var along: Vector3 = (points[mini(i + 1, n - 1)] - points[maxi(i - 1, 0)]).normalized()
		var nrm := along.cross(s).normalized()
		_push(p - s * w, nrm, cols[i], Vector2(0, float(i) / (n - 1)))
		_push(p + s * w, nrm, cols[i], Vector2(1, float(i) / (n - 1)))
	for i in n - 1:
		var i0 := base_i + i * 2
		indices.append_array([i0, i0 + 2, i0 + 1, i0 + 1, i0 + 2, i0 + 3])


func commit(mesh: ArrayMesh = null) -> ArrayMesh:
	var m := mesh if mesh else ArrayMesh.new()
	if verts.is_empty():
		return m
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_INDEX] = indices
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func clear() -> void:
	verts.clear()
	normals.clear()
	colors.clear()
	uvs.clear()
	uv2s.clear()
	indices.clear()
	xform = Transform3D.IDENTITY
	sway = Vector2.ZERO
	sway_height = 0.0
