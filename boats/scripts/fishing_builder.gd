extends RefCounted
## v1.1 fishing vessel (small trawler, ~9 m): wheelhouse with mast + lamps, two
## outrigger booms with stays and lines, deck winch with cable to a stern gantry,
## rod holders with rods, fish crates, net floats / buoys, a lifebuoy, exhaust
## stack and a name on the bow. Called from boat_builder.build(); fills `info`:
##   crew_spots  [{pos, rot, role}]  role = &"fish" | &"skipper"
##   net_local   Vector3  centre of the hanging net (behind the stern, under water)
##   net_mouth   Vector3  top of the net (cables from the gantry pulley end here)
##   motor_spot  Vector3  where the skipper cranks the engine
##   lamps       [Light3D]  (budgeted by FX.register_local_light)

const BB := preload("res://boats/scripts/boat_builder.gd")
const Kit := preload("res://boats/scripts/mesh_kit.gd")
const NAMES := ["«УДАЧА»", "«СЕВЕРЯНКА»", "«ЧАЙКА-2»", "«БУРЕВЕСТНИК»", "«ЗАРЯ»", "«ЯШМА»"]


static func materials(batch: Object, sp: Dictionary, rng: RandomNumberGenerator, info: Dictionary) -> void:
	var fb: float = sp["freeboard"]
	var schemes := [
		[Color(0.62, 0.1, 0.08), Color(0.95, 0.95, 0.92)],
		[Color(0.1, 0.25, 0.45), Color(0.95, 0.95, 0.92)],
		[Color(0.12, 0.38, 0.3), Color(0.98, 0.85, 0.2)],
		[Color(0.2, 0.2, 0.22), Color(0.95, 0.5, 0.08)],
	]
	var sc: Array = schemes[rng.randi() % schemes.size()]
	var hull := BB.hull_material(sc[0] as Color, sc[1] as Color, fb * 0.82, 0.12, Color(0.45, 0.12, 0.08), false, 0.55)
	hull.set_shader_parameter(&"grime", 0.75)
	var interior := BB.hull_material(Color(0.78, 0.78, 0.74), Color.BLACK, 0.0, 0.0, Color.WHITE, false, 0.8)
	interior.set_shader_parameter(&"waterline_y", -100.0)
	var deck := BB.hull_material(Color(0.42, 0.36, 0.3), Color.BLACK, 0.0, 0.0, Color.WHITE, true, 0.85)
	deck.set_shader_parameter(&"waterline_y", -100.0)
	deck.set_shader_parameter(&"plank_h", 0.12)
	var m: Dictionary = batch.mats
	m["hull"] = hull
	m["interior"] = interior
	m["deck"] = deck
	m["house"] = BB.std(Color(0.94, 0.94, 0.9), 0.55)
	m["house_trim"] = BB.std(sc[0] as Color, 0.5)
	m["boom"] = BB.std(Color(0.95, 0.72, 0.1), 0.45, 0.2)
	m["crate_blue"] = BB.std(Color(0.1, 0.35, 0.7), 0.6)
	m["crate_orange"] = BB.std(Color(0.95, 0.45, 0.08), 0.6)
	m["fish"] = BB.std(Color(0.72, 0.76, 0.8), 0.25, 0.6)
	m["float"] = BB.std(Color(0.98, 0.42, 0.05), 0.5)
	m["rope"] = BB.std(Color(0.28, 0.24, 0.17), 0.95)
	m["lamp"] = BB.emissive(Color(1.0, 0.95, 0.75))
	(m["lamp"] as StandardMaterial3D).emission_energy_multiplier = 2.5
	info["debris_color"] = sc[0]
	info["hit_sound"] = &"wood_crack"
	var dm: Array = info["hull_materials"]
	dm.clear()
	for x in [hull, interior, deck]:
		dm.append(x)


static func build(batch: Object, sp: Dictionary, rng: RandomNumberGenerator, info: Dictionary, boat: Node3D) -> void:
	var L: float = sp["length"]
	var B: float = sp["beam"]
	BB._foredeck(batch, sp, 0.26)
	# ---------------- wheelhouse
	var s0 := 0.27
	var s1 := 0.47
	var z0 := BB.station_z(sp, s0)
	var z1 := BB.station_z(sp, s1)
	var hz := (z0 + z1) * 0.5
	var fy := BB.floor_y(sp, 0.37)
	var hw := B * 0.62
	var hh := 2.05
	var hl := z1 - z0
	Kit.rounded_box(batch.st("house"), Transform3D(Basis(), Vector3(0, fy + hh * 0.5, hz)), Vector3(hw, hh, hl), 0.08)
	Kit.box(batch.st("house_trim"), Transform3D(Basis(), Vector3(0, fy + 0.28, hz)), Vector3(hw + 0.02, 0.1, hl + 0.02))
	# windows: raked front, sides, small aft
	var wy := fy + hh * 0.72
	Kit.box(batch.st("dark_glass"), Transform3D(Basis(Vector3.RIGHT, 0.18), Vector3(0, wy, z0 - 0.015)), Vector3(hw * 0.86, 0.55, 0.03))
	for side in [-1.0, 1.0]:
		for k in 2:
			Kit.box(batch.st("dark_glass"), Transform3D(Basis(), Vector3(side * (hw * 0.5 + 0.012), wy, z0 + hl * (0.28 + 0.42 * float(k)))), Vector3(0.03, 0.5, hl * 0.32))
	Kit.box(batch.st("paint_dark"), Transform3D(Basis(), Vector3(hw * 0.2, fy + 0.95, z1 + 0.012)), Vector3(0.62, 1.7, 0.03))
	# roof with overhang + visor
	var roof_y := fy + hh
	Kit.box(batch.st("house_trim"), Transform3D(Basis(), Vector3(0, roof_y + 0.05, hz - 0.08)), Vector3(hw + 0.24, 0.1, hl + 0.4))
	# mast with crosstree, masthead lamp, horn and a small radar dome
	var mz := hz + 0.15
	var mast_top := roof_y + 3.0
	Kit.rod(batch.st("metal"), Vector3(0, roof_y, mz), Vector3(0, mast_top, mz), 0.06, 8)
	Kit.rod(batch.st("metal"), Vector3(-0.55, roof_y + 2.1, mz), Vector3(0.55, roof_y + 2.1, mz), 0.03, 6)
	Kit.cylinder(batch.st("lamp"), Transform3D(Basis(), Vector3(0, mast_top + 0.1, mz)), 0.07, 0.16, 10)
	for side in [-1.0, 1.0]:
		var lamp_col := Color(0.1, 1.0, 0.3) if side > 0.0 else Color(1.0, 0.15, 0.1)
		var lm := BB.emissive(lamp_col)
		lm.emission_energy_multiplier = 2.2
		batch.mats["nav_%d" % int(side)] = lm
		Kit.box(batch.st("nav_%d" % int(side)), Transform3D(Basis(), Vector3(side * (hw * 0.5 + 0.1), roof_y - 0.25, z0 + 0.25)), Vector3(0.08, 0.12, 0.16))
	Kit.cylinder(batch.st("paint_white"), Transform3D(Basis(), Vector3(0.45, roof_y + 0.28, hz - 0.3)), 0.24, 0.32, 12)
	Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.5, roof_y + 0.25, hz - 0.45)), 0.05, 0.3, 8)
	# exhaust stack (smoke origin)
	var ex := Vector3(-hw * 0.32, roof_y, z1 - 0.25)
	Kit.cylinder(batch.st("paint_dark"), Transform3D(Basis(), ex + Vector3(0, 0.6, 0)), 0.11, 1.2, 10)
	Kit.cylinder(batch.st("house_trim"), Transform3D(Basis(), ex + Vector3(0, 1.0, 0)), 0.115, 0.12, 10)
	info["smoke_local"] = ex + Vector3(0, 1.3, 0)
	# lifebuoy on the aft wall
	_lifebuoy(boat, Vector3(-hw * 0.22, fy + 1.15, z1 + 0.07), Basis())
	# ---------------- outrigger booms (raised), stays and lines into the water
	for side in [-1.0, 1.0]:
		var base := Vector3(side * 0.12, roof_y + 1.2, mz)
		var tip := Vector3(side * (B * 0.5 + 3.0), roof_y + 2.6, mz + 0.6)
		Kit.rod(batch.st("boom"), base, tip, 0.06, 8)
		Kit.rod(batch.st("rope"), Vector3(0, mast_top - 0.1, mz), tip, 0.012, 4)
		Kit.rod(batch.st("rope"), Vector3(side * hw * 0.45, fy + 0.2, z1 + 0.3), tip, 0.012, 4)
		Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), tip + Vector3(0, -0.12, 0)), 0.08, 0.06, 10)
		Kit.rod(batch.st("rope"), tip + Vector3(0, -0.12, 0), Vector3(tip.x + side * 0.3, -1.4, tip.z + 1.0), 0.01, 4)
		# small stabiliser "bird" hanging at the end of the line
		Kit.box(batch.st("paint_dark"), Transform3D(Basis(Vector3.FORWARD, side * 0.3), Vector3(tip.x + side * 0.3, -1.45, tip.z + 1.0)), Vector3(0.45, 0.04, 0.3))
	# ---------------- winch + cable to the stern gantry
	var wz := BB.station_z(sp, 0.56)
	var wfy := BB.floor_y(sp, 0.56)
	Kit.box(batch.st("paint_dark"), Transform3D(Basis(), Vector3(0, wfy + 0.12, wz)), Vector3(1.5, 0.24, 0.7))
	for x in [-0.62, 0.62]:
		Kit.box(batch.st("house_trim"), Transform3D(Basis(), Vector3(x, wfy + 0.5, wz)), Vector3(0.1, 0.62, 0.55))
	var drum := Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, wfy + 0.58, wz))
	Kit.cylinder(batch.st("rope"), drum, 0.24, 1.05, 16)
	for x in [-0.53, 0.53]:
		Kit.cylinder(batch.st("house_trim"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(x, wfy + 0.58, wz)), 0.34, 0.05, 16)
	Kit.box(batch.st("house_trim"), Transform3D(Basis(), Vector3(0.95, wfy + 0.35, wz)), Vector3(0.4, 0.4, 0.45))
	info["motor_spot"] = Vector3(0.55, wfy, wz + 0.75)
	# engine hatch with a starter crank
	Kit.box(batch.st("interior"), Transform3D(Basis(), Vector3(0.55, wfy + 0.08, wz + 1.1)), Vector3(0.9, 0.16, 0.7))
	Kit.rod(batch.st("metal"), Vector3(0.55, wfy + 0.18, wz + 0.8), Vector3(0.55, wfy + 0.5, wz + 0.72), 0.02, 5)
	# stern gantry
	var gz := BB.station_z(sp, 0.97)
	var gg := BB.gunwale_y(sp, 0.97)
	var gfy := BB.floor_y(sp, 0.97)
	var gtop := gg + 2.4
	var gx := BB.half_beam(sp, 0.97) - 0.25
	for side in [-1.0, 1.0]:
		Kit.rod(batch.st("boom"), Vector3(side * gx, gfy, gz - 0.2), Vector3(side * gx * 0.85, gtop, gz + 0.35), 0.07, 8)
	Kit.rod(batch.st("boom"), Vector3(-gx * 0.85, gtop, gz + 0.35), Vector3(gx * 0.85, gtop, gz + 0.35), 0.07, 8)
	var pulley := Vector3(0, gtop - 0.15, gz + 0.45)
	Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), pulley), 0.16, 0.1, 12)
	Kit.rod(batch.st("rope"), Vector3(0, wfy + 0.82, wz), pulley + Vector3(0, 0.12, 0), 0.02, 4)
	# net hangs behind the stern; the mouth sits at the surface
	var zt := BB.station_z(sp, 1.0)
	var mouth := Vector3(0, 0.05, zt + 1.6)
	info["net_mouth"] = mouth
	info["net_local"] = mouth + Vector3(0, -1.6, 0.9)
	for side in [-1.0, 1.0]:
		Kit.rod(batch.st("rope"), pulley, mouth + Vector3(side * 1.0, 0.05, 0), 0.016, 4)
		# net floats on the head rope
	for i in 7:
		var u := float(i) / 6.0 * 2.0 - 1.0
		_sphere(batch.st("float"), mouth + Vector3(u * 1.15, 0.06, sin(u * 1.2) * 0.1), 0.1, 8)
	# ---------------- deck clutter: crates, buoys, rods in holders
	var cz := BB.station_z(sp, 0.74)
	var cfy := BB.floor_y(sp, 0.74)
	var crate_mats := ["crate_blue", "crate_orange"]
	for k in 5:
		var cx := -0.9 + float(k % 3) * 0.62
		var cy := cfy + 0.16 + floorf(float(k) / 3.0) * 0.32
		var mat: String = crate_mats[rng.randi() % 2]
		var cp := Vector3(cx, cy, cz + (0.0 if k < 3 else 0.1))
		Kit.box(batch.st(mat), Transform3D(Basis(Vector3.UP, rng.randf_range(-0.08, 0.08)), cp), Vector3(0.58, 0.3, 0.42))
		if k >= 3 or rng.randf() < 0.5:
			Kit.box(batch.st("fish"), Transform3D(Basis(), cp + Vector3(0, 0.13, 0)), Vector3(0.5, 0.04, 0.34))
	for k in 3:
		var bp := Vector3(0.85 + float(k) * 0.05, cfy + 0.22, cz - 0.35 + float(k) * 0.42)
		_sphere(batch.st("float"), bp, 0.22, 10)
		Kit.rod(batch.st("rope"), bp + Vector3(0, 0.2, 0), bp + Vector3(0, 0.34, 0), 0.02, 4)
	# hanging fenders / buoys on the sides
	for side in [-1.0, 1.0]:
		for s in [0.45, 0.68]:
			var fz := BB.station_z(sp, s)
			var fx: float = side * (BB.half_beam(sp, s) + 0.12)
			_sphere(batch.st("float"), Vector3(fx, BB.gunwale_y(sp, s) - 0.45, fz), 0.16, 8)
			Kit.rod(batch.st("rope"), Vector3(fx * 0.97, BB.gunwale_y(sp, s), fz), Vector3(fx, BB.gunwale_y(sp, s) - 0.3, fz), 0.01, 4)
	for side in [-1.0, 1.0]:
		for s in [0.6, 0.86]:
			var rz := BB.station_z(sp, s)
			var rx: float = side * (BB.half_beam(sp, s) - 0.06)
			var rg := BB.gunwale_y(sp, s)
			Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.FORWARD, side * 0.5), Vector3(rx, rg - 0.05, rz)), 0.03, 0.3, 6)
			Kit.tube(batch.st("paint_dark"), PackedVector3Array([Vector3(rx, rg - 0.15, rz), Vector3(rx + side * 0.9, rg + 1.3, rz + 0.1),
				Vector3(rx + side * 1.6, rg + 2.3, rz + 0.3)]), 0.012, 4)
	# bow name boards
	_names(boat, sp, rng)
	# crew spots: two fishermen at the sides of the aft deck, one at the stern, skipper aft of the house
	var spots: Array = []
	var dz := BB.station_z(sp, 0.66)
	var dfy := BB.floor_y(sp, 0.66)
	var dx := BB.half_beam(sp, 0.66) - 0.42
	spots.append({"pos": Vector3(dx, dfy, dz), "rot": -PI * 0.5, "role": &"fish"})
	spots.append({"pos": Vector3(-dx, dfy, dz + 0.9), "rot": PI * 0.5, "role": &"fish"})
	spots.append({"pos": Vector3(-0.7, BB.floor_y(sp, 0.9), BB.station_z(sp, 0.9)), "rot": PI * 0.85, "role": &"fish"})
	spots.append({"pos": Vector3(-0.35, BB.floor_y(sp, 0.5), z1 + 0.45), "rot": 0.0, "role": &"skipper"})
	info["crew_spots"] = spots
	# masthead work lamp (budgeted local light)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.9, 0.7)
	lamp.light_energy = 0.9
	lamp.omni_range = 7.0
	lamp.shadow_enabled = false
	lamp.position = Vector3(0, roof_y + 2.0, mz + 0.6)
	boat.add_child(lamp)
	(info["lamps"] as Array).append(lamp)


static func _sphere(st: SurfaceTool, c: Vector3, r: float, segs: int = 10) -> void:
	var rings := []
	var n := maxi(int(float(segs) * 0.5), 3)
	for i in range(1, n):
		var a := -PI * 0.5 + PI * float(i) / float(n)
		rings.append(Kit.ring(c + Vector3(0, sin(a) * r, 0), cos(a) * r, cos(a) * r, 2.0, segs))
	Kit.loft(st, rings, true, true)


static func _lifebuoy(boat: Node3D, pos: Vector3, basis: Basis) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.2
	tm.outer_radius = 0.32
	tm.rings = 20
	tm.ring_segments = 8
	var mat := StandardMaterial3D.new()
	var tex := GradientTexture1D.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0])
	var red := Color(0.95, 0.3, 0.05)
	var white := Color(0.96, 0.96, 0.94)
	g.colors = PackedColorArray([red, red, white, white, red, red, white, white])
	tex.gradient = g
	tex.width = 32
	mat.albedo_texture = tex
	mat.roughness = 0.6
	tm.material = mat
	mi.mesh = tm
	mi.transform = Transform3D(basis * Basis(Vector3.RIGHT, PI * 0.5), pos)
	boat.add_child(mi)


static func _names(boat: Node3D, sp: Dictionary, rng: RandomNumberGenerator) -> void:
	var font: Font = load(BB.TITLE_FONT_PATH) as Font if ResourceLoader.exists(BB.TITLE_FONT_PATH) else null
	var name_txt: String = NAMES[rng.randi() % NAMES.size()]
	var reg := "МК-%04d" % rng.randi_range(100, 9999)
	for side in [-1.0, 1.0]:
		var s := 0.14
		var lbl := Label3D.new()
		lbl.text = name_txt + "\n" + reg
		if font:
			lbl.font = font
		lbl.font_size = 56
		lbl.pixel_size = 0.0045
		lbl.outline_size = 6
		lbl.modulate = Color(0.97, 0.97, 0.95)
		lbl.outline_modulate = Color(0.05, 0.05, 0.06)
		lbl.shaded = true
		lbl.double_sided = false
		var b := BB.half_beam(sp, s)
		lbl.position = Vector3(side * (b + 0.04), BB.gunwale_y(sp, s) * 0.62, BB.station_z(sp, s))
		lbl.rotation = Vector3(0, side * PI * 0.5 + side * 0.28, 0)
		boat.add_child(lbl)
