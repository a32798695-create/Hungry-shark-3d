extends Node3D
## Builds the beach + seabed terrain from WorldInfo.get_terrain_height():
## chunked ArrayMeshes (smooth normals, skirts against LOD cracks) and a
## HeightMapShape3D collision on physics layer 1 ("world").

const WorldMaterials := preload("res://world/materials/world_materials.gd")

## Detailed area (metres, x/z) — heights sampled on a regular grid.
@export var area_min := Vector2(-400.0, -230.0)
@export var area_max := Vector2(400.0, 560.0)
## Coarse outer skirt ring beyond the detailed area (0 = none).
@export var outer_margin := 260.0
@export var outer_spacing := 12.0
## Collision rectangle (inside the detailed area).
@export var collision_min := Vector2(-330.0, -140.0)
@export var collision_max := Vector2(330.0, 530.0)
@export var build_collision := true
@export var cells_per_chunk := 32
## Grid spacing override (<= 0 → from GameSettings "terrain_resolution").
@export var spacing_override := 0.0

var spacing := 2.0
var _w := 0      # grid columns (x)
var _d := 0      # grid rows (z)
var _h := PackedFloat32Array()
var _rows: Array = []
var _rows_mutex := Mutex.new()
var chunk_count := 0
var vertex_total := 0


func build() -> void:
	var t0 := Time.get_ticks_msec()
	spacing = spacing_override if spacing_override > 0.0 else clampf(float(GameSettings.get_q("terrain_resolution", 2.0)), 1.5, 4.0)
	# Keep the grid a whole number of chunks.
	_w = int(ceil((area_max.x - area_min.x) / spacing)) + 1
	_d = int(ceil((area_max.y - area_min.y) / spacing)) + 1
	_sample_heights()
	_build_chunks()
	if outer_margin > 0.0:
		_build_outer_ring()
	if build_collision:
		_build_collision()
	print("[world] terrain: %d chunks, %d verts, spacing %.1f m, %d ms" % [chunk_count, vertex_total, spacing, Time.get_ticks_msec() - t0])


# ------------------------------------------------------------------ heights

func _sample_heights() -> void:
	_rows.resize(_d)
	var task := WorkerThreadPool.add_group_task(_sample_row, _d, -1, true, "terrain heights")
	WorkerThreadPool.wait_for_group_task_completion(task)
	_h.resize(_w * _d)
	for j in _d:
		var row: PackedFloat32Array = _rows[j]
		for i in _w:
			_h[j * _w + i] = row[i]
	_rows.clear()


func _sample_row(j: int) -> void:
	var row := PackedFloat32Array()
	row.resize(_w)
	var z := area_min.y + j * spacing
	for i in _w:
		row[i] = WorldInfo.get_terrain_height(area_min.x + i * spacing, z)
	_rows_mutex.lock()
	_rows[j] = row
	_rows_mutex.unlock()


func height_at_grid(i: int, j: int) -> float:
	i = clampi(i, 0, _w - 1)
	j = clampi(j, 0, _d - 1)
	return _h[j * _w + i]


# ------------------------------------------------------------------ chunks

func _build_chunks() -> void:
	var mat := WorldMaterials.terrain()
	var n := cells_per_chunk
	var cx := int(ceil(float(_w - 1) / n))
	var cz := int(ceil(float(_d - 1) / n))
	for cj in cz:
		for ci in cx:
			var i0 := ci * n
			var j0 := cj * n
			var i1 := mini(i0 + n, _w - 1)
			var j1 := mini(j0 + n, _d - 1)
			if i1 <= i0 or j1 <= j0:
				continue
			# Coarser in the deep ocean (dark, far below the surface).
			var center := Vector3(area_min.x + (i0 + i1) * 0.5 * spacing, 0.0, area_min.y + (j0 + j1) * 0.5 * spacing)
			var dshore := WorldInfo.get_shore_distance(center.x, center.z)
			var stride := 2 if dshore > 230.0 else 1
			var mesh := _chunk_mesh(i0, j0, i1, j1, stride)
			var mi := MeshInstance3D.new()
			mi.name = "TerrainChunk_%d_%d" % [ci, cj]
			mi.mesh = mesh
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if dshore < 20.0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			chunk_count += 1


func _chunk_mesh(i0: int, j0: int, i1: int, j1: int, stride: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var cols: Array[int] = []
	var i := i0
	while i < i1:
		cols.append(i)
		i += stride
	cols.append(i1)
	var rows: Array[int] = []
	var j := j0
	while j < j1:
		rows.append(j)
		j += stride
	rows.append(j1)
	var nc := cols.size()
	var nr := rows.size()
	var s2 := 2.0 * spacing
	for r in nr:
		var gj: int = rows[r]
		for c in nc:
			var gi: int = cols[c]
			var h := _h[gj * _w + gi]
			verts.append(Vector3(area_min.x + gi * spacing, h, area_min.y + gj * spacing))
			var hl := height_at_grid(gi - 1, gj)
			var hr := height_at_grid(gi + 1, gj)
			var hd := height_at_grid(gi, gj - 1)
			var hu := height_at_grid(gi, gj + 1)
			norms.append(Vector3(hl - hr, s2, hd - hu).normalized())
	for r in nr - 1:
		for c in nc - 1:
			var a := r * nc + c
			var b := a + 1
			var cc := a + nc
			var dd := cc + 1
			# clockwise when seen from above (+Y)
			idx.append_array([a, b, cc, b, dd, cc])
	# Skirts along the 4 edges (hide cracks between chunks of different stride).
	var skirt := 2.5
	var edges: Array = []
	var e_top: Array[int] = []
	var e_bottom: Array[int] = []
	var e_left: Array[int] = []
	var e_right: Array[int] = []
	for c in nc:
		e_top.append(c)
		e_bottom.append((nr - 1) * nc + c)
	for r in nr:
		e_left.append(r * nc)
		e_right.append(r * nc + nc - 1)
	edges = [e_top, e_bottom, e_left, e_right]
	for e_any in edges:
		var e: Array[int] = e_any
		var base: int = verts.size()
		var ne: int = e.size()
		for k in ne:
			var v: Vector3 = verts[e[k]]
			verts.append(v - Vector3(0.0, skirt, 0.0))
			norms.append(norms[e[k]])
		for k in ne - 1:
			var a: int = e[k]
			var b: int = e[k + 1]
			var a2: int = base + k
			var b2: int = base + k + 1
			# double-sided skirt (both windings) – cheap and orientation-proof
			idx.append_array([a, b, a2, b, b2, a2, a, a2, b, b, a2, b2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	vertex_total += verts.size()
	return m


## Low-resolution ring around the detailed area so the world never ends abruptly.
func _build_outer_ring() -> void:
	var omin := area_min - Vector2(outer_margin, outer_margin)
	var omax := area_max + Vector2(outer_margin, outer_margin)
	var s := outer_spacing
	var w := int(ceil((omax.x - omin.x) / s)) + 1
	var d := int(ceil((omax.y - omin.y) / s)) + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var hs := PackedFloat32Array()
	hs.resize(w * d)
	for j in d:
		for i in w:
			var x := omin.x + i * s
			var z := omin.y + j * s
			# Dip slightly inside the detailed area so it never pokes through.
			var inside := x > area_min.x + s and x < area_max.x - s and z > area_min.y + s and z < area_max.y - s
			hs[j * w + i] = WorldInfo.get_terrain_height(x, z) - (6.0 if inside else 0.4)
	for j in d:
		for i in w:
			var h := hs[j * w + i]
			verts.append(Vector3(omin.x + i * s, h, omin.y + j * s))
			var hl := hs[j * w + maxi(i - 1, 0)]
			var hr := hs[j * w + mini(i + 1, w - 1)]
			var hd := hs[maxi(j - 1, 0) * w + i]
			var hu := hs[mini(j + 1, d - 1) * w + i]
			norms.append(Vector3(hl - hr, 2.0 * s, hd - hu).normalized())
	for j in d - 1:
		for i in w - 1:
			var x := omin.x + (i + 0.5) * s
			var z := omin.y + (j + 0.5) * s
			if x > area_min.x + s and x < area_max.x - s and z > area_min.y + s and z < area_max.y - s:
				continue
			var a := j * w + i
			idx.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.name = "TerrainOuter"
	mi.mesh = m
	mi.material_override = WorldMaterials.terrain()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	vertex_total += verts.size()


# ------------------------------------------------------------------ collision

func _build_collision() -> void:
	var i0 := clampi(int(floor((collision_min.x - area_min.x) / spacing)), 0, _w - 1)
	var i1 := clampi(int(ceil((collision_max.x - area_min.x) / spacing)), 0, _w - 1)
	var j0 := clampi(int(floor((collision_min.y - area_min.y) / spacing)), 0, _d - 1)
	var j1 := clampi(int(ceil((collision_max.y - area_min.y) / spacing)), 0, _d - 1)
	var cw := i1 - i0 + 1
	var cd := j1 - j0 + 1
	var data := PackedFloat32Array()
	data.resize(cw * cd)
	for j in cd:
		for i in cw:
			data[j * cw + i] = _h[(j0 + j) * _w + (i0 + i)] / spacing
	var shape := HeightMapShape3D.new()
	shape.map_width = cw
	shape.map_depth = cd
	shape.map_data = data
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3.ONE * spacing
	body.add_child(cs)
	add_child(body)
	cs.position = Vector3(
		area_min.x + (i0 + (cw - 1) * 0.5) * spacing,
		0.0,
		area_min.y + (j0 + (cd - 1) * 0.5) * spacing)
