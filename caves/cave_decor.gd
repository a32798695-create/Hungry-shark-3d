extends RefCounted
## Decoration of one built cave (CaveShape): stalactites / stalagmites, glowing crystal clusters
## (= light anchors), hanging bioluminescent threads, glowing plants on cave floors, corals on the
## reef-depth roofs, drifting glowing plankton and fake light shafts through skylights.
## Everything is placed by sphere-tracing the cave's distance field from points inside its
## tunnels / chambers, so props always sit on real rock.

const MeshLib := preload("res://world/props/mesh_lib.gd")
const WM := preload("res://world/materials/world_materials.gd")
const CRYSTAL_SHADER := preload("res://caves/shaders/crystal.gdshader")
const THREAD_SHADER := preload("res://caves/shaders/glow_thread.gdshader")
const SHAFT_SHADER := preload("res://caves/shaders/light_shaft.gdshader")

const CORAL_TINTS: Array[Color] = [
	Color(1.0, 0.45, 0.35, 0.55), Color(0.95, 0.75, 0.3, 0.5), Color(0.55, 0.4, 0.95, 0.5),
	Color(0.35, 0.85, 0.8, 0.45), Color(1.0, 0.55, 0.75, 0.5),
]

static var _stalactite: ArrayMesh
static var _crystal_meshes: Array = []
static var _thread_mesh: ArrayMesh
static var _crystal_mat: ShaderMaterial
static var _thread_mat: ShaderMaterial

var shape: RefCounted
var parent: Node3D
var detail: float = 1.0
var rng := RandomNumberGenerator.new()
## [{"pos": Vector3, "color": Color, "cave": StringName}] — crystal clusters that may get an OmniLight.
var light_anchors: Array = []
## [{"mm": MultiMesh, "count": int, "min": float}] — scaled with cave_detail at runtime.
var groups: Array = []
var stats := {}


func build(cave_shape: RefCounted, into: Node3D, rock_instanced: Material, cave_detail: float, particles: float) -> void:
	shape = cave_shape
	parent = into
	detail = clampf(cave_detail, 0.2, 1.0)
	var def: Dictionary = shape.def
	rng.seed = int(def.get("seed", 1)) * 7919 + 17
	var interior := _interior_points(int(lerpf(70.0, 190.0, detail) * _size_factor()))
	_spikes(interior, rock_instanced)
	_crystals(def)
	_threads(def)
	_floor_plants(interior)
	_roof_life(def)
	_plankton(def, particles)
	_shafts(def)


func _size_factor() -> float:
	var v: float = shape.aabb.size.x * shape.aabb.size.z
	return clampf(v / 4000.0, 0.35, 1.6)


# ------------------------------------------------------------------ sampling helpers

## Random open points inside the carved tunnels / chambers.
func _interior_points(count: int) -> PackedVector3Array:
	var def: Dictionary = shape.def
	var prims: Array = []
	var weights: Array = []
	var total := 0.0
	for e in (def["carve_ell"] as Array):
		var r: Vector3 = e[1]
		prims.append(["e", e[0], r])
		var w := r.x * r.y * r.z
		weights.append(w)
		total += w
	for tube in (def["carve_tube"] as Array):
		var pts: Array = tube
		for i in range(pts.size() - 1):
			var a: Vector3 = pts[i][0]
			var b: Vector3 = pts[i + 1][0]
			var r2 := (float(pts[i][1]) + float(pts[i + 1][1])) * 0.5
			prims.append(["t", a, b, r2])
			var w2 := a.distance_to(b) * r2 * r2 * 0.8
			weights.append(w2)
			total += w2
	var out := PackedVector3Array()
	var tries := count * 6
	while out.size() < count and tries > 0:
		tries -= 1
		var pick := rng.randf() * total
		var pi := 0
		while pi < weights.size() - 1 and pick > float(weights[pi]):
			pick -= float(weights[pi])
			pi += 1
		var pr: Array = prims[pi]
		var p: Vector3
		if pr[0] == "e":
			var u := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			if u.length() > 1.0:
				continue
			p = (pr[1] as Vector3) + u * (pr[2] as Vector3) * 0.85
		else:
			var t := rng.randf()
			var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			p = (pr[1] as Vector3).lerp(pr[2] as Vector3, t) + dir.limit_length(1.0) * float(pr[3]) * 0.7
		if not shape.contains(p) or shape.sample(p) < 1.0:
			continue
		out.append(p)
	return out


func _mm(mesh: Mesh, mat: Material, xforms: Array, customs: Array, label: String, vis_end: float, min_detail: float = 0.3) -> MultiMeshInstance3D:
	if xforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = not customs.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_custom_data:
			mm.set_instance_custom_data(i, customs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = label
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_end > 0.0:
		mmi.visibility_range_end = vis_end
		mmi.visibility_range_end_margin = 10.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	parent.add_child(mmi)
	groups.append({"mm": mm, "count": xforms.size(), "min": min_detail})
	return mmi


# ------------------------------------------------------------------ stalactites / stalagmites

func _spikes(interior: PackedVector3Array, rock_instanced: Material) -> void:
	if _stalactite == null:
		_stalactite = _build_spike_mesh()
	var xs: Array = []
	var cs: Array = []
	for p in interior:
		# ceiling
		var up := shape.raycast(p, (Vector3.UP + Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))).normalized(), 26.0) as Dictionary
		if not up.is_empty():
			var n: Vector3 = up["normal"]
			var hp: Vector3 = up["position"]
			if n.y < -0.3:
				var room := float(up["distance"]) + 2.0
				var length := minf(rng.randf_range(1.2, 4.6), room * 0.45)
				var radius := clampf(length * rng.randf_range(0.16, 0.26), 0.18, 0.9)
				var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(radius, length, radius))
				b = Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.08)) * b
				xs.append(Transform3D(b, hp + Vector3(0, 0.35, 0)))
				cs.append(Color(0, 0, 0, shape.exposure_at(hp - Vector3(0, 1.0, 0))))
				# a few fat stalagnate columns where the gap is short
				if room < 7.0 and rng.randf() < 0.3:
					var b2 := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(radius * 1.6, room * 0.55, radius * 1.6))
					xs.append(Transform3D(b2, hp + Vector3(0, 0.3, 0)))
					cs.append(Color(0, 0, 0, shape.exposure_at(hp - Vector3(0, 1.0, 0))))
		# floor
		if rng.randf() < 0.55:
			var dn := shape.raycast(p, Vector3.DOWN, 22.0) as Dictionary
			if not dn.is_empty() and (dn["normal"] as Vector3).y > 0.45:
				var fp: Vector3 = dn["position"]
				var l2 := rng.randf_range(0.6, 2.4)
				var r2 := clampf(l2 * rng.randf_range(0.28, 0.42), 0.2, 0.9)
				# mesh points down: flip it by rotating 180° about X (no mirroring)
				var b3 := Basis(Vector3.RIGHT, PI) * Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(r2, l2, r2))
				xs.append(Transform3D(b3, fp - Vector3(0, 0.3, 0)))
				cs.append(Color(0, 0, 0, shape.exposure_at(fp + Vector3(0, 1.0, 0))))
	_mm(_stalactite, rock_instanced, xs, cs, "Stalactites_%s" % shape.id, 110.0, 0.4)
	stats["spikes"] = xs.size()


static func _build_spike_mesh() -> ArrayMesh:
	var segs := 8
	var rings := 7
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 1.7
	for r in rings + 1:
		var t := float(r) / rings
		var rad := pow(1.0 - t, 1.15) * (1.0 + 0.12 * sin(t * 9.0)) + 0.025
		if r == rings:
			rad = 0.0
		for s in segs:
			var a := TAU * float(s) / segs
			var wob := 1.0 + 0.22 * n.get_noise_2d(float(s) * 1.3, t * 4.0)
			verts.append(Vector3(cos(a) * rad * wob, -t, sin(a) * rad * wob))
			norms.append(Vector3(cos(a), -0.6, sin(a)).normalized())
	for r in rings:
		for s in segs:
			var a := r * segs + s
			var b := r * segs + (s + 1) % segs
			var c := (r + 1) * segs + s
			var d := (r + 1) * segs + (s + 1) % segs
			idx.append_array([a, c, b, b, c, d])
	# cap at the base (hidden in rock, but keeps silhouettes closed)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = _fix_winding(verts, norms, idx)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Makes every triangle front-facing along its vertex normals (Godot: clockwise front faces).
static func _fix_winding(verts: PackedVector3Array, norms: PackedVector3Array, idx: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(idx.size())
	for t in range(0, idx.size(), 3):
		var a := idx[t]
		var b := idx[t + 1]
		var c := idx[t + 2]
		var gn := -(verts[b] - verts[a]).cross(verts[c] - verts[a])
		if gn.dot(norms[a] + norms[b] + norms[c]) < 0.0:
			out[t] = a
			out[t + 1] = c
			out[t + 2] = b
		else:
			out[t] = a
			out[t + 1] = b
			out[t + 2] = c
	return out


# ------------------------------------------------------------------ crystals (light anchors)

func _crystals(def: Dictionary) -> void:
	if _crystal_meshes.is_empty():
		for i in 3:
			_crystal_meshes.append(_build_crystal_mesh(100 + i, 5 + i * 2))
		_crystal_mat = ShaderMaterial.new()
		_crystal_mat.shader = CRYSTAL_SHADER
	var xs: Array = [[], [], []]
	var cs: Array = [[], [], []]
	var anchors: Array = (def["lights"] as Array).duplicate()
	var treasure: Variant = def.get("treasure")
	for a in anchors:
		var p: Vector3 = a[0]
		var col: Color = a[1]
		var hit := _snap_to_rock(p)
		if hit.is_empty():
			continue
		var hp: Vector3 = hit["position"]
		var hn: Vector3 = hit["normal"]
		_add_cluster(xs, cs, hp, hn, rng.randf_range(1.2, 1.8), col)
		# satellites
		for k in 3 + int(detail * 3.0):
			var dir := (hn + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.9).normalized()
			var h2 := shape.raycast(hp + hn * 1.5, -dir, 6.0) as Dictionary
			if h2.is_empty():
				continue
			_add_cluster(xs, cs, h2["position"], h2["normal"], rng.randf_range(0.45, 0.95), col.lerp(Color.WHITE, rng.randf() * 0.25))
		light_anchors.append({"pos": hp + hn * 1.4, "color": col, "cave": shape.id})
	if treasure is Vector3:
		# the hidden grotto is lined with golden / violet crystals
		for k in 10 + int(detail * 8.0):
			var dir2 := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.8, 0.6), rng.randf_range(-1, 1)).normalized()
			var h3 := shape.raycast(treasure, dir2, 9.0) as Dictionary
			if h3.is_empty():
				continue
			var tc := Color(1.0, 0.74, 0.28) if rng.randf() < 0.6 else Color(0.75, 0.4, 1.0)
			_add_cluster(xs, cs, h3["position"], h3["normal"], rng.randf_range(0.6, 1.3), tc)
	for i in 3:
		_mm(_crystal_meshes[i], _crystal_mat, xs[i], cs[i], "Crystals_%s_%d" % [shape.id, i], 120.0, 0.0)
	stats["crystals"] = (xs[0] as Array).size() + (xs[1] as Array).size() + (xs[2] as Array).size()


func _add_cluster(xs: Array, cs: Array, pos: Vector3, normal: Vector3, scale: float, col: Color) -> void:
	var up := normal.normalized()
	var q := Quaternion(Vector3.UP, up) if up.dot(Vector3.UP) > -0.999 else Quaternion(Vector3.RIGHT, PI)
	var b := Basis(q) * Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale)
	var mi := rng.randi() % 3
	(xs[mi] as Array).append(Transform3D(b, pos - up * 0.15 * scale))
	(cs[mi] as Array).append(Color(col.r, col.g, col.b, rng.randf()))


func _snap_to_rock(p: Vector3) -> Dictionary:
	var d: float = shape.sample(p)
	if d < 0.0:
		# anchor inside rock: walk out along the gradient
		var g: Vector3 = shape.gradient(p)
		p += g * (-d + 1.0)
		d = shape.sample(p)
		if d < 0.0:
			return {}
	var g2: Vector3 = shape.gradient(p)
	var hit := shape.raycast(p, -g2, d + 6.0) as Dictionary
	if hit.is_empty():
		hit = shape.raycast(p, Vector3.DOWN, 14.0)
	return hit


static func _build_crystal_mesh(seed_v: int, count: int) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	for c in count:
		var tilt := Vector3(r.randf_range(-1, 1), 0, r.randf_range(-1, 1)).normalized()
		var dir := Vector3.UP.rotated(tilt.cross(Vector3.UP).normalized() if tilt.length() > 0.01 else Vector3.RIGHT, r.randf_range(0.0, 0.75) if c > 0 else 0.05)
		var length := r.randf_range(0.45, 1.0) if c > 0 else 1.25
		var rad := r.randf_range(0.07, 0.14) * (1.6 if c == 0 else 1.0)
		var base := Vector3(r.randf_range(-0.25, 0.25), -0.05, r.randf_range(-0.25, 0.25)) if c > 0 else Vector3.ZERO
		var bright := r.randf_range(0.7, 1.25)
		var basis := Basis(Quaternion(Vector3.UP, dir.normalized()))
		var tip_h := rad * 2.6
		var ring0: Array = []
		var ring1: Array = []
		for s in 6:
			var a := TAU * float(s) / 6.0
			var o := Vector3(cos(a) * rad, 0, sin(a) * rad)
			ring0.append(base + basis * o)
			ring1.append(base + basis * (o + Vector3(0, length, 0)))
		var tip := base + basis * Vector3(0, length + tip_h, 0)
		for s in 6:
			var s2 := (s + 1) % 6
			# side quad (flat shaded)
			var p0: Vector3 = ring0[s]
			var p1: Vector3 = ring0[s2]
			var p2: Vector3 = ring1[s2]
			var p3: Vector3 = ring1[s]
			var fn := (basis * Vector3(cos(TAU * (s + 0.5) / 6.0), 0, sin(TAU * (s + 0.5) / 6.0))).normalized()
			var bi := verts.size()
			verts.append_array([p0, p1, p2, p3])
			for k in 4:
				norms.append(fn)
				cols.append(Color(bright, bright, bright))
			uv2.append_array([Vector2(0.0, 0), Vector2(0.0, 0), Vector2(0.8, 0), Vector2(0.8, 0)])
			idx.append_array([bi, bi + 1, bi + 2, bi, bi + 2, bi + 3])
			# tip facet
			var tn := ((p3 - tip).cross(p2 - tip)).normalized()
			if tn.dot(fn) < 0.0:
				tn = -tn
			var ti := verts.size()
			verts.append_array([p3, p2, tip])
			for k in 3:
				norms.append(tn)
				cols.append(Color(bright, bright, bright))
			uv2.append_array([Vector2(0.8, 0), Vector2(0.8, 0), Vector2(1.0, 0)])
			idx.append_array([ti, ti + 1, ti + 2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = _fix_winding(verts, norms, idx)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# ------------------------------------------------------------------ hanging glow threads

func _threads(def: Dictionary) -> void:
	var centers: Array = def.get("threads", [])
	if centers.is_empty():
		return
	if _thread_mesh == null:
		_thread_mesh = _build_thread_mesh()
		_thread_mat = ShaderMaterial.new()
		_thread_mat.shader = THREAD_SHADER
	var xs: Array = []
	var cs: Array = []
	var per := int(lerpf(18.0, 46.0, detail))
	for c in centers:
		var center: Vector3 = c
		for k in per:
			var p := center + Vector3(rng.randf_range(-9, 9), rng.randf_range(-1.5, 1.5), rng.randf_range(-8, 8))
			if shape.sample(p) < 0.8:
				continue
			var up := shape.raycast(p, Vector3.UP, 16.0) as Dictionary
			if up.is_empty() or (up["normal"] as Vector3).y > -0.25:
				continue
			var room := float(up["distance"])
			var length := minf(rng.randf_range(0.5, 2.6), room * 0.5 + 0.4)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, length, 1.0))
			xs.append(Transform3D(b, (up["position"] as Vector3) + Vector3(0, 0.05, 0)))
			cs.append(Color(0, 0, 0, rng.randf()))
	_mm(_thread_mesh, _thread_mat, xs, cs, "GlowThreads_%s" % shape.id, 70.0, 0.2)
	stats["threads"] = xs.size()


static func _build_thread_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var w := 0.045
	for plane in 2:
		var side := Vector3(w, 0, 0) if plane == 0 else Vector3(0, 0, w)
		var b := verts.size()
		for r in 5:
			var t := float(r) / 4.0
			verts.append(Vector3(0, -t, 0) - side)
			verts.append(Vector3(0, -t, 0) + side)
			uvs.append(Vector2(0, t))
			uvs.append(Vector2(1, t))
		for r in 4:
			var a := b + r * 2
			idx.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.custom_aabb = AABB(Vector3(-0.3, -1.2, -0.3), Vector3(0.6, 1.4, 0.6))
	return m


# ------------------------------------------------------------------ floor plants, roof corals

func _floor_plants(interior: PackedVector3Array) -> void:
	var meshes: Array = [MeshLib.glow_plant(61, Color(0.2, 0.95, 1.0)), MeshLib.glow_plant(62, Color(0.85, 0.35, 1.0)),
		MeshLib.glow_plant(63, Color(0.4, 1.0, 0.5))]
	var xs: Array = [[], [], []]
	for p in interior:
		if rng.randf() > 0.6:
			continue
		var dn := shape.raycast(p + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2)), Vector3.DOWN, 20.0) as Dictionary
		if dn.is_empty():
			continue
		var n: Vector3 = dn["normal"]
		if n.y < 0.5:
			continue
		var s := rng.randf_range(0.6, 1.5)
		var q := Quaternion(Vector3.UP, Vector3.UP.slerp(n, 0.6))
		var b := Basis(q) * Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
		(xs[rng.randi() % 3] as Array).append(Transform3D(b, (dn["position"] as Vector3) - n * 0.08))
	var total := 0
	for i in 3:
		_mm(meshes[i], WM.prop(&"glow"), xs[i], [], "CavePlants_%s_%d" % [shape.id, i], 80.0, 0.3)
		total += (xs[i] as Array).size()
	stats["plants"] = total


## Reef-depth caves get corals and kelp on their roofs so they blend into the reef;
## the deep massif gets sparse glow plants instead.
func _roof_life(def: Dictionary) -> void:
	var m: Dictionary = def["mesa"]
	var cx := float(m["cx"])
	var cd := float(m["cd"])
	var rx := float(m["rx"])
	var rd := float(m["rd"])
	var top_y: float = shape.aabb.end.y
	var reef := float(m["top"]) > -20.0
	var meshes: Array
	var mat: Material
	if reef:
		meshes = [MeshLib.coral_branching(71), MeshLib.coral_brain(72), MeshLib.coral_fan(73), MeshLib.coral_tubes(74), MeshLib.seaweed(75, true)]
		mat = WM.prop(&"coral")
	else:
		meshes = [MeshLib.glow_plant(81, Color(0.3, 0.8, 1.0)), MeshLib.glow_plant(82, Color(0.9, 0.4, 1.0)), MeshLib.rock(83, 2)]
		mat = WM.prop(&"glow")
	var xs: Array = []
	var cs: Array = []
	for i in meshes.size():
		xs.append([])
		cs.append([])
	var count := int(lerpf(30.0, 90.0, detail) * clampf(rx * rd / 900.0, 0.3, 1.4))
	var placed := 0
	for k in count * 2:
		if placed >= count:
			break
		var a := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * 0.95
		var x := cx + cos(a) * rx * rr
		var z := WorldInfo.get_shore_z(x) + cd + sin(a) * rd * rr
		var hit := shape.raycast(Vector3(x, top_y - 0.2, z), Vector3.DOWN, top_y - shape.origin.y) as Dictionary
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		var hp: Vector3 = hit["position"]
		if n.y < 0.55 or shape.exposure_at(hp + n) < 0.7 or hp.y < shape.terrain_at(hp.x, hp.z) + 1.5:
			continue
		var mi := rng.randi() % meshes.size()
		placed += 1
		var s := rng.randf_range(1.0, 2.4) if reef else rng.randf_range(0.8, 1.8)
		var q := Quaternion(Vector3.UP, Vector3.UP.slerp(n, 0.6))
		var b := Basis(q) * Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
		(xs[mi] as Array).append(Transform3D(b, hp - n * 0.1 * s))
		(cs[mi] as Array).append(CORAL_TINTS[rng.randi() % CORAL_TINTS.size()] if reef else Color(0, 0, 0, 0))
	var total := 0
	for i in meshes.size():
		_mm(meshes[i], mat, xs[i], cs[i] if reef else [], "RoofLife_%s_%d" % [shape.id, i], 150.0, 0.35)
		total += (xs[i] as Array).size()
	stats["roof"] = total


# ------------------------------------------------------------------ plankton + light shafts

func _plankton(def: Dictionary, particles: float) -> void:
	var amount := int(90.0 * particles * detail)
	if amount < 12:
		return
	var main: Vector3 = def["main"]
	var gp := GPUParticles3D.new()
	gp.name = "Plankton_%s" % shape.id
	gp.amount = amount
	gp.lifetime = 10.0
	gp.preprocess = 10.0
	gp.local_coords = false
	gp.visibility_aabb = AABB(Vector3(-20, -12, -20), Vector3(40, 24, 40))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(12.0, 6.0, 11.0)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.02
	pm.initial_velocity_max = 0.12
	pm.gravity = Vector3(0, 0.01, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.2, Color(1, 1, 1, 1))
	fade.add_point(0.8, Color(1, 1, 1, 1))
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	gp.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.45, 1.0, 0.9, 0.9)
	q.material = mat
	gp.draw_pass_1 = q
	gp.visibility_range_end = 70.0
	parent.add_child(gp)
	gp.global_position = main


func _shafts(def: Dictionary) -> void:
	for s in (def.get("shafts", []) as Array):
		var top: Vector3 = s[0]
		var bottom: Vector3 = s[1]
		var h := top.distance_to(bottom)
		var cm := CylinderMesh.new()
		cm.top_radius = float(s[2])
		cm.bottom_radius = float(s[3])
		cm.height = h
		cm.radial_segments = 14
		cm.rings = 2
		cm.cap_top = false
		cm.cap_bottom = false
		var mat := ShaderMaterial.new()
		mat.shader = SHAFT_SHADER
		mat.set_shader_parameter("height", h)
		var mi := MeshInstance3D.new()
		mi.name = "LightShaft_%s" % shape.id
		mi.mesh = cm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		var dir := (top - bottom).normalized()
		mi.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, dir)), (top + bottom) * 0.5)
