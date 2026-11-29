extends RefCounted
## Procedural prop meshes for the world (vertex-coloured, one surface each,
## origin at the base, +Y up, built facing -Z where it matters).
## All functions are static: const MeshLib := preload("res://world/props/mesh_lib.gd")

const MB := preload("res://world/props/mesh_builder.gd")


static func _c(r: float, g: float, b: float, a: float = 1.0) -> Color:
	return Color(r, g, b, a)


static func _jit(rng: RandomNumberGenerator, c: Color, amt: float) -> Color:
	var k := 1.0 + rng.randf_range(-amt, amt)
	return Color(clampf(c.r * k, 0, 1), clampf(c.g * k, 0, 1), clampf(c.b * k, 0, 1), c.a)


# =================================================================== BEACH

## Curved palm: ringed trunk, feathery drooping fronds, coconuts.
static func palm(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var height := rng.randf_range(7.0, 9.5)
	var lean := Vector3(rng.randf_range(1.2, 2.8), 0.0, rng.randf_range(-0.6, 0.6))
	# Trunk along a quadratic curve.
	var pts: Array = []
	var radii: Array = []
	var cols: Array = []
	var n := 22
	var bark_a := _c(0.47, 0.36, 0.25)
	var bark_b := _c(0.36, 0.27, 0.19)
	for i in n + 1:
		var t := float(i) / n
		var p := Vector3(0, height * t, 0) + lean * (t * t)
		pts.append(p)
		var r := lerpf(0.3, 0.17, t) * (1.0 + (0.07 if i % 2 == 0 else -0.04))
		if i == 0:
			r = 0.42
		radii.append(r)
		var c := bark_a if i % 2 == 0 else bark_b
		cols.append(c.lerp(_c(0.55, 0.48, 0.36), t * 0.3))
	mb.sway = Vector2(1.0, 0.0)
	mb.sway_height = height
	mb.add_tube(pts, radii, cols, 9, false)
	var top: Vector3 = pts[n]
	var tip_dir: Vector3 = ((pts[n] as Vector3) - (pts[n - 1] as Vector3)).normalized()
	# Crown bulb.
	mb.add_sphere(top + tip_dir * 0.1, Vector3(0.32, 0.4, 0.32), 4, 8, _c(0.4, 0.33, 0.2))
	# Coconuts.
	for k in rng.randi_range(3, 6):
		var a := rng.randf() * TAU
		var cp := top + Vector3(cos(a) * 0.3, -0.35 - rng.randf() * 0.2, sin(a) * 0.3)
		mb.add_sphere(cp, Vector3(0.17, 0.19, 0.17), 4, 7, _c(0.36, 0.42, 0.14) if rng.randf() < 0.6 else _c(0.42, 0.3, 0.14))
	# Fronds.
	var leaf_count := rng.randi_range(9, 12)
	for l in leaf_count:
		var ang := TAU * float(l) / leaf_count + rng.randf_range(-0.2, 0.2)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var length := rng.randf_range(3.6, 4.8)
		var lift := rng.randf_range(0.3, 1.0)
		var droop := rng.randf_range(1.6, 2.6)
		var green := _c(0.2, 0.47, 0.13).lerp(_c(0.47, 0.55, 0.16), rng.randf() * 0.5)
		if rng.randf() < 0.12:
			green = _c(0.62, 0.55, 0.2)  # dry yellow frond
		_frond(mb, rng, top, dir, length, lift, droop, green)
	mb.sway = Vector2.ZERO
	mb.sway_height = 0.0
	return mb.commit()


static func _frond(mb: MB, rng: RandomNumberGenerator, base: Vector3, dir: Vector3,
		length: float, lift: float, droop: float, green: Color) -> void:
	var segs := 12
	var side := dir.cross(Vector3.UP).normalized()
	var spine: Array = []
	for i in segs + 1:
		var t := float(i) / segs
		var p := base + dir * (length * t) + Vector3.UP * (lift * t * 2.0 - droop * t * t * 1.6)
		spine.append(p)
	var spine_col := green.darkened(0.35)
	mb.sway = Vector2(1.0, 0.0)
	for i in segs:
		var t := float(i) / segs
		var a: Vector3 = spine[i]
		var b: Vector3 = spine[i + 1]
		var along := (b - a).normalized()
		var nrm := along.cross(side).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		# Spine (thin quad).
		mb.sway = Vector2(1.0, t)
		mb.add_quad(a - side * 0.03, b - side * 0.03, b + side * 0.03, a + side * 0.03, spine_col, nrm)
		# Leaflets on both sides, longest in the middle of the frond.
		var w := sin(PI * clampf(t * 1.1 + 0.05, 0.0, 1.0)) * 0.9 + 0.12
		for s in [-1.0, 1.0]:
			var out: Vector3 = side * s * w + Vector3.DOWN * w * 0.45 + along * w * 0.35
			var tip: Vector3 = a + out
			var c := _jit(rng, green.lerp(_c(0.4, 0.62, 0.18), t * 0.6), 0.08)
			mb.sway = Vector2(1.0, t + 0.3)
			mb.add_quad(a, a + along * 0.12, tip + along * 0.25, tip, c, nrm)
	mb.sway = Vector2.ZERO


## Beach umbrella with alternating colour panels.
static func umbrella(col_a: Color, col_b: Color) -> ArrayMesh:
	var mb := MB.new()
	var h := 2.35
	mb.add_cylinder(Vector3.ZERO, Vector3(0, h + 0.15, 0), 0.035, 0.03, 6, _c(0.85, 0.85, 0.82), _c(0.85, 0.85, 0.82))
	var segs := 12
	var r := 1.35
	var apex := Vector3(0, h + 0.2, 0)
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var p0 := Vector3(cos(a0) * r, h - 0.38, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, h - 0.38, sin(a1) * r)
		var mid := (p0 + p1) * 0.5
		var c := col_a if i % 2 == 0 else col_b
		var n := (p0 - apex).cross(p1 - apex).normalized()
		if n.y < 0.0:
			n = -n
		# Slightly scalloped panel: apex → rim with a drooping middle.
		mb.add_tri(apex, p0, p1, c, n)
		var drop := mid * 1.04 + Vector3(0, -0.12, 0)
		mb.add_tri(p0, drop, p1, c.darkened(0.08), n)
	mb.add_sphere(apex + Vector3(0, 0.05, 0), Vector3(0.07, 0.07, 0.07), 3, 6, col_b)
	return mb.commit()


## Sun lounger (reclined back rest), white frame + striped cushion.
static func lounger(cushion: Color) -> ArrayMesh:
	var mb := MB.new()
	var frame := _c(0.93, 0.93, 0.9)
	var L := 1.95
	var W := 0.66
	# legs
	for x in [-W * 0.45, W * 0.45]:
		for z in [-L * 0.45, L * 0.42]:
			mb.add_box(Vector3(x, 0.17, z), Vector3(0.05, 0.34, 0.05), frame)
	mb.add_box(Vector3(0, 0.36, 0.25), Vector3(W, 0.05, L * 0.62), frame)
	# seat cushion stripes
	var stripes := 6
	for i in stripes:
		var z0 := -0.33 + float(i) / stripes * 1.2
		var c := cushion if i % 2 == 0 else _c(0.97, 0.97, 0.95)
		mb.add_box(Vector3(0, 0.42, z0 + 0.1), Vector3(W * 0.94, 0.07, 1.2 / stripes), c)
	# reclined back
	var back := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-38.0)), Vector3(0, 0.45, -0.42))
	mb.xform = back
	mb.add_box(Vector3(0, 0.0, -0.32), Vector3(W, 0.05, 0.7), frame)
	for i in 3:
		var c2 := cushion if i % 2 == 0 else _c(0.97, 0.97, 0.95)
		mb.add_box(Vector3(0, 0.06, -0.1 - i * 0.22), Vector3(W * 0.94, 0.07, 0.22), c2)
	mb.xform = Transform3D.IDENTITY
	return mb.commit()


## Flat striped beach towel.
static func towel(a: Color, b: Color) -> ArrayMesh:
	var mb := MB.new()
	var stripes := 7
	for i in stripes:
		var z := -0.85 + (float(i) + 0.5) / stripes * 1.7
		mb.add_box(Vector3(0, 0.015, z), Vector3(0.9, 0.03, 1.7 / stripes), a if i % 2 == 0 else b)
	return mb.commit()


## Lifeguard tower: stilts, platform, hut, ladder, flag.
static func lifeguard_tower() -> ArrayMesh:
	var mb := MB.new()
	var white := _c(0.95, 0.95, 0.92)
	var red := _c(0.85, 0.16, 0.12)
	var wood := _c(0.55, 0.4, 0.27)
	for x in [-1.1, 1.1]:
		for z in [-1.1, 1.1]:
			mb.add_cylinder(Vector3(x * 1.1, 0, z * 1.1), Vector3(x, 2.4, z), 0.09, 0.08, 6, white, white)
	# cross braces
	mb.add_obox(Vector3(0, 1.2, 1.15), Vector3(1.2, 0, 0).rotated(Vector3.BACK, 0.6), Vector3(0, 0.04, 0), Vector3(0, 0, 0.04), white)
	mb.add_obox(Vector3(0, 1.2, -1.15), Vector3(1.2, 0, 0).rotated(Vector3.BACK, -0.6), Vector3(0, 0.04, 0), Vector3(0, 0, 0.04), white)
	mb.add_box(Vector3(0, 2.45, 0), Vector3(2.8, 0.12, 2.8), wood)
	# hut walls (red with white stripe), front open towards -Z
	mb.add_box(Vector3(0, 3.3, 0.9), Vector3(2.2, 1.6, 0.1), red)
	mb.add_box(Vector3(-1.05, 3.3, 0.2), Vector3(0.1, 1.6, 1.5), red)
	mb.add_box(Vector3(1.05, 3.3, 0.2), Vector3(0.1, 1.6, 1.5), red)
	mb.add_box(Vector3(0, 2.75, -0.5), Vector3(2.2, 0.5, 0.08), white)
	mb.add_box(Vector3(0, 3.65, 0.86), Vector3(2.22, 0.2, 0.12), white)
	# roof
	mb.add_obox(Vector3(0, 4.25, 0.1), Vector3(1.45, 0, 0), Vector3(0, 0.08, 0).rotated(Vector3.RIGHT, -0.25), Vector3(0, 0, 1.3).rotated(Vector3.RIGHT, -0.25), white)
	# ladder
	for x in [-0.3, 0.3]:
		mb.add_obox(Vector3(x, 1.2, -2.0), Vector3(0.04, 0, 0), Vector3(0, 1.35, 0).rotated(Vector3.RIGHT, 0.5), Vector3(0, 0, 0.04), white)
	for i in 6:
		var t := (float(i) + 0.5) / 6.0
		var p := Vector3(0, 0.2 + t * 2.2, -2.6 + t * 1.25)
		mb.add_box(p, Vector3(0.6, 0.05, 0.12), wood)
	# flag pole + flag
	mb.add_cylinder(Vector3(1.0, 4.2, 0.8), Vector3(1.0, 6.2, 0.8), 0.03, 0.025, 5, white, white)
	mb.sway = Vector2(0.0, 1.0)
	mb.add_quad(Vector3(1.0, 6.15, 0.8), Vector3(1.9, 6.05, 0.8), Vector3(1.9, 5.55, 0.8), Vector3(1.0, 5.6, 0.8), red, Vector3.BACK)
	mb.sway = Vector2.ZERO
	return mb.commit()


## Buoy (floating marker ball with a white band).
static func buoy(col: Color, big: bool = false) -> ArrayMesh:
	var mb := MB.new()
	var r := 0.45 if big else 0.28
	mb.add_sphere(Vector3(0, 0.0, 0), Vector3(r, r * 0.9, r), 6, 10, col, Callable(), col.darkened(0.3))
	mb.add_cylinder(Vector3(0, -r * 0.15, 0), Vector3(0, r * 0.15, 0), r * 1.03, r * 1.03, 10, _c(0.96, 0.96, 0.95), _c(0.96, 0.96, 0.95))
	if big:
		mb.add_cylinder(Vector3(0, r * 0.8, 0), Vector3(0, r * 2.6, 0), 0.05, 0.04, 5, col, col)
		mb.add_sphere(Vector3(0, r * 2.7, 0), Vector3(0.1, 0.1, 0.1), 3, 6, _c(1, 0.9, 0.3, 0.3))
	return mb.commit()


## Rock: noise-deformed ellipsoid with flattened base. `kind`: 0 beach, 1 reef (algae), 2 deep.
static func rock(seed_v: int, kind: int = 0) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.frequency = 1.3
	n.fractal_octaves = 3
	var mb := MB.new()
	var base_col: Color = [_c(0.55, 0.5, 0.45), _c(0.42, 0.36, 0.32), _c(0.3, 0.31, 0.34)][kind]
	var top_col: Color = [_c(0.66, 0.6, 0.53), _c(0.4, 0.42, 0.3), _c(0.36, 0.34, 0.4)][kind]
	var squash := Vector3(rng.randf_range(0.8, 1.3), rng.randf_range(0.55, 0.9), rng.randf_range(0.8, 1.3))
	var deform := func(d: Vector3) -> float:
		return 1.0 + n.get_noise_3dv(d * 1.2) * 0.45 + n.get_noise_3dv(d * 3.1) * 0.12
	mb.add_sphere(Vector3(0, 0.15, 0), squash, 7, 11, top_col, deform, base_col)
	return mb.commit()


## Dune grass clump.
static func grass_clump(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var blades := rng.randi_range(9, 14)
	for i in blades:
		var a := rng.randf() * TAU
		var h := rng.randf_range(0.45, 1.0)
		var out := Vector3(cos(a), 0, sin(a))
		var bend := rng.randf_range(0.15, 0.45)
		var root := out * rng.randf_range(0.0, 0.15)
		var mid := root + out * bend * 0.4 + Vector3(0, h * 0.55, 0)
		var tip := root + out * bend + Vector3(0, h, 0)
		var side := out.cross(Vector3.UP).normalized() * 0.03
		var c0 := _c(0.42, 0.45, 0.2)
		var c1 := _c(0.72, 0.7, 0.36).lerp(_c(0.55, 0.62, 0.28), rng.randf())
		mb.sway = Vector2(0.0, 0.0)
		mb.add_quad(root - side, root + side, mid + side * 0.7, mid - side * 0.7, c0)
		mb.sway = Vector2(0.6, 0.0)
		mb.add_tri(mid - side * 0.7, mid + side * 0.7, tip, c1)
	return mb.commit()


## Beach bar: posts, thatched pyramid roof, counter, stools, sign.
static func beach_bar() -> ArrayMesh:
	var mb := MB.new()
	var wood := _c(0.5, 0.35, 0.22)
	var dark := _c(0.36, 0.25, 0.16)
	var straw := _c(0.82, 0.68, 0.38)
	var straw2 := _c(0.7, 0.55, 0.3)
	for x in [-2.2, 2.2]:
		for z in [-1.7, 1.7]:
			mb.add_cylinder(Vector3(x, 0, z), Vector3(x, 2.9, z), 0.11, 0.1, 6, wood, wood)
	mb.add_box(Vector3(0, 0.08, 0), Vector3(4.8, 0.16, 3.8), dark)
	# counter (U shape)
	mb.add_box(Vector3(0, 0.55, -1.2), Vector3(3.8, 1.1, 0.5), wood, _c(0.88, 0.85, 0.8))
	mb.add_box(Vector3(-1.75, 0.55, 0.0), Vector3(0.45, 1.1, 2.0), wood, _c(0.88, 0.85, 0.8))
	mb.add_box(Vector3(1.75, 0.55, 0.0), Vector3(0.45, 1.1, 2.0), wood, _c(0.88, 0.85, 0.8))
	# bottles on back shelf
	mb.add_box(Vector3(0, 1.3, 1.6), Vector3(3.0, 0.08, 0.3), dark)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 12:
		var bc: Color = [_c(0.2, 0.55, 0.25, 0.7), _c(0.55, 0.3, 0.12, 0.7), _c(0.2, 0.3, 0.7, 0.7), _c(0.85, 0.8, 0.3, 0.7)][i % 4]
		mb.add_cylinder(Vector3(-1.3 + i * 0.24, 1.34, 1.6), Vector3(-1.3 + i * 0.24, 1.62 + rng.randf() * 0.1, 1.6), 0.05, 0.03, 5, bc, bc)
	# stools
	for i in 4:
		var x := -1.4 + i * 0.95
		mb.add_cylinder(Vector3(x, 0, -1.9), Vector3(x, 0.75, -1.9), 0.04, 0.04, 5, dark, dark)
		mb.add_cylinder(Vector3(x, 0.75, -1.9), Vector3(x, 0.82, -1.9), 0.2, 0.2, 8, _c(0.85, 0.2, 0.15), _c(0.85, 0.2, 0.15), true)
	# thatched roof: layered pyramids
	for layer in 3:
		var y0 := 2.8 + layer * 0.35
		var half := 3.3 - layer * 0.75
		var apex := Vector3(0, 4.6, 0)
		var c := straw if layer % 2 == 0 else straw2
		var corners := [Vector3(-half, y0, -half * 0.85), Vector3(half, y0, -half * 0.85), Vector3(half, y0, half * 0.85), Vector3(-half, y0, half * 0.85)]
		for i in 4:
			var p0: Vector3 = corners[i]
			var p1: Vector3 = corners[(i + 1) % 4]
			var nn := (p1 - p0).cross(apex - p0).normalized()
			if nn.y < 0.0:
				nn = -nn
			mb.add_tri(p0, p1, apex, c, nn)
	# sign board
	mb.add_box(Vector3(0, 2.6, -1.95), Vector3(2.2, 0.45, 0.06), _c(0.15, 0.6, 0.7), _c(0.15, 0.6, 0.7))
	mb.add_box(Vector3(0, 2.6, -1.99), Vector3(1.8, 0.2, 0.02), _c(0.98, 0.85, 0.3))
	return mb.commit()


## Sandcastle: mound, towers with crenellations, keep and a little flag.
static func sandcastle(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var sand := _c(0.85, 0.72, 0.5)
	var sand2 := _c(0.77, 0.63, 0.42)
	mb.add_cylinder(Vector3(0, -0.05, 0), Vector3(0, 0.25, 0), 1.0, 0.75, 12, sand2, sand, true)
	for i in 4:
		var a := TAU * float(i) / 4.0 + 0.4
		var p := Vector3(cos(a) * 0.62, 0.25, sin(a) * 0.62)
		var h := rng.randf_range(0.35, 0.55)
		mb.add_cylinder(p, p + Vector3(0, h, 0), 0.17, 0.15, 8, sand, sand, true)
		for k in 4:
			var b := TAU * float(k) / 4.0
			mb.add_box(p + Vector3(cos(b) * 0.11, h + 0.04, sin(b) * 0.11), Vector3(0.07, 0.08, 0.07), sand)
	mb.add_cylinder(Vector3(0, 0.25, 0), Vector3(0, 0.95, 0), 0.26, 0.22, 10, sand, sand, true)
	mb.add_cylinder(Vector3(0, 0.95, 0), Vector3(0, 1.2, 0), 0.22, 0.02, 10, sand2, sand2)
	mb.add_cylinder(Vector3(0, 1.1, 0), Vector3(0, 1.5, 0), 0.01, 0.01, 3, _c(0.9, 0.9, 0.9), _c(0.9, 0.9, 0.9))
	mb.sway = Vector2(0, 1)
	mb.add_quad(Vector3(0, 1.5, 0), Vector3(0.2, 1.45, 0), Vector3(0.2, 1.36, 0), Vector3(0, 1.38, 0), _c(0.9, 0.15, 0.15), Vector3.BACK)
	return mb.commit()


## Hotel / apartment block with balcony bands and glass rows.
static func hotel(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var w := rng.randf_range(18.0, 34.0)
	var d := rng.randf_range(12.0, 18.0)
	var floors := rng.randi_range(5, 12)
	var fh := 3.1
	var h := floors * fh
	var pastel: Color = [_c(0.96, 0.95, 0.9), _c(0.98, 0.86, 0.74), _c(0.95, 0.92, 0.72), _c(0.78, 0.88, 0.95), _c(0.98, 0.8, 0.8)][rng.randi() % 5]
	var glass := _c(0.16, 0.3, 0.42)
	mb.add_box(Vector3(0, h * 0.5, 0), Vector3(w, h, d), glass, pastel)
	for f in floors:
		var y := (f + 1) * fh - 0.2
		mb.add_box(Vector3(0, y, -0.4), Vector3(w + 0.4, 0.28, d + 0.8), pastel)
		# vertical pillars every ~6 m on the sea-facing side (+Z faces the sea when rotated)
	var cols := int(w / 6.0)
	for c in cols + 1:
		var x := -w * 0.5 + c * (w / cols)
		mb.add_box(Vector3(x, h * 0.5, d * 0.5 + 0.05), Vector3(0.5, h, 0.3), pastel)
		mb.add_box(Vector3(x, h * 0.5, -d * 0.5 - 0.05), Vector3(0.5, h, 0.3), pastel)
	mb.add_box(Vector3(0, h + 0.6, 0), Vector3(w * 0.4, 1.2, d * 0.5), pastel.darkened(0.1))
	return mb.commit()


## Big green hill / island body (noise-deformed dome).
static func hill(seed_v: int, rocky: bool = false) -> ArrayMesh:
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.frequency = 1.6
	n.fractal_octaves = 4
	var mb := MB.new()
	var green := _c(0.3, 0.5, 0.2) if not rocky else _c(0.42, 0.45, 0.32)
	var rockc := _c(0.48, 0.44, 0.38)
	var deform := func(dd: Vector3) -> float:
		return 1.0 + n.get_noise_3dv(dd) * 0.28
	var base_i := mb.vertex_count()
	mb.add_sphere(Vector3.ZERO, Vector3(1, 1, 1), 10, 20, green, deform, rockc, true)
	# Darker / rocky on steep parts.
	for i in range(base_i, mb.vertex_count()):
		var nn: Vector3 = mb.normals[i]
		var steep := 1.0 - clampf(nn.y, 0.0, 1.0)
		mb.colors[i] = mb.colors[i].lerp(rockc, clampf(steep * 1.4 - 0.2, 0.0, 1.0))
	return mb.commit()


# =================================================================== SEABED

static func shell(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var c: Color = [_c(0.95, 0.85, 0.75), _c(0.95, 0.7, 0.6), _c(0.9, 0.9, 0.85)][rng.randi() % 3]
	# scallop: fan of ridged triangles
	var ribs := 9
	for i in ribs:
		var a0 := PI * (0.1 + 0.8 * float(i) / ribs)
		var a1 := PI * (0.1 + 0.8 * float(i + 1) / ribs)
		var p0 := Vector3(cos(a0) * 0.12, 0.03, -sin(a0) * 0.12)
		var p1 := Vector3(cos(a1) * 0.12, 0.03, -sin(a1) * 0.12)
		var mid := (p0 + p1) * 0.5 + Vector3(0, 0.015, 0)
		var cc := c if i % 2 == 0 else c.darkened(0.12)
		mb.add_tri(Vector3(0, 0.01, 0), p0, mid, cc, Vector3.UP)
		mb.add_tri(Vector3(0, 0.01, 0), mid, p1, cc, Vector3.UP)
	return mb.commit()


static func starfish(col: Color) -> ArrayMesh:
	var mb := MB.new()
	var arms := 5
	var center := Vector3(0, 0.035, 0)
	for i in arms:
		var a := TAU * float(i) / arms
		var a_l := a - PI / arms
		var a_r := a + PI / arms
		var tip := Vector3(cos(a) * 0.2, 0.012, sin(a) * 0.2)
		var l := Vector3(cos(a_l) * 0.06, 0.02, sin(a_l) * 0.06)
		var r := Vector3(cos(a_r) * 0.06, 0.02, sin(a_r) * 0.06)
		mb.add_tri(center, l, tip, col, Vector3.UP)
		mb.add_tri(center, tip, r, col.darkened(0.1), Vector3.UP)
	return mb.commit()


## Short seaweed tuft (ribbons) — sways.
static func seaweed(seed_v: int, tall: bool = false) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var blades := rng.randi_range(4, 7) if not tall else rng.randi_range(3, 5)
	var base_c: Color = [_c(0.18, 0.42, 0.16), _c(0.36, 0.38, 0.12), _c(0.45, 0.3, 0.14)][rng.randi() % 3]
	for b in blades:
		var h := rng.randf_range(0.6, 1.4) if not tall else rng.randf_range(5.0, 11.0)
		var segs := 5 if not tall else 10
		var a := rng.randf() * TAU
		var root := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.0, 0.25 if not tall else 0.6)
		var pts: Array = []
		var sides: Array = []
		var widths: Array = []
		var cols: Array = []
		var lean := Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3))
		var side := Vector3(cos(a + 1.3), 0, sin(a + 1.3))
		for i in segs + 1:
			var t := float(i) / segs
			pts.append(root + Vector3(0, h * t, 0) + lean * t * t * h * 0.3 + side * sin(t * 6.0 + b) * 0.08 * h * 0.1)
			sides.append(side.rotated(Vector3.UP, t * 1.4))
			widths.append((0.05 + 0.06 * sin(PI * t)) * (1.0 if not tall else 2.6))
			cols.append(base_c.lerp(base_c.lightened(0.35), t))
		mb.sway = Vector2(1.0, 0.0)
		mb.sway_height = h
		mb.add_ribbon(pts, sides, widths, cols)
		if tall:
			# kelp bladders + leaves along the stipe
			for i in range(2, segs, 2):
				var p: Vector3 = pts[i]
				mb.add_sphere(p, Vector3(0.09, 0.12, 0.09), 3, 5, _c(0.6, 0.5, 0.15))
	mb.sway_height = 0.0
	mb.sway = Vector2.ZERO
	return mb.commit()


## Branching (staghorn) coral; neutral colours, tinted per instance.
static func coral_branching(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	mb.sway = Vector2(1.0, 0.0)
	mb.sway_height = 1.8
	_branch(mb, rng, Vector3.ZERO, Vector3(0, 1, 0), 0.65, 0.12, 0)
	mb.sway_height = 0.0
	return mb.commit()


static func _branch(mb: MB, rng: RandomNumberGenerator, p: Vector3, dir: Vector3, length: float, r: float, depth: int) -> void:
	var end := p + dir.normalized() * length
	var c0 := _c(0.55, 0.52, 0.5).lerp(_c(0.85, 0.82, 0.8), float(depth) / 3.0)
	var c1 := _c(0.6, 0.58, 0.55).lerp(_c(0.98, 0.95, 0.92), float(depth + 1) / 3.0)
	mb.add_cylinder(p, end, r, r * 0.72, 6, c0, c1, depth >= 2)
	if depth >= 3:
		return
	var kids := rng.randi_range(2, 3)
	for k in kids:
		var nd := dir.normalized().rotated(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.35, 0.8))
		nd.y = absf(nd.y) + 0.2
		_branch(mb, rng, end, nd, length * rng.randf_range(0.6, 0.85), r * 0.72, depth + 1)


## Brain coral: bumpy hemisphere with maze-like grooves.
static func coral_brain(seed_v: int) -> ArrayMesh:
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	n.frequency = 2.2
	var mb := MB.new()
	var deform := func(d: Vector3) -> float:
		return 1.0 + clampf(n.get_noise_3dv(d), -1.0, 1.0) * 0.06
	var start := mb.vertex_count()
	mb.add_sphere(Vector3.ZERO, Vector3(0.7, 0.5, 0.7), 12, 18, _c(0.8, 0.78, 0.72), deform, _c(0.45, 0.43, 0.4), true)
	for i in range(start, mb.vertex_count()):
		var v: Vector3 = mb.verts[i]
		var g := clampf(n.get_noise_3dv(v / Vector3(0.7, 0.5, 0.7)) * 2.0 + 0.5, 0.0, 1.0)
		mb.colors[i] = mb.colors[i].darkened(0.35 * (1.0 - g))
	return mb.commit()


## Sea fan (gorgonian): flat lacy branching fan, double-sided.
static func coral_fan(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	mb.sway = Vector2(1.0, 0.0)
	mb.sway_height = 1.6
	_fan_branch(mb, rng, Vector3.ZERO, Vector3(0, 1, 0), 0.5, 0.035, 0)
	mb.sway_height = 0.0
	return mb.commit()


static func _fan_branch(mb: MB, rng: RandomNumberGenerator, p: Vector3, dir: Vector3, length: float, w: float, depth: int) -> void:
	var end := p + dir * length
	var side := Vector3(0, 0, 1).cross(dir).normalized() * w
	var c := _c(0.7, 0.66, 0.62).lerp(_c(0.95, 0.9, 0.85), float(depth) / 4.0)
	mb.add_quad(p - side, p + side, end + side * 0.7, end - side * 0.7, c, Vector3(0, 0, 1))
	if depth >= 4:
		return
	for s in [-1.0, 1.0]:
		var nd := dir.rotated(Vector3(0, 0, 1), s * rng.randf_range(0.25, 0.55)).normalized()
		_fan_branch(mb, rng, end, nd, length * rng.randf_range(0.7, 0.9), w * 0.75, depth + 1)


## Tube coral / sponge cluster.
static func coral_tubes(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var count := rng.randi_range(4, 8)
	for i in count:
		var a := rng.randf() * TAU
		var p := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.0, 0.35)
		var h := rng.randf_range(0.35, 1.2)
		var r := rng.randf_range(0.08, 0.16)
		var tilt := Vector3(rng.randf_range(-0.15, 0.15), 1, rng.randf_range(-0.15, 0.15)).normalized()
		var top := p + tilt * h
		mb.add_cylinder(p, top, r * 0.8, r, 8, _c(0.6, 0.58, 0.55), _c(0.92, 0.9, 0.86))
		# dark inside rim
		mb.add_cylinder(top, top - tilt * 0.15, r * 0.85, r * 0.8, 8, _c(0.25, 0.22, 0.2), _c(0.1, 0.08, 0.08))
		mb.add_cylinder(top - tilt * 0.14, top - tilt * 0.15, r * 0.8, 0.0, 8, _c(0.1, 0.08, 0.08), _c(0.1, 0.08, 0.08))
	return mb.commit()


## Sea anemone: base + soft tentacles (sway, partially glowing tips).
static func anemone(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	mb.add_cylinder(Vector3.ZERO, Vector3(0, 0.2, 0), 0.22, 0.2, 10, _c(0.6, 0.55, 0.5), _c(0.75, 0.7, 0.65), true)
	var n := 22
	for i in n:
		var a := rng.randf() * TAU
		var rr := rng.randf_range(0.03, 0.18)
		var p := Vector3(cos(a) * rr, 0.2, sin(a) * rr)
		var dir := Vector3(cos(a) * 0.5, 1.0, sin(a) * 0.5).normalized()
		mb.sway = Vector2(1.0, 0.0)
		mb.sway_height = 0.6
		mb.add_cylinder(p, p + dir * rng.randf_range(0.25, 0.45), 0.025, 0.012, 4, _c(0.85, 0.8, 0.75), _c(0.98, 0.95, 0.92, 0.6))
	mb.sway_height = 0.0
	mb.sway = Vector2.ZERO
	return mb.commit()


static func barrel() -> ArrayMesh:
	var mb := MB.new()
	var wood := _c(0.42, 0.3, 0.2)
	var band := _c(0.35, 0.32, 0.3)
	mb.add_cylinder(Vector3(0, 0, 0), Vector3(0, 0.45, 0), 0.3, 0.36, 10, wood, wood, false, true)
	mb.add_cylinder(Vector3(0, 0.45, 0), Vector3(0, 0.9, 0), 0.36, 0.3, 10, wood, wood, true)
	for y in [0.12, 0.45, 0.78]:
		var r := 0.36 if y == 0.45 else 0.33
		mb.add_cylinder(Vector3(0, y - 0.03, 0), Vector3(0, y + 0.03, 0), r + 0.012, r + 0.012, 10, band, band)
	return mb.commit()


static func amphora() -> ArrayMesh:
	var mb := MB.new()
	var clay := _c(0.66, 0.38, 0.24)
	var pts: Array = []
	var radii: Array = []
	var cols: Array = []
	var prof := [[0.0, 0.02], [0.1, 0.12], [0.35, 0.24], [0.6, 0.26], [0.85, 0.17], [1.0, 0.08], [1.15, 0.07], [1.2, 0.09]]
	for p in prof:
		pts.append(Vector3(0, p[0], 0))
		radii.append(p[1])
		cols.append(clay.lerp(_c(0.5, 0.42, 0.3), 0.5 - p[0] * 0.3))
	mb.add_tube(pts, radii, cols, 10, true)
	for s in [-1.0, 1.0]:
		mb.add_cylinder(Vector3(0.08 * s, 1.08, 0), Vector3(0.2 * s, 0.95, 0), 0.025, 0.025, 4, clay, clay)
		mb.add_cylinder(Vector3(0.2 * s, 0.95, 0), Vector3(0.2 * s, 0.82, 0), 0.025, 0.025, 4, clay, clay)
	return mb.commit()


static func anchor() -> ArrayMesh:
	var mb := MB.new()
	var iron := _c(0.3, 0.24, 0.2)
	mb.add_cylinder(Vector3(0, 0, 0), Vector3(0, 2.4, 0), 0.08, 0.07, 6, iron, iron)
	mb.add_box(Vector3(0, 2.2, 0), Vector3(1.4, 0.12, 0.12), iron)
	mb.add_cylinder(Vector3(0, 2.5, 0), Vector3(0, 2.65, 0), 0.16, 0.16, 8, iron, iron)
	# curved arms
	var prev := Vector3(-0.9, 0.5, 0)
	for i in 9:
		var a := PI * (1.0 - float(i + 1) / 9.0)
		var p := Vector3(cos(a) * 0.9, 0.5 - sin(a) * 0.45, 0)
		mb.add_cylinder(prev, p, 0.07, 0.07, 5, iron, iron)
		prev = p
	for s in [-1.0, 1.0]:
		var tip := Vector3(0.9 * s, 0.5, 0)
		mb.add_cylinder(tip, tip + Vector3(-0.15 * s, 0.35, 0), 0.09, 0.01, 5, iron, iron)
	return mb.commit()


static func crate() -> ArrayMesh:
	var mb := MB.new()
	var w := _c(0.5, 0.38, 0.24)
	mb.add_box(Vector3(0, 0.4, 0), Vector3(0.8, 0.8, 0.8), w)
	for y in [0.06, 0.74]:
		mb.add_box(Vector3(0, y, 0), Vector3(0.84, 0.1, 0.84), w.darkened(0.25))
	return mb.commit()


## Sunken wooden ship (≈26 m) with broken hull, deck, stumps of masts and a cabin.
static func shipwreck(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var wood := _c(0.33, 0.25, 0.18)
	var wood2 := _c(0.26, 0.2, 0.15)
	var algae := _c(0.25, 0.36, 0.2)
	var L := 26.0
	var sections := 18
	var ring := 9
	var rows: Array = []
	for s in sections + 1:
		var t := float(s) / sections
		var z := lerpf(-L * 0.5, L * 0.5, t)
		var widen := sin(PI * clampf(t * 0.95 + 0.04, 0.0, 1.0))
		var half_w := 3.4 * pow(widen, 0.6) + 0.1
		var depth := 4.2 * pow(widen, 0.3)
		var deck_y := 4.0 + 1.2 * pow(absf(t - 0.5) * 2.0, 2.0)
		var row: Array = []
		for k in ring + 1:
			var a := PI * float(k) / ring   # 0..PI → left deck edge, keel, right deck edge
			var x := -cos(a) * half_w
			var y := deck_y - sin(a) * depth
			row.append(Vector3(x, y, z))
		rows.append(row)
	for s in sections:
		for k in ring:
			# Knock out some planks for a broken look (one side more damaged).
			var broken := (k > ring / 2 and s > 6 and s < 12 and rng.randf() < 0.55) or rng.randf() < 0.05
			if broken:
				continue
			var a: Vector3 = rows[s][k]
			var b: Vector3 = rows[s + 1][k]
			var c: Vector3 = rows[s + 1][k + 1]
			var d: Vector3 = rows[s][k + 1]
			var mid := (a + c) * 0.5
			var outward := Vector3(mid.x, mid.y - 2.0, 0).normalized()
			var col := wood if (s + k) % 2 == 0 else wood2
			col = col.lerp(algae, clampf((mid.y - 1.5) / 4.0, 0.0, 0.7) * rng.randf())
			mb.add_quad(a, b, c, d, col, outward)
	# deck planks (partially missing)
	for s in sections:
		if rng.randf() < 0.35:
			continue
		var l: Vector3 = rows[s][0]
		var r: Vector3 = rows[s][ring]
		var l2: Vector3 = rows[s + 1][0]
		var r2: Vector3 = rows[s + 1][ring]
		mb.add_quad(l, r, r2, l2, wood.lerp(algae, 0.5 * rng.randf()), Vector3.UP)
	# masts (broken stumps) + fallen mast
	mb.add_cylinder(Vector3(0, 4.0, -4.0), Vector3(0.2, 9.5, -4.2), 0.3, 0.25, 8, wood2, wood2.lerp(algae, 0.5), true)
	mb.add_cylinder(Vector3(0, 4.0, 4.5), Vector3(-0.3, 6.0, 4.4), 0.28, 0.26, 8, wood2, wood2, true)
	mb.add_cylinder(Vector3(1.0, 0.5, 6.0), Vector3(9.0, -0.5, 13.0), 0.25, 0.2, 8, wood2.lerp(algae, 0.4), wood2.lerp(algae, 0.6), true, true)
	# stern cabin
	mb.add_box(Vector3(0, 5.4, 9.5), Vector3(4.4, 2.0, 4.0), wood2, wood.lerp(algae, 0.5))
	mb.add_box(Vector3(0, 5.6, 7.45), Vector3(1.0, 1.2, 0.1), _c(0.05, 0.05, 0.05))
	return mb.commit()


## Ditched propeller plane (fuselage, wings, tail, prop) for the deep.
static func plane_wreck() -> ArrayMesh:
	var mb := MB.new()
	var body := _c(0.46, 0.5, 0.42)
	var rust := _c(0.45, 0.3, 0.2)
	var pts: Array = []
	var radii: Array = []
	var cols: Array = []
	var prof := [[-6.5, 0.35], [-5.8, 0.85], [-3.5, 1.05], [0.0, 1.0], [3.0, 0.75], [6.0, 0.4], [7.0, 0.22]]
	for p in prof:
		pts.append(Vector3(0, 1.1, p[0]))
		radii.append(p[1])
		cols.append(body.lerp(rust, 0.25 + 0.2 * sin(p[0])))
	mb.add_tube(pts, radii, cols, 12, true)
	# cockpit glass
	mb.add_sphere(Vector3(0, 1.95, -2.4), Vector3(0.55, 0.45, 1.2), 5, 10, _c(0.15, 0.25, 0.3))
	# wings (one broken short)
	mb.add_obox(Vector3(-4.6, 0.9, -1.8), Vector3(3.8, 0, 0), Vector3(0, 0.12, 0), Vector3(0, 0, 1.3), body)
	mb.add_obox(Vector3(2.6, 0.95, -1.8), Vector3(1.8, 0, 0).rotated(Vector3.BACK, 0.15), Vector3(0, 0.12, 0), Vector3(0, 0, 1.3), body.lerp(rust, 0.4))
	# tail
	mb.add_obox(Vector3(0, 1.9, 6.2), Vector3(0.06, 0, 0), Vector3(0, 1.0, 0).rotated(Vector3.RIGHT, -0.3), Vector3(0, 0, 0.8), body)
	mb.add_obox(Vector3(0, 1.2, 6.3), Vector3(2.0, 0, 0), Vector3(0, 0.07, 0), Vector3(0, 0, 0.6), body)
	# engine + prop
	mb.add_cylinder(Vector3(0, 1.1, -6.4), Vector3(0, 1.1, -6.9), 0.5, 0.25, 10, rust, rust, true)
	for i in 3:
		var a := TAU * float(i) / 3.0 + 0.3
		var d := Vector3(cos(a), sin(a), 0)
		mb.add_obox(Vector3(0, 1.1, -6.95) + d * 0.75, d * 0.75, Vector3(-d.y, d.x, 0) * 0.1, Vector3(0, 0, 0.04), _c(0.2, 0.18, 0.16))
	# broken-off wing lying nearby
	mb.add_obox(Vector3(5.5, 0.2, 2.5), Vector3(1.6, 0, 0).rotated(Vector3.UP, 0.7), Vector3(0, 0.1, 0), Vector3(0, 0, 1.1).rotated(Vector3.UP, 0.7), body.lerp(rust, 0.6))
	return mb.commit()


## Bioluminescent deep plant: dark stalks with glowing bulbs (vertex alpha 0 = emissive).
static func glow_plant(seed_v: int, glow: Color) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mb := MB.new()
	var stalks := rng.randi_range(3, 6)
	for i in stalks:
		var a := rng.randf() * TAU
		var root := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.0, 0.3)
		var h := rng.randf_range(0.6, 2.2)
		var tip := root + Vector3(rng.randf_range(-0.3, 0.3), h, rng.randf_range(-0.3, 0.3))
		mb.sway = Vector2(1.0, 0.0)
		mb.sway_height = 2.0
		mb.add_cylinder(root, tip, 0.04, 0.025, 5, _c(0.18, 0.1, 0.25), _c(0.25, 0.15, 0.35, 0.7))
		var g := Color(glow.r, glow.g, glow.b, 0.0)
		mb.add_sphere(tip, Vector3(0.11, 0.14, 0.11) * rng.randf_range(0.8, 1.5), 4, 6, g)
		if rng.randf() < 0.5:
			var mid := root.lerp(tip, 0.6)
			mb.add_sphere(mid + Vector3(0.08, 0, 0), Vector3(0.06, 0.06, 0.06), 3, 5, g)
	mb.sway = Vector2.ZERO
	mb.sway_height = 0.0
	return mb.commit()
