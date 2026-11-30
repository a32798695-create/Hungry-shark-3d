extends Node3D
## Places all procedural props (beach + seabed + distant scenery) using WorldInfo.
## Repeated props are MultiMeshes split into CELL-sized chunks (frustum culling +
## visibility ranges). Detail density is adjustable at runtime through
## MultiMesh.visible_instance_count (set_detail_visibility).
##
## Public data:
##   spots: Array[Dictionary]  {position: Vector3, yaw: float, type: &"lounger"|&"towel"|&"stand"}
##   landmarks: Dictionary     name -> Vector3

const MeshLib := preload("res://world/props/mesh_lib.gd")
const MB := preload("res://world/props/mesh_builder.gd")
const WM := preload("res://world/materials/world_materials.gd")

const CELL := 96.0
const CAVE_LAYOUT_PATH := "res://caves/cave_layout.gd"
const CORAL_TINTS: Array[Color] = [
	Color(1.0, 0.42, 0.62), Color(1.0, 0.55, 0.22), Color(0.66, 0.42, 1.0), Color(1.0, 0.85, 0.28),
	Color(0.95, 0.28, 0.3), Color(0.28, 0.88, 0.8), Color(0.62, 0.95, 0.32), Color(0.98, 0.7, 0.85),
]

var spots: Array = []
var landmarks: Dictionary = {}
var rng := RandomNumberGenerator.new()

var _bmin := Vector2(-330, -140)
var _bmax := Vector2(330, 530)
var _blockers: Array = []          # [Vector2 centre, radius]
var _detail_groups: Array = []     # {"mm": MultiMesh, "count": int, "min": float}
var _buoy_mm: MultiMesh
var _buoy_pos: PackedVector3Array = PackedVector3Array()
var _menu := false
var _cave_layout: Script = null


# =================================================================== entry points

func build_world(seed_v: int, density: float) -> void:
	rng.seed = seed_v
	_bmin = WorldInfo.WORLD_MIN + Vector2(-10, -10)
	_bmax = WorldInfo.WORLD_MAX + Vector2(10, 10)
	var t0 := Time.get_ticks_msec()
	_landmark_props()
	_beach()
	_far_scenery()
	_seabed()
	set_detail_visibility(density)
	print("[world] decor: %d nodes, %d ms" % [get_child_count(), Time.get_ticks_msec() - t0])


## Smaller decoration pass for the main-menu scene (rect in x/z).
func build_menu(seed_v: int, bmin: Vector2, bmax: Vector2) -> void:
	rng.seed = seed_v
	_menu = true
	_bmin = bmin
	_bmax = bmax
	_landmark_props()
	_beach()
	_far_scenery()
	_seabed_shallows()
	set_detail_visibility(1.0)


func set_detail_visibility(density: float) -> void:
	for g in _detail_groups:
		var mm: MultiMesh = g["mm"]
		var ratio := clampf(maxf(density, float(g["min"])), 0.0, 1.0)
		mm.visible_instance_count = int(ceil(int(g["count"]) * ratio))


func _process(_delta: float) -> void:
	if _buoy_mm == null:
		return
	for i in _buoy_pos.size():
		var p := _buoy_pos[i]
		var h := WorldInfo.get_water_height(p.x, p.z)
		var n := WorldInfo.get_wave_normal(p.x, p.z)
		var b := Basis(Quaternion(Vector3.UP, n))
		_buoy_mm.set_instance_transform(i, Transform3D(b, Vector3(p.x, h - 0.05, p.z)))


# =================================================================== helpers

func _in_bounds(x: float, z: float, margin: float = 0.0) -> bool:
	return x > _bmin.x + margin and x < _bmax.x - margin and z > _bmin.y + margin and z < _bmax.y - margin


func _blocked(p: Vector2, r: float) -> bool:
	for b in _blockers:
		if p.distance_to(b[0]) < r + float(b[1]):
			return true
	return false


func _block(p: Vector2, r: float) -> void:
	_blockers.append([p, r])


func _ground(x: float, z: float) -> Vector3:
	return Vector3(x, WorldInfo.get_terrain_height(x, z), z)


## Basis with yaw, scale and an "up" partially aligned to the terrain normal.
func _basis(yaw: float, scale: Vector3, up: Vector3 = Vector3.UP, align: float = 0.0) -> Basis:
	var b := Basis(Vector3.UP, yaw).scaled(scale)
	if align > 0.0:
		var u := Vector3.UP.slerp(up.normalized(), align)
		var q := Quaternion(Vector3.UP, u)
		b = Basis(q) * b
	return b


## Emit instances of `mesh` grouped in CELL chunks. Returns created MultiMeshes.
func _emit(mesh: Mesh, mat: Material, xforms: Array, customs: Array = [], vis_end: float = 0.0,
		shadow: bool = false, detail_min: float = -1.0, label: String = "Props") -> void:
	if xforms.is_empty():
		return
	var cells := {}
	for i in xforms.size():
		var t: Transform3D = xforms[i]
		var key := Vector2i(floori(t.origin.x / CELL), floori(t.origin.z / CELL))
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(i)
	for key in cells:
		var idxs: Array = cells[key]
		var k: Vector2i = key
		var center := Vector3((k.x + 0.5) * CELL, 0.0, (k.y + 0.5) * CELL)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = not customs.is_empty()
		mm.mesh = mesh
		mm.instance_count = idxs.size()
		for j in idxs.size():
			var t: Transform3D = xforms[idxs[j]]
			t.origin -= center
			mm.set_instance_transform(j, t)
			if mm.use_custom_data:
				mm.set_instance_custom_data(j, customs[idxs[j]])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [label, k.x, k.y]
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.position = center
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if vis_end > 0.0:
			mmi.visibility_range_end = vis_end + CELL * 0.5
			mmi.visibility_range_end_margin = 8.0
		add_child(mmi)
		if detail_min >= 0.0:
			_detail_groups.append({"mm": mm, "count": idxs.size(), "min": detail_min})


func _single(mesh: Mesh, mat: Material, xf: Transform3D, shadow: bool = true, label: String = "Prop") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _shore_point(x: float, d: float) -> Vector3:
	var z := WorldInfo.get_shore_z(x) + d
	return _ground(x, z)


# =================================================================== landmarks

func _landmark_props() -> void:
	var solid := WM.prop(&"solid")
	# Lifeguard towers (open side faces the sea).
	var tower_mesh := MeshLib.lifeguard_tower()
	for x in [-135.0, 8.0, 142.0]:
		var p := _shore_point(x, -24.0)
		if not _in_bounds(p.x, p.z):
			continue
		_single(tower_mesh, solid, Transform3D(_basis(PI + rng.randf_range(-0.1, 0.1), Vector3.ONE), p - Vector3(0, 0.15, 0)), true, "LifeguardTower")
		_block(Vector2(p.x, p.z), 4.0)
		landmarks["tower_%d" % int(x)] = p
		spots.append({"position": p + Vector3(0, 2.55, 0.2), "yaw": PI, "type": &"stand"})
	# Beach bar.
	var bp := _shore_point(-58.0, -46.0)
	if _in_bounds(bp.x, bp.z):
		_single(MeshLib.beach_bar(), solid, Transform3D(_basis(PI, Vector3.ONE), bp - Vector3(0, 0.1, 0)), true, "BeachBar")
		_block(Vector2(bp.x, bp.z), 7.0)
		landmarks["beach_bar"] = bp
	# Pier.
	var px := 76.0
	if _in_bounds(px, WorldInfo.get_shore_z(px)):
		_build_pier(px, -16.0, 62.0)
	_build_buoy_line()


func _build_pier(x: float, d0: float, d1: float) -> void:
	var mb := MB.new()
	var deck_y := 1.9
	var half_w := 1.7
	var z0 := WorldInfo.get_shore_z(x) + d0
	var z1 := WorldInfo.get_shore_z(x) + d1
	var plank := Color(0.58, 0.42, 0.28)
	var plank2 := Color(0.5, 0.36, 0.24)
	var post := Color(0.36, 0.27, 0.19)
	var z := z0
	var i := 0
	while z < z1:
		var c := plank if i % 2 == 0 else plank2
		if rng.randf() < 0.15:
			c = c.darkened(0.15)
		mb.add_box(Vector3(x, deck_y, z + 0.2), Vector3(half_w * 2.0, 0.09, 0.36), c)
		i += 1
		z += 0.42
	# stringers under the deck
	for sx in [-half_w + 0.2, half_w - 0.2]:
		mb.add_box(Vector3(x + sx, deck_y - 0.18, (z0 + z1) * 0.5), Vector3(0.18, 0.25, z1 - z0), post)
	# pilings down into the ground + railings
	var pz := z0 + 1.0
	while pz < z1:
		for sx in [-half_w, half_w]:
			var gy := WorldInfo.get_terrain_height(x + sx, pz)
			mb.add_cylinder(Vector3(x + sx, gy - 0.6, pz), Vector3(x + sx, deck_y + 1.05, pz), 0.16, 0.14, 7, post.darkened(0.25), post)
		pz += 4.0
	for sx in [-half_w, half_w]:
		mb.add_box(Vector3(x + sx, deck_y + 1.0, (z0 + z1) * 0.5), Vector3(0.1, 0.1, z1 - z0), plank)
		mb.add_box(Vector3(x + sx, deck_y + 0.55, (z0 + z1) * 0.5), Vector3(0.06, 0.06, z1 - z0), plank2)
	# end platform + lamp posts
	mb.add_box(Vector3(x, deck_y, z1 + 2.0), Vector3(7.0, 0.12, 4.5), plank2)
	for k in 4:
		var lz := lerpf(z0 + 6.0, z1, float(k) / 3.0)
		mb.add_cylinder(Vector3(x - half_w, deck_y, lz), Vector3(x - half_w, deck_y + 3.2, lz), 0.06, 0.05, 6, Color(0.2, 0.22, 0.25), Color(0.2, 0.22, 0.25))
		mb.add_sphere(Vector3(x - half_w, deck_y + 3.35, lz), Vector3(0.2, 0.22, 0.2), 4, 8, Color(1.0, 0.95, 0.75, 0.5))
	for ex in [-3.4, 3.4]:
		var gy2 := WorldInfo.get_terrain_height(x + ex, z1 + 2.0)
		mb.add_cylinder(Vector3(x + ex, gy2 - 0.6, z1 + 3.8), Vector3(x + ex, deck_y + 1.05, z1 + 3.8), 0.18, 0.16, 7, post.darkened(0.25), post)
		mb.add_cylinder(Vector3(x + ex, gy2 - 0.6, z1 + 0.2), Vector3(x + ex, deck_y, z1 + 0.2), 0.18, 0.16, 7, post.darkened(0.25), post)
	var mi := MeshInstance3D.new()
	mi.name = "Pier"
	mi.mesh = mb.commit()
	mi.material_override = WM.prop(&"solid")
	add_child(mi)
	_block(Vector2(x, (z0 + z1) * 0.5), 3.0)
	_block(Vector2(x, z0), 5.0)
	landmarks["pier_start"] = Vector3(x, deck_y + 0.1, z0)
	landmarks["pier_end"] = Vector3(x, deck_y + 0.1, z1 + 2.0)
	spots.append({"position": Vector3(x + 1.0, deck_y + 0.1, z1 + 2.5), "yaw": 0.0, "type": &"stand"})
	spots.append({"position": Vector3(x - 1.2, deck_y + 0.1, z1 + 1.5), "yaw": 0.3, "type": &"stand"})


func _build_buoy_line() -> void:
	var red := MeshLib.buoy(Color(0.62, 0.62, 0.6))
	var xs: Array = []
	var x := -165.0
	while x < 175.0:
		if absf(x - 76.0) > 8.0 and _in_bounds(x, WorldInfo.get_shore_z(x) + 36.0):
			xs.append(x)
		x += 3.6
	if xs.is_empty():
		return
	_buoy_mm = MultiMesh.new()
	_buoy_mm.transform_format = MultiMesh.TRANSFORM_3D
	_buoy_mm.use_custom_data = true
	_buoy_mm.mesh = red
	_buoy_mm.instance_count = xs.size()
	_buoy_pos.resize(xs.size())
	for i in xs.size():
		var bx: float = xs[i]
		var p := Vector3(bx, 0.0, WorldInfo.get_shore_z(bx) + 36.0 + sin(bx * 0.05) * 1.5)
		_buoy_pos[i] = p
		_buoy_mm.set_instance_transform(i, Transform3D(Basis(), p))
		# alternate red / white / yellow via the per-instance tint
		var tint := Color(1.0, 0.16, 0.1, 1.0)
		if i % 3 == 1:
			tint = Color(1.0, 1.0, 1.0, 1.0)
		elif i % 3 == 2:
			tint = Color(1.0, 0.8, 0.15, 1.0)
		_buoy_mm.set_instance_custom_data(i, tint)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "BuoyLine"
	mmi.multimesh = _buoy_mm
	mmi.material_override = WM.prop(&"solid")
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	landmarks["buoy_line_z"] = 36.0


# =================================================================== beach

func _beach() -> void:
	var solid := WM.prop(&"solid")
	# --- umbrella sets in rows along the resort beach
	var umb_meshes: Array = [
		MeshLib.umbrella(Color(0.92, 0.16, 0.14), Color(0.98, 0.97, 0.94)),
		MeshLib.umbrella(Color(0.12, 0.45, 0.85), Color(0.98, 0.97, 0.94)),
		MeshLib.umbrella(Color(1.0, 0.78, 0.15), Color(0.98, 0.45, 0.12)),
		MeshLib.umbrella(Color(0.1, 0.7, 0.62), Color(0.98, 0.97, 0.94)),
	]
	var lounger_meshes: Array = [MeshLib.lounger(Color(0.15, 0.5, 0.85)), MeshLib.lounger(Color(0.95, 0.4, 0.2)), MeshLib.lounger(Color(0.2, 0.7, 0.5))]
	var towel_meshes: Array = [
		MeshLib.towel(Color(0.95, 0.3, 0.45), Color(0.98, 0.95, 0.9)),
		MeshLib.towel(Color(0.2, 0.55, 0.9), Color(1.0, 0.88, 0.3)),
		MeshLib.towel(Color(0.3, 0.8, 0.45), Color(0.98, 0.95, 0.9)),
	]
	var umb_x: Array = [[], [], [], []]
	var lounger_x: Array = [[], [], []]
	var towel_x: Array = [[], [], []]
	for row in 3:
		var d := -12.5 - row * 7.5
		var x := -175.0 + rng.randf() * 4.0
		while x < 178.0:
			x += rng.randf_range(6.5, 9.5)
			if rng.randf() < 0.22:
				continue
			var gp := _shore_point(x, d + rng.randf_range(-1.2, 1.2))
			if not _in_bounds(gp.x, gp.z, 2.0) or _blocked(Vector2(gp.x, gp.z), 2.5):
				continue
			var yaw := rng.randf_range(-0.25, 0.25)
			var ui := rng.randi() % umb_meshes.size()
			(umb_x[ui] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3.ONE).rotated(Vector3(1, 0, 0), rng.randf_range(-0.06, 0.06)), gp - Vector3(0, 0.1, 0)))
			var setup := rng.randi() % 3
			var right := Vector3(cos(yaw), 0, -sin(yaw))
			if setup < 2:
				var li := rng.randi() % lounger_meshes.size()
				for s in [-1.0, 1.0]:
					var lp: Vector3 = gp + right * (0.55 * s) + Vector3(0, 0, -0.2)
					lp.y = WorldInfo.get_terrain_height(lp.x, lp.z)
					(lounger_x[li] as Array).append(Transform3D(_basis(yaw, Vector3.ONE), lp))
					spots.append({"position": lp + Vector3(0, 0.48, 0.1), "yaw": yaw, "type": &"lounger"})
			else:
				for s in [-1.0, 1.0]:
					if rng.randf() < 0.3:
						continue
					var ti := rng.randi() % towel_meshes.size()
					var tp: Vector3 = gp + right * (0.75 * s) + Vector3(0, 0, rng.randf_range(-0.6, 0.3))
					tp.y = WorldInfo.get_terrain_height(tp.x, tp.z) + 0.01
					(towel_x[ti] as Array).append(Transform3D(_basis(yaw + rng.randf_range(-0.2, 0.2), Vector3.ONE), tp))
					spots.append({"position": tp + Vector3(0, 0.05, 0), "yaw": yaw, "type": &"towel"})
			_block(Vector2(gp.x, gp.z), 1.6)
	# a few free towels close to the water
	for i in 26:
		var tx := rng.randf_range(-170.0, 170.0)
		var tp := _shore_point(tx, rng.randf_range(-9.0, -6.0))
		if not _in_bounds(tp.x, tp.z, 2.0) or _blocked(Vector2(tp.x, tp.z), 1.5):
			continue
		var yaw := rng.randf_range(-0.5, 0.5)
		var ti := rng.randi() % towel_meshes.size()
		(towel_x[ti] as Array).append(Transform3D(_basis(yaw, Vector3.ONE), tp + Vector3(0, 0.01, 0)))
		spots.append({"position": tp + Vector3(0, 0.05, 0), "yaw": yaw, "type": &"towel"})
		_block(Vector2(tp.x, tp.z), 1.2)
	for i in umb_meshes.size():
		_emit(umb_meshes[i], solid, umb_x[i], [], 0.0, true, -1.0, "Umbrellas")
	for i in lounger_meshes.size():
		_emit(lounger_meshes[i], solid, lounger_x[i], [], 170.0, true, -1.0, "Loungers")
	for i in towel_meshes.size():
		_emit(towel_meshes[i], solid, towel_x[i], [], 140.0, false, -1.0, "Towels")

	# --- sandcastles
	var castle := MeshLib.sandcastle(4)
	var cx: Array = []
	for i in 10:
		var p := _shore_point(rng.randf_range(-160.0, 160.0), rng.randf_range(-8.0, -5.0))
		if _in_bounds(p.x, p.z, 2.0) and not _blocked(Vector2(p.x, p.z), 1.2):
			cx.append(Transform3D(_basis(rng.randf() * TAU, Vector3.ONE * rng.randf_range(0.8, 1.3)), p - Vector3(0, 0.05, 0)))
			_block(Vector2(p.x, p.z), 1.2)
	_emit(castle, solid, cx, [], 120.0, true, -1.0, "Sandcastles")

	# --- palms
	var palm_meshes: Array = [MeshLib.palm(11), MeshLib.palm(23), MeshLib.palm(37)]
	var palm_x: Array = [[], [], []]
	var tries := 900
	var placed := 0
	var target := 150 if not _menu else 60
	while tries > 0 and placed < target:
		tries -= 1
		var x := rng.randf_range(_bmin.x, _bmax.x)
		var near_end := absf(x) > 185.0
		var d := rng.randf_range(-82.0, -30.0) if not near_end else rng.randf_range(-70.0, -9.0)
		if rng.randf() < 0.12:
			d = rng.randf_range(-30.0, -16.0)   # a few palms between umbrella rows
		var p := _shore_point(x, d)
		if not _in_bounds(p.x, p.z, 1.0) or _blocked(Vector2(p.x, p.z), 3.2):
			continue
		var pi := rng.randi() % 3
		var s := rng.randf_range(0.85, 1.25)
		(palm_x[pi] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3(s, s * rng.randf_range(0.9, 1.1), s)), p - Vector3(0, 0.2, 0)))
		_block(Vector2(p.x, p.z), 3.6)
		placed += 1
	for i in 3:
		_emit(palm_meshes[i], WM.prop(&"palm"), palm_x[i], [], 0.0, true, 0.55, "Palms")

	# --- dune grass
	var grass_meshes: Array = [MeshLib.grass_clump(1), MeshLib.grass_clump(2), MeshLib.grass_clump(3)]
	var grass_x: Array = [[], [], []]
	var gn := FastNoiseLite.new()
	gn.seed = 9
	gn.frequency = 0.03
	var count := 0
	tries = 9000
	while tries > 0 and count < (1400 if not _menu else 500):
		tries -= 1
		var x := rng.randf_range(_bmin.x, _bmax.x)
		var d := rng.randf_range(-140.0, -38.0)
		var p := _shore_point(x, d)
		if not _in_bounds(p.x, p.z) or gn.get_noise_2d(p.x, p.z) < -0.05 or _blocked(Vector2(p.x, p.z), 0.6):
			continue
		var gi := rng.randi() % 3
		var s := rng.randf_range(0.7, 1.5)
		(grass_x[gi] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3(s, s * rng.randf_range(0.8, 1.3), s), WorldInfo.get_terrain_normal(p.x, p.z), 0.6), p - Vector3(0, 0.03, 0)))
		count += 1
	for i in 3:
		_emit(grass_meshes[i], WM.prop(&"grass"), grass_x[i], [], 120.0, false, 0.25, "Grass")

	# --- rocks: clusters at both ends of the beach, half in the water (+ a breakwater)
	var rock_meshes: Array = [MeshLib.rock(5, 0), MeshLib.rock(6, 0), MeshLib.rock(7, 0), MeshLib.rock(8, 1)]
	var rock_x: Array = [[], [], [], []]
	for cluster_x in [-235.0, -205.0, 212.0, 248.0, 290.0, -285.0]:
		for i in 9:
			var x: float = cluster_x + rng.randf_range(-14.0, 14.0)
			var p := _shore_point(x, rng.randf_range(-22.0, 22.0))
			if not _in_bounds(p.x, p.z):
				continue
			var s := rng.randf_range(1.2, 4.5)
			var ri := rng.randi() % 4
			(rock_x[ri] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3.ONE * s), p - Vector3(0, s * 0.25, 0)))
	for i in 4:
		_emit(rock_meshes[i], WM.prop(&"solid"), rock_x[i], [], 0.0, true, -1.0, "BeachRocks")


# =================================================================== distant scenery

func _far_scenery() -> void:
	var distant := WM.prop(&"distant")
	# Hotels behind the dunes.
	var x := -300.0
	var hi := 0
	while x < 300.0:
		x += rng.randf_range(38.0, 60.0)
		if absf(x + 58.0) < 25.0:
			continue
		var d := rng.randf_range(-128.0, -112.0)
		var p := _shore_point(x, d)
		if _menu and not _in_bounds(p.x, p.z + 120.0):
			continue
		_single(MeshLib.hotel(100 + hi), distant, Transform3D(_basis(rng.randf_range(-0.15, 0.15), Vector3.ONE), p - Vector3(0, 1.0, 0)), false, "Hotel%d" % hi)
		hi += 1
	# Green hills further inland.
	var hill_mesh := MeshLib.hill(3)
	var hill_mesh2 := MeshLib.hill(4)
	var hx := -420.0
	while hx < 420.0:
		hx += rng.randf_range(90.0, 140.0)
		var p := _shore_point(hx, rng.randf_range(-260.0, -205.0))
		var sc := Vector3(rng.randf_range(70.0, 110.0), rng.randf_range(32.0, 55.0), rng.randf_range(50.0, 70.0))
		_single(hill_mesh if rng.randf() < 0.5 else hill_mesh2, distant, Transform3D(_basis(rng.randf() * TAU, sc), p - Vector3(0, 3.0, 0)), false, "Hill")
	if _menu:
		return
	# Islands on the horizon (rise from the deep seabed).
	var isl := MeshLib.hill(8, true)
	for ip in [Vector2(-250.0, 640.0), Vector2(210.0, 700.0), Vector2(430.0, 560.0)]:
		var gy := WorldInfo.get_terrain_height(ip.x, ip.y)
		var sc := Vector3(rng.randf_range(70.0, 95.0), absf(gy) + rng.randf_range(16.0, 28.0), rng.randf_range(60.0, 85.0))
		_single(isl, distant, Transform3D(_basis(rng.randf() * TAU, sc), Vector3(ip.x, gy - 2.0, ip.y)), false, "Island")


# =================================================================== seabed

func _seabed() -> void:
	_seabed_shallows()
	_seabed_reef()
	_seabed_deep()


func _rand_sea_point(d_min: float, d_max: float) -> Vector3:
	var x := rng.randf_range(_bmin.x, _bmax.x)
	var z := WorldInfo.get_shore_z(x) + rng.randf_range(d_min, d_max)
	if _in_cave_footprint(x, z):
		return Vector3(1e6, 0.0, 1e6) # rejected by every caller's _in_bounds()
	return _ground(x, z)


## v1.1: seabed props must not poke through the cave rock / tunnels (layout owned by caves/).
func _in_cave_footprint(x: float, z: float) -> bool:
	if _cave_layout == null:
		if not ResourceLoader.exists(CAVE_LAYOUT_PATH):
			return false
		_cave_layout = load(CAVE_LAYOUT_PATH)
	return float(_cave_layout.call("footprint_distance", x, z)) < 3.0


func _seabed_shallows() -> void:
	var solid := WM.prop(&"solid")
	var shell_meshes: Array = [MeshLib.shell(1), MeshLib.shell(2), MeshLib.shell(3)]
	var star_meshes: Array = [MeshLib.starfish(Color(0.95, 0.45, 0.15)), MeshLib.starfish(Color(0.85, 0.2, 0.35)), MeshLib.starfish(Color(0.55, 0.3, 0.85))]
	var shell_x: Array = [[], [], []]
	var star_x: Array = [[], [], []]
	var d_max := 45.0 if not _menu else 30.0
	for i in (700 if not _menu else 350):
		var p := _rand_sea_point(-3.0, d_max)
		if not _in_bounds(p.x, p.z):
			continue
		var n := WorldInfo.get_terrain_normal(p.x, p.z)
		var t := Transform3D(_basis(rng.randf() * TAU, Vector3.ONE * rng.randf_range(0.8, 1.6), n, 1.0), p - Vector3(0, 0.01, 0))
		if rng.randf() < 0.65:
			(shell_x[rng.randi() % 3] as Array).append(t)
		else:
			(star_x[rng.randi() % 3] as Array).append(t)
	for i in 3:
		_emit(shell_meshes[i], solid, shell_x[i], [], 55.0, false, 0.3, "Shells")
		_emit(star_meshes[i], solid, star_x[i], [], 60.0, false, 0.3, "Starfish")
	# Seaweed tufts in patches.
	var weed_meshes: Array = [MeshLib.seaweed(1), MeshLib.seaweed(2), MeshLib.seaweed(3)]
	var weed_x: Array = [[], [], []]
	var wn := FastNoiseLite.new()
	wn.seed = 13
	wn.frequency = 0.025
	var placed := 0
	var tries := 6000
	while tries > 0 and placed < (900 if not _menu else 400):
		tries -= 1
		var p := _rand_sea_point(6.0, d_max + 20.0)
		if not _in_bounds(p.x, p.z) or wn.get_noise_2d(p.x, p.z) < 0.1:
			continue
		var s := rng.randf_range(0.7, 1.6)
		(weed_x[rng.randi() % 3] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3.ONE * s), p - Vector3(0, 0.05, 0)))
		placed += 1
	for i in 3:
		_emit(weed_meshes[i], WM.prop(&"kelp"), weed_x[i], [], 80.0, false, 0.3, "Seaweed")
	# Small rocks.
	var rock_meshes: Array = [MeshLib.rock(21, 1), MeshLib.rock(22, 1)]
	var rx: Array = [[], []]
	for i in (160 if not _menu else 60):
		var p := _rand_sea_point(12.0, d_max + 10.0)
		if not _in_bounds(p.x, p.z):
			continue
		var s := rng.randf_range(0.4, 1.6)
		(rx[rng.randi() % 2] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3.ONE * s, WorldInfo.get_terrain_normal(p.x, p.z), 0.7), p - Vector3(0, s * 0.2, 0)))
	for i in 2:
		_emit(rock_meshes[i], solid, rx[i], [], 110.0, false, 0.4, "ShallowRocks")


func _coral_tint() -> Color:
	var c: Color = CORAL_TINTS[rng.randi() % CORAL_TINTS.size()]
	return Color(c.r, c.g, c.b, rng.randf_range(0.85, 1.0))


func _seabed_reef() -> void:
	var coral := WM.prop(&"coral")
	var pn := FastNoiseLite.new()
	pn.seed = 31
	pn.frequency = 0.018
	pn.fractal_octaves = 2
	var kinds: Array = [
		[[MeshLib.coral_branching(1), MeshLib.coral_branching(2), MeshLib.coral_branching(3)], 1100, Vector2(1.3, 3.0)],
		[[MeshLib.coral_brain(1), MeshLib.coral_brain(2)], 420, Vector2(1.0, 2.8)],
		[[MeshLib.coral_fan(1), MeshLib.coral_fan(2)], 480, Vector2(1.3, 3.2)],
		[[MeshLib.coral_tubes(1), MeshLib.coral_tubes(2)], 520, Vector2(1.1, 2.6)],
		[[MeshLib.anemone(1)], 300, Vector2(1.2, 2.4)],
	]
	for k in kinds:
		var meshes: Array = k[0]
		var count: int = k[1]
		var srange: Vector2 = k[2]
		var xs: Array = []
		var cs: Array = []
		for m in meshes:
			xs.append([])
			cs.append([])
		var placed := 0
		var tries := count * 8
		while tries > 0 and placed < count:
			tries -= 1
			var p := _rand_sea_point(42.0, 172.0)
			if not _in_bounds(p.x, p.z):
				continue
			var nv := pn.get_noise_2d(p.x, p.z)
			if nv < -0.12 and rng.randf() > 0.1:
				continue
			var mi := rng.randi() % meshes.size()
			var s := rng.randf_range(srange.x, srange.y)
			var n := WorldInfo.get_terrain_normal(p.x, p.z)
			(xs[mi] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3.ONE * s, n, 0.6), p - Vector3(0, 0.08 * s, 0)))
			(cs[mi] as Array).append(_coral_tint())
			placed += 1
		for i in meshes.size():
			_emit(meshes[i], coral, xs[i], cs[i], 140.0, false, 0.35, "Coral")
	# Kelp forests.
	var kelp_meshes: Array = [MeshLib.seaweed(41, true), MeshLib.seaweed(42, true), MeshLib.seaweed(43, true)]
	var kx: Array = [[], [], []]
	var kn := FastNoiseLite.new()
	kn.seed = 57
	kn.frequency = 0.012
	var placed_k := 0
	var tries_k := 5000
	while tries_k > 0 and placed_k < 420:
		tries_k -= 1
		var p := _rand_sea_point(55.0, 160.0)
		if not _in_bounds(p.x, p.z) or kn.get_noise_2d(p.x, p.z) < 0.28:
			continue
		var s := rng.randf_range(0.8, 1.4)
		(kx[rng.randi() % 3] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3(s, s * rng.randf_range(0.8, 1.3), s)), p - Vector3(0, 0.2, 0)))
		placed_k += 1
	for i in 3:
		_emit(kelp_meshes[i], WM.prop(&"kelp"), kx[i], [], 160.0, false, 0.35, "Kelp")
	# Reef rocks.
	var rock_meshes: Array = [MeshLib.rock(31, 1), MeshLib.rock(32, 1), MeshLib.rock(33, 1)]
	var rx: Array = [[], [], []]
	for i in 320:
		var p := _rand_sea_point(45.0, 190.0)
		if not _in_bounds(p.x, p.z):
			continue
		var s := rng.randf_range(1.0, 5.0)
		(rx[rng.randi() % 3] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3(s, s * rng.randf_range(0.6, 1.2), s), WorldInfo.get_terrain_normal(p.x, p.z), 0.5), p - Vector3(0, s * 0.3, 0)))
	for i in 3:
		_emit(rock_meshes[i], WM.prop(&"solid"), rx[i], [], 200.0, false, 0.5, "ReefRocks")
	# Shipwreck with debris.
	_wreck_site(-70.0, 132.0, 0.55, 17.0, 101, "shipwreck")


func _wreck_site(x: float, d: float, yaw: float, roll_deg: float, seed_v: int, label: String) -> void:
	var z := WorldInfo.get_shore_z(x) + d
	if not _in_bounds(x, z):
		return
	var gy := WorldInfo.get_terrain_height(x, z)
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3(0, 0, 1), deg_to_rad(roll_deg)) * Basis(Vector3(1, 0, 0), deg_to_rad(-4.0))
	_single(MeshLib.shipwreck(seed_v), WM.prop(&"solid"), Transform3D(b, Vector3(x, gy - 2.2, z)), false, label)
	landmarks[label] = Vector3(x, gy, z)
	_debris_field(Vector3(x, gy, z), 26.0, 34)


func _debris_field(center: Vector3, radius: float, count: int) -> void:
	var meshes: Array = [MeshLib.barrel(), MeshLib.amphora(), MeshLib.crate(), MeshLib.anchor()]
	var xs: Array = [[], [], [], []]
	for i in count:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * radius
		var x := center.x + cos(a) * r
		var z := center.z + sin(a) * r
		var p := _ground(x, z)
		var mi := rng.randi() % 3 if rng.randf() > 0.08 else 3
		var tilt := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 1.4 if mi != 3 else 1.2))
		var s := rng.randf_range(0.8, 1.3)
		(xs[mi] as Array).append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * tilt.scaled(Vector3.ONE * s), p - Vector3(0, 0.15, 0)))
	for i in 4:
		_emit(meshes[i], WM.prop(&"solid"), xs[i], [], 120.0, false, -1.0, "Debris")


func _seabed_deep() -> void:
	# Big dark boulders.
	var rock_meshes: Array = [MeshLib.rock(51, 2), MeshLib.rock(52, 2), MeshLib.rock(53, 2)]
	var rx: Array = [[], [], []]
	for i in 220:
		var p := _rand_sea_point(165.0, 360.0)
		if not _in_bounds(p.x, p.z):
			continue
		var s := rng.randf_range(2.5, 9.0)
		(rx[rng.randi() % 3] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3(s, s * rng.randf_range(0.5, 1.4), s), WorldInfo.get_terrain_normal(p.x, p.z), 0.4), p - Vector3(0, s * 0.3, 0)))
	for i in 3:
		_emit(rock_meshes[i], WM.prop(&"solid"), rx[i], [], 220.0, false, 0.5, "DeepRocks")
	# Bioluminescent plants.
	var glow_meshes: Array = [MeshLib.glow_plant(1, Color(0.2, 0.95, 1.0)), MeshLib.glow_plant(2, Color(0.9, 0.3, 1.0)), MeshLib.glow_plant(3, Color(0.4, 1.0, 0.5))]
	var gx: Array = [[], [], []]
	var gn := FastNoiseLite.new()
	gn.seed = 71
	gn.frequency = 0.02
	var placed := 0
	var tries := 6000
	while tries > 0 and placed < 520:
		tries -= 1
		var p := _rand_sea_point(175.0, 380.0)
		if not _in_bounds(p.x, p.z) or gn.get_noise_2d(p.x, p.z) < 0.0:
			continue
		var s := rng.randf_range(0.8, 2.2)
		(gx[rng.randi() % 3] as Array).append(Transform3D(_basis(rng.randf() * TAU, Vector3.ONE * s, WorldInfo.get_terrain_normal(p.x, p.z), 0.5), p - Vector3(0, 0.05, 0)))
		placed += 1
	for i in 3:
		_emit(glow_meshes[i], WM.prop(&"glow"), gx[i], [], 150.0, false, 0.4, "GlowPlants")
	# Plane wreck + second ship.
	var px := 92.0
	var pz := WorldInfo.get_shore_z(px) + 262.0
	if _in_bounds(px, pz):
		var gy := WorldInfo.get_terrain_height(px, pz)
		var b := Basis(Vector3.UP, -0.9) * Basis(Vector3(0, 0, 1), deg_to_rad(-9.0)) * Basis(Vector3(1, 0, 0), deg_to_rad(6.0))
		_single(MeshLib.plane_wreck(), WM.prop(&"solid"), Transform3D(b.scaled(Vector3.ONE * 1.3), Vector3(px, gy - 0.6, pz)), false, "PlaneWreck")
		landmarks["plane_wreck"] = Vector3(px, gy, pz)
		_debris_field(Vector3(px, gy, pz), 18.0, 12)
	_wreck_site(-195.0, 330.0, -1.9, -24.0, 202, "deep_wreck")
