extends RefCounted
## v1.1 research vessel (~20 m): two-deck superstructure with lit lab windows and a
## raked bridge with wings, lattice mast with a ROTATING radar, radome, whip
## antennas and satellite domes, funnel, two lab containers, buoy rack, a stern
## A-frame crane over a bathyscaphe on its cradle, railings, portholes, liferafts
## and the name «АКВАНАВТ». Called from boat_builder.build(); fills `info`:
##   radar        Node3D (spins)            beacon_mat  StandardMaterial3D (alarm)
##   beacon_light OmniLight3D (budgeted)    crew_spots  [{pos, rot, role}]
##   buoy_drops   [Vector3] deck-edge drop points      transducer  Vector3 (keel)
##   lamps        [Light3D]

const BB := preload("res://boats/scripts/boat_builder.gd")
const Kit := preload("res://boats/scripts/mesh_kit.gd")
const FB := preload("res://boats/scripts/fishing_builder.gd")


static func materials(batch: Object, sp: Dictionary, _rng: RandomNumberGenerator, info: Dictionary) -> void:
	var fb: float = sp["freeboard"]
	var hull := BB.hull_material(Color(0.1, 0.24, 0.5), Color(0.96, 0.96, 0.95), fb * 0.86, 0.16, Color(0.5, 0.1, 0.08), false, 0.4)
	hull.set_shader_parameter(&"stripe2_color", Color(0.96, 0.96, 0.95))
	hull.set_shader_parameter(&"stripe2_y", 0.12)
	hull.set_shader_parameter(&"stripe2_h", 0.14)
	var interior := BB.hull_material(Color(0.92, 0.92, 0.9), Color.BLACK, 0.0, 0.0, Color.WHITE, false, 0.6)
	interior.set_shader_parameter(&"waterline_y", -100.0)
	var deck := BB.hull_material(Color(0.36, 0.42, 0.38), Color.BLACK, 0.0, 0.0, Color.WHITE, false, 0.85)
	deck.set_shader_parameter(&"waterline_y", -100.0)
	var m: Dictionary = batch.mats
	m["hull"] = hull
	m["interior"] = interior
	m["deck"] = deck
	m["house"] = BB.std(Color(0.95, 0.95, 0.94), 0.45)
	m["blue"] = BB.std(Color(0.1, 0.24, 0.5), 0.4)
	m["orange"] = BB.std(Color(0.96, 0.45, 0.06), 0.55)
	m["yellow"] = BB.std(Color(0.98, 0.78, 0.1), 0.4)
	m["container_w"] = BB.std(Color(0.88, 0.9, 0.92), 0.5)
	m["container_o"] = BB.std(Color(0.9, 0.38, 0.08), 0.6)
	m["rope"] = BB.std(Color(0.2, 0.2, 0.2), 0.7, 0.4)
	var lab := BB.emissive(Color(0.65, 0.88, 1.0))
	lab.albedo_color = Color(0.1, 0.18, 0.24)
	lab.emission_energy_multiplier = 0.9
	lab.metallic = 0.4
	lab.roughness = 0.08
	m["lab_glass"] = lab
	var beacon := BB.emissive(Color(1.0, 0.55, 0.05))
	beacon.emission_energy_multiplier = 0.25
	m["beacon"] = beacon
	info["beacon_mat"] = beacon
	info["debris_color"] = Color(0.92, 0.93, 0.95)
	info["hit_sound"] = &"metal_hit"
	var dm: Array = info["hull_materials"]
	dm.clear()
	for x in [hull, interior, deck]:
		dm.append(x)


static func build(batch: Object, sp: Dictionary, rng: RandomNumberGenerator, info: Dictionary, boat: Node3D) -> void:
	var L: float = sp["length"]
	var B: float = sp["beam"]
	BB._foredeck(batch, sp, 0.2)
	var deck_y := BB.floor_y(sp, 0.5)
	# ---------------- lower deck house (labs)
	var zs0 := BB.station_z(sp, 0.21)
	var zs1 := BB.station_z(sp, 0.56)
	var lw := B * 0.76
	var lh := 2.5
	var lz := (zs0 + zs1) * 0.5
	var ll := zs1 - zs0
	Kit.rounded_box(batch.st("house"), Transform3D(Basis(), Vector3(0, deck_y + lh * 0.5, lz)), Vector3(lw, lh, ll), 0.06)
	Kit.box(batch.st("blue"), Transform3D(Basis(), Vector3(0, deck_y + lh - 0.08, lz)), Vector3(lw + 0.04, 0.14, ll + 0.04))
	for side in [-1.0, 1.0]:
		for k in 6:
			var wz := zs0 + ll * (0.1 + 0.15 * float(k))
			Kit.box(batch.st("lab_glass"), Transform3D(Basis(), Vector3(side * (lw * 0.5 + 0.012), deck_y + 1.45, wz)), Vector3(0.03, 0.62, 0.78))
		# liferaft canisters on cradles
		for k in 2:
			var rz := zs0 + ll * (0.62 + 0.2 * float(k))
			Kit.cylinder(batch.st("house"), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(side * (lw * 0.5 + 0.32), deck_y + lh + 0.3, rz)), 0.26, 0.85, 12)
			Kit.box(batch.st("orange"), Transform3D(Basis(), Vector3(side * (lw * 0.5 + 0.32), deck_y + lh + 0.3, rz)), Vector3(0.54, 0.56, 0.1))
		Kit.box(batch.st("paint_dark"), Transform3D(Basis(), Vector3(side * (lw * 0.5 + 0.012), deck_y + 1.0, zs1 - 0.7)), Vector3(0.03, 1.95, 0.8))
	# ---------------- bridge (upper deck) with raked windows + wings
	var bz0 := BB.station_z(sp, 0.23)
	var bz1 := BB.station_z(sp, 0.41)
	var bw := B * 0.66
	var bh := 2.15
	var by := deck_y + lh
	var bl := bz1 - bz0
	var bzc := (bz0 + bz1) * 0.5
	var front := [Kit.ring(Vector3(0, by, bzc), bw * 0.5, bl * 0.5, 6.0, 24),
		Kit.ring(Vector3(0, by + bh, bzc + 0.25), bw * 0.48, bl * 0.42, 6.0, 24)]
	Kit.loft(batch.st("house"), front, false, true)
	Kit.loft(batch.st("dark_glass"), [Kit.ring(Vector3(0, by + 1.05, bzc + 0.12), bw * 0.495 + 0.015, bl * 0.465 + 0.015, 6.0, 24),
		Kit.ring(Vector3(0, by + 1.85, bzc + 0.22), bw * 0.484 + 0.015, bl * 0.43 + 0.015, 6.0, 24)], false, false)
	Kit.box(batch.st("blue"), Transform3D(Basis(), Vector3(0, by + bh + 0.06, bzc + 0.25)), Vector3(bw * 1.02, 0.12, bl * 0.9))
	for side in [-1.0, 1.0]:
		Kit.box(batch.st("house"), Transform3D(Basis(), Vector3(side * (bw * 0.5 + (B * 0.5 - bw * 0.5) * 0.5), by + 0.06, bz0 + bl * 0.4)), Vector3(B * 0.5 - bw * 0.5 + 0.2, 0.12, 1.2))
		var rail := PackedVector3Array([Vector3(side * bw * 0.5, by + 1.05, bz0 + bl * 0.4 - 0.6), Vector3(side * (B * 0.5 + 0.05), by + 1.05, bz0 + bl * 0.4 - 0.6),
			Vector3(side * (B * 0.5 + 0.05), by + 1.05, bz0 + bl * 0.4 + 0.6), Vector3(side * bw * 0.5, by + 1.05, bz0 + bl * 0.4 + 0.6)])
		Kit.tube(batch.st("metal"), rail, 0.03, 5)
		for p in rail:
			Kit.rod(batch.st("metal"), Vector3(p.x, by + 0.1, p.z), p, 0.022, 5)
	var roof := by + bh + 0.12
	# ---------------- mast: lattice tripod, radar platform, rotating radar, radome, antennas
	var mz := bzc + 0.5
	var mtop := roof + 3.6
	for k in 3:
		var a := TAU * float(k) / 3.0 + 0.5
		Kit.rod(batch.st("house"), Vector3(cos(a) * 0.55, roof, mz + sin(a) * 0.55), Vector3(cos(a) * 0.12, mtop, mz + sin(a) * 0.12), 0.05, 6)
	for h in [0.33, 0.66]:
		var hy: float = roof + 3.6 * float(h)
		var r: float = lerpf(0.55, 0.12, float(h))
		var ring := Kit.ring(Vector3(0, hy, mz), r, r, 2.0, 3)
		ring.append(ring[0])
		Kit.tube(batch.st("house"), ring, 0.025, 4)
	Kit.box(batch.st("house"), Transform3D(Basis(), Vector3(0, mtop - 1.2, mz - 0.1)), Vector3(1.9, 0.08, 0.6))
	Kit.cylinder(batch.st("metal"), Transform3D(Basis(), Vector3(0, mtop + 0.1, mz)), 0.12, 0.22, 10)
	var radar := Node3D.new()
	radar.name = "Radar"
	radar.position = Vector3(0, mtop + 0.25, mz)
	boat.add_child(radar)
	var rb := Kit.Batch.new()
	rb.mats = {"w": batch.mats["house"], "d": batch.mats["paint_dark"]}
	Kit.rounded_box(rb.st("w"), Transform3D(Basis(), Vector3(0, 0.08, 0)), Vector3(2.4, 0.14, 0.22), 0.3)
	Kit.box(rb.st("d"), Transform3D(Basis(), Vector3(0, 0.08, -0.115)), Vector3(2.2, 0.08, 0.01))
	Kit.cylinder(rb.st("d"), Transform3D(Basis(), Vector3(0, -0.04, 0)), 0.09, 0.12, 8)
	var rmi := MeshInstance3D.new()
	rmi.mesh = rb.commit()
	radar.add_child(rmi)
	info["radar"] = radar
	# radome + satellite domes + whip antennas + GPS mushrooms
	_dome(batch.st("house"), Vector3(0.7, mtop - 1.12, mz - 0.1), 0.32)
	_dome(batch.st("house"), Vector3(bw * 0.36, roof, bzc + 0.9), 0.42)
	_dome(batch.st("house"), Vector3(-bw * 0.36, roof, bzc + 0.9), 0.3)
	for x in [-1.2, -0.5, 1.25]:
		Kit.rod(batch.st("paint_dark"), Vector3(x, roof, bzc - 0.6), Vector3(x * 1.05, roof + 3.2, bzc - 0.7), 0.018, 4)
	for x in [-0.75, 0.75]:
		Kit.rod(batch.st("metal"), Vector3(x, mtop - 1.15, mz - 0.3), Vector3(x, mtop - 0.75, mz - 0.3), 0.015, 4)
		Kit.cylinder(batch.st("house"), Transform3D(Basis(), Vector3(x, mtop - 0.72, mz - 0.3)), 0.08, 0.06, 8)
	Kit.cylinder(batch.st("paint_white"), Transform3D(Basis(), Vector3(0, mtop + 0.55, mz)), 0.05, 0.1, 8)
	# alarm beacon (amber) on the bridge roof front
	var bpos := Vector3(0, roof + 0.18, bzc - 0.7)
	Kit.cylinder(batch.st("beacon"), Transform3D(Basis(), bpos), 0.14, 0.26, 12)
	var bl_light := OmniLight3D.new()
	bl_light.light_color = Color(1.0, 0.55, 0.1)
	bl_light.light_energy = 2.5
	bl_light.omni_range = 11.0
	bl_light.shadow_enabled = false
	bl_light.position = bpos + Vector3(0, 0.3, 0)
	bl_light.set_meta(&"lb_on", false)
	boat.add_child(bl_light)
	info["beacon_light"] = bl_light
	(info["lamps"] as Array).append(bl_light)
	# ---------------- funnel
	var fz := zs1 - 1.5
	var frings := []
	for k in 4:
		var f := float(k) / 3.0
		frings.append(Kit.ring(Vector3(0, by + f * 2.3, fz + f * 0.5), 0.55 - f * 0.08, 0.85 - f * 0.12, 3.0, 16))
	Kit.loft(batch.st("house"), frings, false, false)
	Kit.loft(batch.st("blue"), [Kit.ring(Vector3(0, by + 1.2, fz + 0.26), 0.513, 0.8, 3.0, 16),
		Kit.ring(Vector3(0, by + 1.55, fz + 0.34), 0.504, 0.785, 3.0, 16)], false, false)
	var top_r: PackedVector3Array = Kit.ring(Vector3(0, by + 2.3, fz + 0.5), 0.47, 0.73, 3.0, 16)
	Kit.loft(batch.st("paint_dark"), [top_r, Kit.ring(Vector3(0, by + 2.45, fz + 0.53), 0.47, 0.73, 3.0, 16)], false, true)
	info["smoke_local"] = Vector3(0, by + 2.6, fz + 0.55)
	# ---------------- aft deck: containers, buoy rack, A-frame + bathyscaphe
	var cz := BB.station_z(sp, 0.66)
	_container(batch, "container_o", Vector3(-1.3, deck_y, cz), Vector3(2.1, 2.2, 3.0))
	_container(batch, "container_w", Vector3(1.35, deck_y, cz + 0.3), Vector3(1.9, 2.0, 2.4))
	_container_label(boat, Vector3(1.35 + 0.96, deck_y + 1.25, cz + 0.3), PI * 0.5, "ЛАБОРАТОРИЯ")
	_container_label(boat, Vector3(-1.3 - 1.06, deck_y + 1.3, cz), -PI * 0.5, "ГИДРОЛОГИЯ")
	var rz := BB.station_z(sp, 0.585)
	for k in 3:
		var bp := Vector3(1.0 + float(k) * 0.55, deck_y, rz)
		_buoy_model(batch, bp, 0.5)
	Kit.box(batch.st("metal"), Transform3D(Basis(), Vector3(1.55, deck_y + 0.5, rz)), Vector3(1.8, 0.05, 0.08))
	var az := BB.station_z(sp, 0.965)
	var ag := BB.gunwale_y(sp, 0.965)
	var ax := BB.half_beam(sp, 0.965) - 0.3
	var atop := deck_y + 5.4
	var apz := az - 1.5
	for side in [-1.0, 1.0]:
		Kit.rod(batch.st("orange"), Vector3(side * ax, deck_y, az), Vector3(side * 0.9, atop, apz), 0.14, 8)
		Kit.box(batch.st("metal"), Transform3D(Basis(), Vector3(side * ax, deck_y + 0.12, az)), Vector3(0.5, 0.24, 0.5))
		Kit.rod(batch.st("metal"), Vector3(side * (ax - 0.15), deck_y + 0.2, az - 2.2), Vector3(side * (ax * 0.7 + 0.25), deck_y + 2.8, az - 0.75), 0.07, 6)
	Kit.rod(batch.st("orange"), Vector3(-0.95, atop, apz), Vector3(0.95, atop, apz), 0.14, 8)
	var sheave := Vector3(0, atop - 0.32, apz)
	Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), sheave), 0.26, 0.16, 14)
	# bathyscaphe on its cradle, cable from the sheave
	var bpos2 := Vector3(0, deck_y, apz)
	_bathyscaphe(batch, bpos2)
	Kit.rod(batch.st("rope"), sheave + Vector3(0, -0.1, 0), bpos2 + Vector3(0, 2.25, 0.0), 0.025, 4)
	# railings around the aft deck and the foredeck
	for side in [-1.0, 1.0]:
		var top := PackedVector3Array()
		for i in 13:
			var s := lerpf(0.04, 0.99, float(i) / 12.0)
			var z := BB.station_z(sp, s)
			var x: float = side * (BB.half_beam(sp, s) - 0.06)
			var g := BB.gunwale_y(sp, s)
			top.append(Vector3(x, g + 0.55, z))
			Kit.rod(batch.st("metal"), Vector3(x, g, z), Vector3(x, g + 0.55, z), 0.02, 4)
		Kit.tube(batch.st("metal"), top, 0.028, 5)
	# portholes along the hull
	var fbd: float = sp["freeboard"]
	for side in [-1.0, 1.0]:
		for k in 7:
			var s := 0.2 + 0.09 * float(k)
			var pz := BB.station_z(sp, s)
			var px: float = side * (BB.half_beam(sp, s) + 0.01)
			Kit.cylinder(batch.st("dark_glass"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(px, fbd * 0.52, pz)), 0.15, 0.04, 10)
	_names(boat, sp)
	# anchor + bow light
	Kit.cylinder(batch.st("paint_white"), Transform3D(Basis(), Vector3(0, BB.gunwale_y(sp, 0.02) + 0.6, BB.station_z(sp, 0.03))), 0.06, 0.18, 8)
	# crew spots: two scientists on the aft deck railings, one on a bridge wing
	var spots: Array = []
	var sz := BB.station_z(sp, 0.78)
	var sx := BB.half_beam(sp, 0.78) - 0.55
	spots.append({"pos": Vector3(sx, deck_y, sz), "rot": -PI * 0.5, "role": &"photo"})
	spots.append({"pos": Vector3(-sx, deck_y, sz - 0.8), "rot": PI * 0.5, "role": &"photo"})
	spots.append({"pos": Vector3(B * 0.5 - 0.35, by + 0.12, bz0 + bl * 0.4), "rot": -PI * 0.5, "role": &"watch"})
	info["crew_spots"] = spots
	info["buoy_drops"] = [Vector3(BB.half_beam(sp, 0.6) + 0.2, deck_y + 0.8, rz), Vector3(-BB.half_beam(sp, 0.6) - 0.2, deck_y + 0.8, rz)]
	info["transducer"] = Vector3(0, -float(sp["draft"]) - 0.1, BB.station_z(sp, 0.35))
	info["deck_y"] = deck_y


static func _dome(st: SurfaceTool, base: Vector3, r: float) -> void:
	Kit.cylinder(st, Transform3D(Basis(), base + Vector3(0, r * 0.35, 0)), r * 0.25, r * 0.7, 8)
	FB._sphere(st, base + Vector3(0, r * 0.7 + r, 0), r, 14)


static func _container(batch: Object, mat: String, base: Vector3, size: Vector3) -> void:
	var c := base + Vector3(0, size.y * 0.5, 0)
	Kit.box(batch.st(mat), Transform3D(Basis(), c), size)
	# corrugation ribs + corner posts + door
	var n := int(size.z / 0.32)
	for k in n:
		var z := c.z - size.z * 0.5 + (float(k) + 0.5) * size.z / float(n)
		for side in [-1.0, 1.0]:
			Kit.box(batch.st(mat), Transform3D(Basis(), Vector3(c.x + side * size.x * 0.5, c.y, z)), Vector3(0.05, size.y * 0.9, 0.12))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Kit.box(batch.st("paint_dark"), Transform3D(Basis(), c + Vector3(sx * size.x * 0.49, 0, sz * size.z * 0.49)), Vector3(0.1, size.y + 0.02, 0.1))
	Kit.box(batch.st("paint_dark"), Transform3D(Basis(), c + Vector3(0, -0.1, size.z * 0.5 + 0.01)), Vector3(size.x * 0.8, size.y * 0.8, 0.03))
	Kit.rod(batch.st("metal"), c + Vector3(-0.2, -size.y * 0.45, size.z * 0.5 + 0.05), c + Vector3(-0.2, size.y * 0.3, size.z * 0.5 + 0.05), 0.02, 4)
	Kit.rod(batch.st("metal"), c + Vector3(0.2, -size.y * 0.45, size.z * 0.5 + 0.05), c + Vector3(0.2, size.y * 0.3, size.z * 0.5 + 0.05), 0.02, 4)
	Kit.box(batch.st("lab_glass"), Transform3D(Basis(), c + Vector3(0, 0.35, -size.z * 0.5 - 0.01)), Vector3(size.x * 0.4, 0.4, 0.03))


static func _container_label(boat: Node3D, pos: Vector3, rot_y: float, txt: String) -> void:
	var lbl := Label3D.new()
	lbl.text = txt
	lbl.font_size = 40
	lbl.pixel_size = 0.004
	lbl.outline_size = 4
	lbl.modulate = Color(0.08, 0.15, 0.35) if rot_y > 0.0 else Color(0.97, 0.97, 0.95)
	lbl.outline_modulate = Color(1, 1, 1, 0.0)
	lbl.double_sided = false
	lbl.position = pos
	lbl.rotation = Vector3(0, rot_y, 0)
	boat.add_child(lbl)


## Deck model of a research buoy (the dropped ones are research_buoy.gd nodes).
static func _buoy_model(batch: Object, base: Vector3, s: float) -> void:
	Kit.cylinder(batch.st("yellow"), Transform3D(Basis(), base + Vector3(0, 0.35 * s / 0.5, 0)), 0.32 * s / 0.5, 0.7 * s / 0.5, 12)
	Kit.cylinder(batch.st("paint_dark"), Transform3D(Basis(), base + Vector3(0, 0.55 * s / 0.5, 0)), 0.325 * s / 0.5, 0.08, 12)
	Kit.rod(batch.st("metal"), base + Vector3(0, 0.7 * s / 0.5, 0), base + Vector3(0, 1.5 * s / 0.5, 0), 0.025, 4)
	Kit.cylinder(batch.st("beacon"), Transform3D(Basis(), base + Vector3(0, 1.55 * s / 0.5, 0)), 0.05, 0.1, 6)


static func _bathyscaphe(batch: Object, base: Vector3) -> void:
	# cradle
	for z in [-0.9, 0.9]:
		Kit.box(batch.st("blue"), Transform3D(Basis(), base + Vector3(0, 0.2, z)), Vector3(1.6, 0.4, 0.25))
	var c := base + Vector3(0, 1.3, 0)
	# yellow hull: lofted capsule along z (bow towards -z)
	var rings := []
	var prof := [[-1.75, 0.2, 0.2], [-1.6, 0.55, 0.6], [-1.2, 0.8, 0.85], [0.0, 0.85, 0.9], [1.0, 0.75, 0.8], [1.6, 0.45, 0.5], [1.8, 0.15, 0.18]]
	for p in prof:
		rings.append(Kit.ring_axis(c + Vector3(0, 0, float(p[0])), Vector3(0, 0, -1), Vector3.RIGHT, float(p[1]), float(p[2]), 2.4, 18))
	Kit.loft(batch.st("yellow"), rings, true, true)
	# viewport dome + side portholes
	FB._sphere(batch.st("dark_glass"), c + Vector3(0, -0.12, -1.55), 0.42, 14)
	for side in [-1.0, 1.0]:
		Kit.cylinder(batch.st("dark_glass"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), c + Vector3(side * 0.83, 0.15, -0.5)), 0.17, 0.06, 12)
		Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), c + Vector3(side * 0.81, 0.15, -0.5)), 0.21, 0.04, 12)
		# skids, thruster pods with props
		Kit.tube(batch.st("metal"), PackedVector3Array([c + Vector3(side * 0.55, -1.0, -1.3), c + Vector3(side * 0.6, -1.08, -0.9),
			c + Vector3(side * 0.6, -1.08, 1.1), c + Vector3(side * 0.55, -0.98, 1.4)]), 0.05, 6)
		Kit.rod(batch.st("metal"), c + Vector3(side * 0.5, -0.7, -0.6), c + Vector3(side * 0.6, -1.06, -0.6), 0.04, 5)
		Kit.rod(batch.st("metal"), c + Vector3(side * 0.5, -0.7, 0.8), c + Vector3(side * 0.6, -1.06, 0.8), 0.04, 5)
		Kit.cylinder(batch.st("paint_dark"), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), c + Vector3(side * 0.95, -0.25, 1.25)), 0.16, 0.5, 12)
		Kit.box(batch.st("metal"), Transform3D(Basis(Vector3.FORWARD, 0.6), c + Vector3(side * 0.95, -0.25, 1.52)), Vector3(0.26, 0.05, 0.02))
		# lamps on the light bar
		Kit.cylinder(batch.st("paint_white"), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), c + Vector3(side * 0.45, 0.62, -1.25)), 0.08, 0.14, 10)
	Kit.rod(batch.st("metal"), c + Vector3(-0.55, 0.62, -1.2), c + Vector3(0.55, 0.62, -1.2), 0.03, 5)
	# conning tower + lifting eye, white top fairing stripe
	Kit.rounded_box(batch.st("house"), Transform3D(Basis(), c + Vector3(0, 0.95, 0.2)), Vector3(0.55, 0.45, 1.0), 0.3)
	Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), c + Vector3(0, 1.28, 0.1)), 0.12, 0.05, 10)
	# manipulator arm
	Kit.tube(batch.st("metal"), PackedVector3Array([c + Vector3(0.3, -0.5, -1.35), c + Vector3(0.38, -0.65, -1.75), c + Vector3(0.3, -0.9, -1.95)]), 0.04, 5)
	Kit.box(batch.st("paint_dark"), Transform3D(Basis(), c + Vector3(0.3, -0.98, -1.98)), Vector3(0.1, 0.12, 0.06))


static func _names(boat: Node3D, sp: Dictionary) -> void:
	var font: Font = load(BB.TITLE_FONT_PATH) as Font if ResourceLoader.exists(BB.TITLE_FONT_PATH) else null
	for side in [-1.0, 1.0]:
		var s := 0.16
		var lbl := Label3D.new()
		lbl.text = "НИС «АКВАНАВТ»"
		if font:
			lbl.font = font
		lbl.font_size = 80
		lbl.pixel_size = 0.009
		lbl.outline_size = 8
		lbl.modulate = Color(0.97, 0.97, 0.96)
		lbl.outline_modulate = Color(0.03, 0.08, 0.2)
		lbl.shaded = true
		lbl.double_sided = false
		var b := BB.half_beam(sp, s)
		lbl.position = Vector3(side * (b + 0.05), float(sp["freeboard"]) * 0.58 + BB.gunwale_y(sp, s) * 0.12, BB.station_z(sp, s) + 0.6)
		lbl.rotation = Vector3(0, side * PI * 0.5 + side * 0.16, 0)
		boat.add_child(lbl)
	var stern := Label3D.new()
	stern.text = "АКВАНАВТ\nМУРМАНСК"
	if font:
		stern.font = font
	stern.font_size = 56
	stern.pixel_size = 0.007
	stern.outline_size = 6
	stern.modulate = Color(0.97, 0.97, 0.96)
	stern.outline_modulate = Color(0.03, 0.08, 0.2)
	stern.shaded = true
	stern.position = Vector3(0, float(sp["freeboard"]) * 0.55, BB.station_z(sp, 1.0) + 0.03)
	boat.add_child(stern)
