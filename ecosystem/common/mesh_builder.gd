extends RefCounted
## Small procedural mesh builder used by every creature of the ecosystem module.
##   const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
##   var mb := MeshBuilder.new()
##   mb.ellipsoid(Transform3D.IDENTITY, Vector3(1, 0.5, 2), Color.WHITE)
##   var mesh: ArrayMesh = mb.commit()
##
## Triangles are automatically wound so that their geometric normal agrees with
## the supplied vertex normals (Godot front faces are clockwise).
## COLOR carries the vertex colour; UV is free for shaders; UV2 carries a "part id"
## (x) and an extra scalar (y) for shaders that need it.

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
var bones := PackedInt32Array()
var weights := PackedFloat32Array()
var indices := PackedInt32Array()
var use_bones := false
var use_uv2 := false
## Current bone (only used when use_bones is true) and part id (UV2.x).
var bone := 0
var part := 0.0


func add_vertex(p: Vector3, n: Vector3, c: Color, uv: Vector2 = Vector2.ZERO, extra: float = 0.0) -> int:
	verts.append(p)
	normals.append(n.normalized() if n.length_squared() > 0.0000001 else Vector3.UP)
	colors.append(c)
	uvs.append(uv)
	uv2s.append(Vector2(part, extra))
	if use_bones:
		bones.append(bone)
		bones.append(0)
		bones.append(0)
		bones.append(0)
		weights.append(1.0)
		weights.append(0.0)
		weights.append(0.0)
		weights.append(0.0)
	return verts.size() - 1


## Adds triangle a,b,c choosing the winding from the vertex normals.
func tri(a: int, b: int, c: int) -> void:
	var pa := verts[a]
	var face := (verts[b] - pa).cross(verts[c] - pa)
	var n := normals[a] + normals[b] + normals[c]
	if face.dot(n) > 0.0:
		indices.append(a)
		indices.append(c)
		indices.append(b)
	else:
		indices.append(a)
		indices.append(b)
		indices.append(c)


func quad(a: int, b: int, c: int, d: int) -> void:
	tri(a, b, c)
	tri(a, c, d)


## Grid of rows x cols vertices (row-major) → quads.
func grid(start: int, rows: int, cols: int, wrap: bool = false) -> void:
	for i in rows - 1:
		for j in cols - 1:
			var a := start + i * cols + j
			quad(a, a + 1, a + cols + 1, a + cols)
		if wrap:
			var a2 := start + i * cols + cols - 1
			quad(a2, start + i * cols, start + (i + 1) * cols, a2 + cols)


# ------------------------------------------------------------------ primitives

## Ellipsoid centred on xf.origin.
func ellipsoid(xf: Transform3D, radii: Vector3, c: Color, rings: int = 8, segs: int = 12,
		top_color: Variant = null, split_y: float = 2.0) -> void:
	var start := verts.size()
	for i in rings + 1:
		var phi := PI * float(i) / float(rings)
		for j in segs + 1:
			var th := TAU * float(j) / float(segs)
			var u := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var p := u * radii
			var n := Vector3(u.x / radii.x, u.y / radii.y, u.z / radii.z)
			var col := c
			if top_color != null and u.y > split_y:
				col = top_color
			add_vertex(xf * p, xf.basis * n, col, Vector2(float(j) / segs, float(i) / rings))
	grid(start, rings + 1, segs + 1)


## Generic loft along local +Y. Each ring: [y, rx, rz, color] (optional 5th: Vector2 centre offset x,z).
## Use two rings with the same y and different colours for a hard colour edge.
func loft(xf: Transform3D, rings: Array, segs: int = 10, cap_bottom: bool = true, cap_top: bool = true) -> void:
	var start := verts.size()
	var n_r := rings.size()
	for i in n_r:
		var r: Array = rings[i]
		var y: float = r[0]
		var rx: float = r[1]
		var rz: float = r[2]
		var col: Color = r[3]
		var off: Vector2 = r[4] if r.size() > 4 else Vector2.ZERO
		# slope for the normal's y component
		var prev: Array = rings[maxi(i - 1, 0)]
		var next: Array = rings[mini(i + 1, n_r - 1)]
		var dy: float = float(next[0]) - float(prev[0])
		var dr: float = (float(next[1]) + float(next[2])) * 0.5 - (float(prev[1]) + float(prev[2])) * 0.5
		var slope := 0.0 if absf(dy) < 0.0001 else -dr / dy
		for j in segs + 1:
			var th := TAU * float(j) / float(segs)
			var cx := cos(th)
			var sz := sin(th)
			var p := Vector3(off.x + rx * cx, y, off.y + rz * sz)
			var n2 := Vector2(cx / maxf(rx, 0.0001), sz / maxf(rz, 0.0001)).normalized()
			var n := Vector3(n2.x, slope, n2.y)
			add_vertex(xf * p, xf.basis * n, col, Vector2(float(j) / segs, float(i) / maxf(n_r - 1, 1)))
	grid(start, n_r, segs + 1)
	if cap_bottom:
		_cap(xf, rings[0], segs, -1.0)
	if cap_top:
		_cap(xf, rings[n_r - 1], segs, 1.0)


func _cap(xf: Transform3D, r: Array, segs: int, dir: float) -> void:
	var y: float = r[0]
	var rx: float = r[1]
	var rz: float = r[2]
	var col: Color = r[3]
	var off: Vector2 = r[4] if r.size() > 4 else Vector2.ZERO
	if rx < 0.0005 and rz < 0.0005:
		return
	var n := xf.basis * Vector3(0, dir, 0)
	var center := add_vertex(xf * Vector3(off.x, y, off.y), n, col)
	var first := verts.size()
	for j in segs + 1:
		var th := TAU * float(j) / float(segs)
		add_vertex(xf * Vector3(off.x + rx * cos(th), y, off.y + rz * sin(th)), n, col)
	for j in segs:
		tri(center, first + j, first + j + 1)


## Axis-aligned box (in xf space) with flat normals.
func box(xf: Transform3D, size: Vector3, c: Color) -> void:
	var h := size * 0.5
	var faces := [
		[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
		[Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
		[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
		[Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var ctr := n * h
		var su := u * h
		var sv := v * h
		var wn := xf.basis * n
		var a := add_vertex(xf * (ctr - su - sv), wn, c, Vector2(0, 0))
		var b := add_vertex(xf * (ctr + su - sv), wn, c, Vector2(1, 0))
		var d := add_vertex(xf * (ctr + su + sv), wn, c, Vector2(1, 1))
		var e := add_vertex(xf * (ctr - su + sv), wn, c, Vector2(0, 1))
		quad(a, b, d, e)


## Cylinder / cone along local +Y from y=0 to y=height.
func cylinder(xf: Transform3D, height: float, r_bottom: float, r_top: float, c: Color, segs: int = 10,
		caps: bool = true) -> void:
	loft(xf, [[0.0, r_bottom, r_bottom, c], [height, r_top, r_top, c]], segs, caps, caps)


## Flat polygon (fan from first point) — used for fins / wings. Points in xf space.
## double_sided adds a back face (needed when the material culls back faces).
func polygon(xf: Transform3D, pts: Array, c: Color, normal: Vector3, double_sided: bool = true,
		uv_mode: int = 0) -> void:
	for side in (2 if double_sided else 1):
		var n := normal if side == 0 else -normal
		var first := verts.size()
		for k in pts.size():
			var p: Vector3 = pts[k]
			add_vertex(xf * p, xf.basis * n, c, Vector2(float(k) / maxf(pts.size() - 1, 1), 0.0))
		for k in range(1, pts.size() - 1):
			tri(first, first + k, first + k + 1)


## Flat torus-like ring lying in the XZ plane (hat brims etc.).
func ring(xf: Transform3D, r_in: float, r_out: float, thickness: float, c: Color, segs: int = 16) -> void:
	loft(xf, [
		[0.0, r_in, r_in, c],
		[0.0, r_out, r_out, c],
		[thickness, r_out, r_out, c],
		[thickness, r_in, r_in, c],
	], segs, false, false)
	# inner wall closes the ring
	loft(xf, [[thickness, r_in, r_in, c], [0.0, r_in, r_in, c]], segs, false, false)


# ------------------------------------------------------------------ output

func commit(material: Material = null, mesh: ArrayMesh = null) -> ArrayMesh:
	var m := mesh if mesh else ArrayMesh.new()
	if verts.is_empty():
		return m
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_TEX_UV] = uvs
	if use_uv2:
		arr[Mesh.ARRAY_TEX_UV2] = uv2s
	if use_bones:
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = weights
	arr[Mesh.ARRAY_INDEX] = indices
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if material:
		m.surface_set_material(m.get_surface_count() - 1, material)
	return m


func clear() -> void:
	verts.clear()
	normals.clear()
	colors.clear()
	uvs.clear()
	uv2s.clear()
	bones.clear()
	weights.clear()
	indices.clear()
