extends RefCounted
## Procedural boats (module 4): hulls lofted from cross-sections (hard chines or
## round bilge), inner hull, gunwale caps, decks, cockpit floors, transom,
## rubrails, seats, consoles, windshields, cabins, railings, outboard motors with
## spinning props and the police T-top light bar.
##
## Local frame: bow towards -Z, origin on the design waterline at mid-length.
## build() adds the visual nodes to `boat` and returns an info Dictionary
## (seats, officer spots, motors, buoyancy probes, collision points, …).

const Kit := preload("res://boats/scripts/mesh_kit.gd")
const HULL_SHADER := preload("res://boats/shaders/boat_hull.gdshader")
const TITLE_FONT_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const STATIONS := 26

const SPECS := {
	&"rowboat": {
		"length": 4.4, "beam": 1.7, "draft": 0.24, "freeboard": 0.5, "bow_rise": 0.3,
		"deadrise": 0.18, "bow_fullness": 0.62, "stern_taper": 0.22, "round_bilge": true,
		"cockpit_depth": 0.42, "mass": 340.0, "hp": 70.0, "max_speed": 3.8, "turn": 1.1,
		"fwd_drag": 0.45, "score": 120, "wood": true,
	},
	&"speedboat": {
		"length": 6.6, "beam": 2.35, "draft": 0.34, "freeboard": 0.78, "bow_rise": 0.3,
		"deadrise": 0.42, "bow_fullness": 0.72, "stern_taper": 0.06, "round_bilge": false,
		"cockpit_depth": 0.62, "mass": 950.0, "hp": 120.0, "max_speed": 10.5, "turn": 1.0,
		"fwd_drag": 0.35, "score": 220, "wood": false,
	},
	&"yacht": {
		"length": 9.6, "beam": 3.1, "draft": 0.52, "freeboard": 1.05, "bow_rise": 0.42,
		"deadrise": 0.36, "bow_fullness": 0.7, "stern_taper": 0.05, "round_bilge": false,
		"cockpit_depth": 0.7, "mass": 2800.0, "hp": 230.0, "max_speed": 5.8, "turn": 0.7,
		"fwd_drag": 0.4, "score": 360, "wood": false,
	},
	&"police": {
		"length": 7.6, "beam": 2.6, "draft": 0.4, "freeboard": 0.88, "bow_rise": 0.32,
		"deadrise": 0.45, "bow_fullness": 0.75, "stern_taper": 0.05, "round_bilge": false,
		"cockpit_depth": 0.68, "mass": 1400.0, "hp": 170.0, "max_speed": 12.5, "turn": 1.15,
		"fwd_drag": 0.33, "score": 450, "wood": false,
	},
	# v1.1
	&"fishing": {
		"length": 9.0, "beam": 3.2, "draft": 0.7, "freeboard": 1.15, "bow_rise": 0.6,
		"deadrise": 0.32, "bow_fullness": 0.66, "stern_taper": 0.14, "round_bilge": true,
		"cockpit_depth": 0.8, "mass": 7500.0, "hp": 260.0, "max_speed": 6.2, "turn": 0.7,
		"fwd_drag": 0.42, "score": 320, "wood": false,
	},
	&"research": {
		"length": 20.0, "beam": 5.8, "draft": 1.5, "freeboard": 2.1, "bow_rise": 0.9,
		"deadrise": 0.32, "bow_fullness": 0.78, "stern_taper": 0.05, "round_bilge": false,
		"cockpit_depth": 0.95, "mass": 120000.0, "hp": 950.0, "max_speed": 4.6, "turn": 0.45,
		"fwd_drag": 0.5, "score": 1200, "wood": false,
	},
}

const FISHING_BUILDER := "res://boats/scripts/fishing_builder.gd"
const RESEARCH_BUILDER := "res://boats/scripts/research_builder.gd"

const SPEED_STRIPES := [
	Color(0.78, 0.08, 0.1), Color(0.06, 0.16, 0.42), Color(0.0, 0.48, 0.55),
	Color(0.95, 0.45, 0.05), Color(0.08, 0.08, 0.09), Color(0.2, 0.55, 0.2),
]


# =================================================================== hull math

static func half_beam(sp: Dictionary, s: float) -> float:
	var hb: float = float(sp["beam"]) * 0.5
	var b: float
	if s < 0.55:
		b = hb * pow(sin(clampf(s / 0.55, 0.0, 1.0) * PI * 0.5), float(sp["bow_fullness"]))
	else:
		b = hb * (1.0 - float(sp["stern_taper"]) * (s - 0.55) / 0.45)
	return maxf(b, 0.004)


static func gunwale_y(sp: Dictionary, s: float) -> float:
	return float(sp["freeboard"]) + float(sp["bow_rise"]) * pow(1.0 - s, 2.0)


static func keel_y(sp: Dictionary, s: float) -> float:
	var g := gunwale_y(sp, s)
	var d: float = sp["draft"]
	return -d + (g * 0.6 + d) * pow(maxf(0.0, 1.0 - s / 0.3), 2.2)


static func station_z(sp: Dictionary, s: float) -> float:
	return -float(sp["length"]) * 0.5 + s * float(sp["length"])


static func floor_y(sp: Dictionary, s: float) -> float:
	return maxf(keel_y(sp, s) + 0.1 + float(sp["draft"]) * 0.15, gunwale_y(sp, s) - float(sp["cockpit_depth"]))


## One side (x >= 0) of the cross-section: [bottom, topsides] for chined hulls,
## [single] for round-bilge hulls. Points go from the keel up to the gunwale.
static func section(sp: Dictionary, s: float) -> Array:
	var b := half_beam(sp, s)
	var g := gunwale_y(sp, s)
	var k := keel_y(sp, s)
	if sp.get("round_bilge", false):
		var pts := PackedVector2Array()
		for i in 7:
			var ang := float(i) / 6.0 * PI * 0.5
			pts.append(Vector2(b * pow(sin(ang), 0.55), k + (g - k) * pow(1.0 - cos(ang), 0.9)))
		return [pts]
	var dead: float = float(sp["deadrise"]) * b
	var cx := b * 0.86
	var cy := minf(k + dead, g - 0.06)
	var bottom := PackedVector2Array([Vector2(0.0, k), Vector2(cx * 0.5, k + dead * 0.44), Vector2(cx, cy)])
	var top := PackedVector2Array([Vector2(cx, cy), Vector2(b * 0.985, lerpf(cy, g, 0.42)), Vector2(b, g)])
	return [bottom, top]


static func merged_section(sp: Dictionary, s: float) -> PackedVector2Array:
	var sec := section(sp, s)
	var out := PackedVector2Array(sec[0])
	if sec.size() > 1:
		var top: PackedVector2Array = sec[1]
		for i in range(1, top.size()):
			out.append(top[i])
	return out


static func x_at_y(pts: PackedVector2Array, y: float) -> float:
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		if (y >= a.y and y <= b.y) or (y <= a.y and y >= b.y):
			var t := 0.0 if absf(b.y - a.y) < 0.00001 else (y - a.y) / (b.y - a.y)
			return lerpf(a.x, b.x, t)
	return pts[pts.size() - 1].x if y > pts[pts.size() - 1].y else pts[0].x


static func stations() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in STATIONS:
		var u := float(i) / float(STATIONS - 1)
		out.append(lerpf(u, 1.0 - cos(u * PI * 0.5), 0.55))
	return out


# =================================================================== materials

static func hull_material(base: Color, stripe: Color, stripe_y: float, stripe_h: float, bottom: Color,
		wood: bool = false, rough: float = 0.28) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = HULL_SHADER
	m.set_shader_parameter(&"base_color", base)
	m.set_shader_parameter(&"stripe_color", stripe)
	m.set_shader_parameter(&"stripe_y", stripe_y)
	m.set_shader_parameter(&"stripe_h", stripe_h)
	m.set_shader_parameter(&"bottom_color", bottom)
	m.set_shader_parameter(&"wood", 1.0 if wood else 0.0)
	m.set_shader_parameter(&"roughness_base", rough)
	return m


static func std(color: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


static func glass(color: Color = Color(0.12, 0.2, 0.24, 0.45)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.04
	m.metallic = 0.3
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func emissive(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color.darkened(0.3)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.3
	m.roughness = 0.2
	return m


# =================================================================== build

static func build(boat: Node3D, type: StringName, rng: RandomNumberGenerator) -> Dictionary:
	var sp: Dictionary = (SPECS.get(type, SPECS[&"speedboat"]) as Dictionary).duplicate()
	sp["type"] = type
	var batch := Kit.Batch.new()
	var info := {
		"spec": sp, "seats": [], "officer_spots": [], "motors": [], "hull_materials": [],
		"debris_color": Color(0.92, 0.92, 0.9), "hit_sound": &"metal_hit", "light_bar": {},
		"lamps": [], "crew_spots": [],
	}
	_setup_materials(batch, sp, rng, info)
	var sub: Variant = null
	if type == &"fishing":
		sub = load(FISHING_BUILDER)
	elif type == &"research":
		sub = load(RESEARCH_BUILDER)
	if sub != null:
		sub.materials(batch, sp, rng, info)
	_build_hull(batch, sp)
	if sub != null:
		sub.build(batch, sp, rng, info, boat)
	match type:
		&"fishing", &"research":
			pass
		&"rowboat":
			_rowboat(batch, sp, rng, info, boat)
		&"yacht":
			_yacht(batch, sp, rng, info, boat)
		&"police":
			_police(batch, sp, rng, info, boat)
		_:
			_speedboat(batch, sp, rng, info, boat)
	var mi := MeshInstance3D.new()
	mi.name = "Hull"
	mi.mesh = batch.commit()
	boat.add_child(mi)
	info["mesh_instance"] = mi
	_physics_info(sp, info)
	return info


static func _setup_materials(batch: Object, sp: Dictionary, rng: RandomNumberGenerator, info: Dictionary) -> void:
	var type: StringName = sp["type"]
	var fb: float = sp["freeboard"]
	var hull: ShaderMaterial
	var interior: ShaderMaterial
	var deck: ShaderMaterial
	var rubber := std(Color(0.07, 0.07, 0.08), 0.7)
	var metal := std(Color(0.8, 0.82, 0.84), 0.22, 0.9)
	var cushion := std(Color(0.93, 0.9, 0.8), 0.85)
	match type:
		&"rowboat":
			var wood_col := Color(0.6, 0.39, 0.22).lerp(Color(0.45, 0.3, 0.18), rng.randf())
			hull = hull_material(wood_col, Color.BLACK, 0.0, 0.0, Color(0.22, 0.15, 0.1), true, 0.7)
			hull.set_shader_parameter(&"plank_h", 0.13)
			hull.set_shader_parameter(&"waterline_y", -0.05)
			interior = hull_material(wood_col.lightened(0.08), Color.BLACK, 0.0, 0.0, wood_col, true, 0.75)
			interior.set_shader_parameter(&"waterline_y", -100.0)
			interior.set_shader_parameter(&"plank_h", 0.11)
			deck = interior
			info["debris_color"] = wood_col
			info["hit_sound"] = &"wood_crack"
			cushion = std(Color(0.15, 0.35, 0.65), 0.6)
		&"yacht":
			hull = hull_material(Color(0.96, 0.96, 0.94), Color(0.05, 0.11, 0.28), fb * 0.42, 0.22, Color(0.05, 0.08, 0.18))
			hull.set_shader_parameter(&"stripe2_color", Color(0.75, 0.6, 0.3))
			hull.set_shader_parameter(&"stripe2_y", fb * 0.42 + 0.17)
			hull.set_shader_parameter(&"stripe2_h", 0.035)
			interior = hull_material(Color(0.88, 0.88, 0.86), Color.BLACK, 0.0, 0.0, Color.WHITE, false, 0.55)
			interior.set_shader_parameter(&"waterline_y", -100.0)
			deck = hull_material(Color(0.66, 0.46, 0.27), Color.BLACK, 0.0, 0.0, Color.WHITE, true, 0.7)
			deck.set_shader_parameter(&"waterline_y", -100.0)
			deck.set_shader_parameter(&"plank_h", 0.1)
			info["debris_color"] = Color(0.92, 0.92, 0.9)
			cushion = std(Color(0.9, 0.88, 0.82), 0.85)
		&"police":
			hull = hull_material(Color(0.95, 0.96, 0.97), Color(0.04, 0.18, 0.55), fb * 0.48, 0.24, Color(0.05, 0.05, 0.06))
			hull.set_shader_parameter(&"stripe2_color", Color(0.98, 0.78, 0.05))
			hull.set_shader_parameter(&"stripe2_y", fb * 0.48 + 0.17)
			hull.set_shader_parameter(&"stripe2_h", 0.05)
			interior = hull_material(Color(0.62, 0.64, 0.66), Color.BLACK, 0.0, 0.0, Color.WHITE, false, 0.75)
			interior.set_shader_parameter(&"waterline_y", -100.0)
			deck = interior
			info["debris_color"] = Color(0.9, 0.92, 0.95)
			cushion = std(Color(0.12, 0.13, 0.15), 0.7)
		_:
			var base := [Color(0.96, 0.96, 0.97), Color(0.94, 0.92, 0.86), Color(0.85, 0.87, 0.9)][rng.randi() % 3] as Color
			var stripe: Color = SPEED_STRIPES[rng.randi() % SPEED_STRIPES.size()]
			hull = hull_material(base, stripe, fb * 0.5, 0.18, [Color(0.05, 0.1, 0.25), Color(0.5, 0.06, 0.06), Color(0.06, 0.06, 0.07)][rng.randi() % 3])
			hull.set_shader_parameter(&"stripe2_color", stripe.lightened(0.35))
			hull.set_shader_parameter(&"stripe2_y", fb * 0.5 + 0.14)
			hull.set_shader_parameter(&"stripe2_h", 0.03)
			interior = hull_material(base.darkened(0.06), Color.BLACK, 0.0, 0.0, Color.WHITE, false, 0.6)
			interior.set_shader_parameter(&"waterline_y", -100.0)
			deck = interior
			info["debris_color"] = base
			cushion = std([Color(0.92, 0.9, 0.82), Color(0.15, 0.2, 0.35), Color(0.7, 0.1, 0.1)][rng.randi() % 3] as Color, 0.85)
	batch.mats = {
		"hull": hull, "interior": interior, "deck": deck, "rubber": rubber, "metal": metal,
		"cushion": cushion, "glass": glass(), "dark_glass": std(Color(0.05, 0.08, 0.11), 0.06, 0.5),
		"paint_dark": std(Color(0.1, 0.1, 0.11), 0.3),
		"paint_white": std(Color(0.93, 0.93, 0.92), 0.28),
	}
	var dm: Array = info["hull_materials"]
	for m in [hull, interior, deck]:
		if not dm.has(m):
			dm.append(m)


# ------------------------------------------------------------------ hull shell

static func _build_hull(batch: Object, sp: Dictionary) -> void:
	var ss := stations()
	var st: SurfaceTool = batch.st("hull")
	var strips := (section(sp, 0.5) as Array).size()
	for si in strips:
		st.set_smooth_group(si + 1)
		var rows_p := []
		var rows_n := []
		for s in ss:
			var pts: PackedVector2Array = section(sp, s)[si]
			var z := station_z(sp, s)
			var rp := PackedVector3Array()
			var rn := PackedVector3Array()
			for p2 in pts:
				rp.append(Vector3(p2.x, p2.y, z))
				rn.append(Vector3(-p2.x, p2.y, z))
			rows_p.append(rp)
			rows_n.append(rn)
		Kit.strip(st, rows_p, false)
		Kit.strip(st, rows_n, true)
	# Transom (flat stern plate).
	st.set_smooth_group(-1)
	var sec := merged_section(sp, 1.0)
	var zt := station_z(sp, 1.0)
	var c := Vector3(0.0, (sec[0].y + sec[sec.size() - 1].y) * 0.5, zt)
	for i in sec.size() - 1:
		var a := Vector3(sec[i].x, sec[i].y, zt)
		var b := Vector3(sec[i + 1].x, sec[i + 1].y, zt)
		Kit.tri(st, c, b, a)
		Kit.tri(st, c, Vector3(-a.x, a.y, zt), Vector3(-b.x, b.y, zt))
	var gr := sec[sec.size() - 1]
	Kit.tri(st, c, Vector3(-gr.x, gr.y, zt), Vector3(gr.x, gr.y, zt))

	# Inner hull walls, gunwale caps, floor.
	var t_wall := 0.045
	var inner: SurfaceTool = batch.st("interior")
	inner.set_smooth_group(Kit.next_group())
	var rows_ip := []
	var rows_in := []
	var cap_p := []
	var cap_n := []
	var floor_rows := []
	for s in ss:
		var pts := merged_section(sp, s)
		var z := station_z(sp, s)
		var g := gunwale_y(sp, s)
		var fy := minf(floor_y(sp, s), g - 0.05)
		var rp := PackedVector3Array()
		var rn := PackedVector3Array()
		for j in 5:
			var y := lerpf(fy, g, float(j) / 4.0)
			var x := maxf(x_at_y(pts, y) - t_wall, 0.0)
			rp.append(Vector3(x, y, z))
			rn.append(Vector3(-x, y, z))
		rows_ip.append(rp)
		rows_in.append(rn)
		var b := half_beam(sp, s)
		var bi := maxf(b - t_wall, 0.0)
		cap_p.append(PackedVector3Array([Vector3(b, g, z), Vector3(bi, g + 0.012, z)]))
		cap_n.append(PackedVector3Array([Vector3(-b, g, z), Vector3(-bi, g + 0.012, z)]))
		var w := maxf(x_at_y(pts, fy) - t_wall, 0.0)
		floor_rows.append(PackedVector3Array([Vector3(-w, fy, z), Vector3(0.0, fy - 0.01, z), Vector3(w, fy, z)]))
	Kit.strip(inner, rows_ip, true)
	inner.set_smooth_group(Kit.next_group())
	Kit.strip(inner, rows_in, false)
	inner.set_smooth_group(-1)
	Kit.strip(inner, cap_p, false)
	Kit.strip(inner, cap_n, true)
	var fl: SurfaceTool = batch.st("deck")
	fl.set_smooth_group(-1)
	Kit.strip(fl, floor_rows, true)
	# Inner face of the transom + its top edge.
	var fy_t := floor_y(sp, 1.0)
	var g_t := gunwale_y(sp, 1.0)
	var w_t := maxf(x_at_y(sec, fy_t) - t_wall, 0.0)
	var b_t := half_beam(sp, 1.0) - t_wall
	var zi := zt - t_wall
	Kit.quad(inner, Vector3(w_t, fy_t, zi), Vector3(b_t, g_t, zi), Vector3(-b_t, g_t, zi), Vector3(-w_t, fy_t, zi))
	Kit.quad(inner, Vector3(-b_t - t_wall, g_t, zt), Vector3(-b_t, g_t, zi), Vector3(b_t, g_t, zi), Vector3(b_t + t_wall, g_t, zt))

	# Rubrails / gunwale trim.
	var rail_mat := "deck" if sp.get("wood", false) else "rubber"
	var rail_r := 0.035 if sp.get("wood", false) else 0.045
	var path_p := PackedVector3Array()
	var path_n := PackedVector3Array()
	for s in ss:
		var z := station_z(sp, s)
		var b := half_beam(sp, s)
		var g := gunwale_y(sp, s)
		path_p.append(Vector3(b + 0.015, g - 0.03, z))
		path_n.append(Vector3(-b - 0.015, g - 0.03, z))
	Kit.tube(batch.st(rail_mat), path_p, rail_r, 6)
	Kit.tube(batch.st(rail_mat), path_n, rail_r, 6)


## Cambered deck from bow (s = 0) to s_end with a bulkhead facing the cockpit.
static func _foredeck(batch: Object, sp: Dictionary, s_end: float, mat: String = "deck", bulkhead: bool = true) -> void:
	var st: SurfaceTool = batch.st(mat)
	st.set_smooth_group(Kit.next_group())
	var rows := []
	var steps := 10
	var camber := 0.04 + float(sp["beam"]) * 0.02
	for i in steps + 1:
		var s := s_end * float(i) / float(steps)
		var b := half_beam(sp, s)
		var g := gunwale_y(sp, s) + 0.012
		var z := station_z(sp, s)
		var row := PackedVector3Array()
		for c in 9:
			var u := lerpf(-1.0, 1.0, float(c) / 8.0)
			row.append(Vector3(u * b, g + camber * (1.0 - u * u) * minf(b / 0.4, 1.0), z))
		rows.append(row)
	Kit.strip(st, rows, true)
	if bulkhead:
		var top: PackedVector3Array = rows[rows.size() - 1]
		var fy := floor_y(sp, s_end)
		var pts := merged_section(sp, s_end)
		var w := maxf(x_at_y(pts, fy) - 0.05, 0.0)
		var ins: SurfaceTool = batch.st("interior")
		ins.set_smooth_group(-1)
		for c in top.size() - 1:
			var u0 := lerpf(-1.0, 1.0, float(c) / 8.0)
			var u1 := lerpf(-1.0, 1.0, float(c + 1) / 8.0)
			var b0 := Vector3(u0 * w, fy, top[c].z)
			var b1 := Vector3(u1 * w, fy, top[c].z)
			Kit.quad(ins, b0, top[c], top[c + 1], b1)


static func _seat(batch: Object, pos: Vector3, width: float, depth: float, with_back: bool, back_tilt: float = 0.2) -> void:
	var st: SurfaceTool = batch.st("cushion")
	Kit.rounded_box(st, Transform3D(Basis(), pos + Vector3(0, 0.0, 0)), Vector3(width, 0.16, depth), 0.35)
	var base: SurfaceTool = batch.st("interior")
	Kit.box(base, Transform3D(Basis(), pos + Vector3(0, -0.2, 0)), Vector3(width * 0.92, 0.26, depth * 0.9))
	if with_back:
		var b := Basis(Vector3.RIGHT, -back_tilt)
		Kit.rounded_box(st, Transform3D(b, pos + Vector3(0, 0.32, depth * 0.5 - 0.02)), Vector3(width, 0.52, 0.13), 0.35)


static func _seat_entry(pos: Vector3, mode: StringName = &"sit", rot_y: float = 0.0) -> Dictionary:
	return {"pos": pos, "mode": mode, "rot": rot_y}


# ------------------------------------------------------------------ types

static func _rowboat(batch: Object, sp: Dictionary, rng: RandomNumberGenerator, info: Dictionary, boat: Node3D) -> void:
	var seats: Array = info["seats"]
	for s in [0.32, 0.6, 0.86]:
		var z := station_z(sp, s)
		var g := gunwale_y(sp, s)
		var y := g - 0.24
		var hw := x_at_y(merged_section(sp, s), y) - 0.05
		Kit.box(batch.st("deck"), Transform3D(Basis(), Vector3(0, y, z)), Vector3(hw * 2.0, 0.05, 0.26))
		Kit.box(batch.st("deck"), Transform3D(Basis(), Vector3(0, (y + floor_y(sp, s)) * 0.5, z)), Vector3(0.06, y - floor_y(sp, s), 0.2))
		if s > 0.4:
			seats.append(_seat_entry(Vector3(0, floor_y(sp, s), z - 0.05)))
	# Oars resting along the inside of the gunwales.
	for side in [-1.0, 1.0]:
		var z0 := station_z(sp, 0.2)
		var z1 := station_z(sp, 0.78)
		var x: float = side * (half_beam(sp, 0.5) - 0.16)
		var y := gunwale_y(sp, 0.5) - 0.1
		Kit.rod(batch.st("deck"), Vector3(x, y, z0), Vector3(x, y + 0.04, z1), 0.025, 6)
		Kit.box(batch.st("deck"), Transform3D(Basis(), Vector3(x, y, z0 - 0.2)), Vector3(0.14, 0.02, 0.5))
		Kit.rod(batch.st("metal"), Vector3(side * half_beam(sp, 0.55), gunwale_y(sp, 0.55), station_z(sp, 0.55)),
			Vector3(side * half_beam(sp, 0.55), gunwale_y(sp, 0.55) + 0.08, station_z(sp, 0.55)), 0.015, 5)
	# Cooler box and a fishing rod.
	var cz := station_z(sp, 0.72)
	var cfy := floor_y(sp, 0.72)
	Kit.rounded_box(batch.st("paint_white"), Transform3D(Basis(), Vector3(0.32, cfy + 0.15, cz)), Vector3(0.42, 0.3, 0.3), 0.2)
	Kit.box(batch.st("cushion"), Transform3D(Basis(), Vector3(0.32, cfy + 0.31, cz)), Vector3(0.44, 0.04, 0.32))
	var rz := station_z(sp, 0.78)
	var rx := half_beam(sp, 0.78) - 0.05
	var rg := gunwale_y(sp, 0.78)
	Kit.tube(batch.st("paint_dark"), PackedVector3Array([Vector3(rx, rg - 0.25, rz), Vector3(rx + 0.6, rg + 0.9, rz - 0.4),
		Vector3(rx + 1.2, rg + 1.6, rz - 0.9)]), 0.012, 5)
	Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(rx + 0.2, rg + 0.05, rz - 0.12)), 0.04, 0.05, 8)
	_add_outboard(boat, sp, info, 0.0, 0.7, batch.mats["paint_dark"], batch.mats["metal"], batch.mats["rubber"])


static func _speedboat(batch: Object, sp: Dictionary, rng: RandomNumberGenerator, info: Dictionary, boat: Node3D) -> void:
	var de := 0.3
	_foredeck(batch, sp, de)
	_windshield(batch, sp, de, 0.42)
	var seats: Array = info["seats"]
	# Starboard helm console + steering wheel.
	var sc := 0.42
	var cz := station_z(sp, sc)
	var fy := floor_y(sp, sc)
	var cx := half_beam(sp, sc) * 0.45
	Kit.rounded_box(batch.st("interior"), Transform3D(Basis(), Vector3(cx, fy + 0.42, cz)), Vector3(0.62, 0.84, 0.55), 0.2)
	Kit.box(batch.st("dark_glass"), Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(cx, fy + 0.86, cz + 0.12)), Vector3(0.44, 0.02, 0.26))
	_wheel(boat, batch.mats["paint_dark"], Vector3(cx, fy + 0.8, cz + 0.33))
	# Bucket seats.
	var s_z := station_z(sp, 0.56)
	var s_fy := floor_y(sp, 0.56)
	for x in [cx, -cx]:
		_seat(batch, Vector3(x, s_fy + 0.46, s_z), 0.5, 0.48, true)
		seats.append(_seat_entry(Vector3(x, s_fy, s_z - 0.25)))
	# Rear bench.
	var bz := station_z(sp, 0.87)
	var bfy := floor_y(sp, 0.87)
	var bw := (half_beam(sp, 0.87) - 0.12) * 2.0
	_seat(batch, Vector3(0, bfy + 0.46, bz), bw, 0.5, true, 0.15)
	seats.append(_seat_entry(Vector3(-bw * 0.25, bfy, bz - 0.3)))
	seats.append(_seat_entry(Vector3(bw * 0.25, bfy, bz - 0.3)))
	# Someone sunbathing on the foredeck.
	seats.append(_seat_entry(Vector3(0, gunwale_y(sp, 0.16) + 0.06, station_z(sp, 0.16)), &"sunbathe", PI))
	# Stern light pole.
	var pz := station_z(sp, 0.97)
	var pg := gunwale_y(sp, 0.97)
	Kit.rod(batch.st("metal"), Vector3(0.6, pg, pz), Vector3(0.6, pg + 0.9, pz), 0.015, 5)
	Kit.cylinder(batch.st("paint_white"), Transform3D(Basis(), Vector3(0.6, pg + 0.93, pz)), 0.035, 0.07, 8)
	var col := [Color(0.08, 0.08, 0.09), Color(0.92, 0.92, 0.92), Color(0.55, 0.57, 0.6)][rng.randi() % 3] as Color
	_add_outboard(boat, sp, info, 0.0, 1.0, std(col, 0.22), batch.mats["metal"], batch.mats["paint_dark"])


static func _windshield(batch: Object, sp: Dictionary, s: float, height: float) -> void:
	var z := station_z(sp, s)
	var b := half_beam(sp, s) * 0.94
	var g := gunwale_y(sp, s)
	var gl: SurfaceTool = batch.st("glass")
	gl.set_smooth_group(Kit.next_group())
	var bottom := PackedVector3Array()
	var top := PackedVector3Array()
	for c in 11:
		var u := lerpf(-1.0, 1.0, float(c) / 10.0)
		var bz := z + 0.32 * u * u
		var by := g + 0.06 * (1.0 - u * u) + 0.01
		bottom.append(Vector3(u * b, by, bz))
		top.append(Vector3(u * b * 0.93, by + height, bz + 0.26))
	Kit.strip(gl, [bottom, top], false)
	var frame := PackedVector3Array()
	for p in top:
		frame.append(p)
	Kit.tube(batch.st("metal"), frame, 0.018, 5)
	Kit.rod(batch.st("metal"), bottom[0], top[0], 0.018, 5)
	Kit.rod(batch.st("metal"), bottom[bottom.size() - 1], top[top.size() - 1], 0.018, 5)


static func _yacht(batch: Object, sp: Dictionary, rng: RandomNumberGenerator, info: Dictionary, boat: Node3D) -> void:
	var de := 0.74
	_foredeck(batch, sp, de)
	var seats: Array = info["seats"]
	var L: float = sp["length"]
	var B: float = sp["beam"]
	# Cabin: squircle loft with a raked front, window band and roof.
	var cs := 0.45
	var cz := station_z(sp, cs)
	var base_y := gunwale_y(sp, cs) + 0.02
	var rx := B * 0.36
	var rz := L * 0.24
	var cabin: SurfaceTool = batch.st("paint_white")
	var rings := [
		Kit.ring(Vector3(0, base_y - 0.05, cz), rx, rz, 3.4, 24),
		Kit.ring(Vector3(0, base_y + 0.42, cz + 0.05), rx * 0.99, rz * 0.97, 3.4, 24),
		Kit.ring(Vector3(0, base_y + 0.86, cz + L * 0.055), rx * 0.93, rz * 0.8, 3.4, 24),
		Kit.ring(Vector3(0, base_y + 0.98, cz + L * 0.065), rx * 0.88, rz * 0.76, 3.4, 24),
	]
	Kit.loft(cabin, rings, false, true)
	var win := [
		Kit.ring(Vector3(0, base_y + 0.5, cz + 0.08), rx * 0.995 + 0.012, rz * 0.955 + 0.012, 3.4, 24),
		Kit.ring(Vector3(0, base_y + 0.78, cz + L * 0.045), rx * 0.95 + 0.012, rz * 0.83 + 0.012, 3.4, 24),
	]
	Kit.loft(batch.st("dark_glass"), win, false, false)
	# Flybridge rail + radar arch + radome.
	var roof_y := base_y + 0.98
	var rcz := cz + L * 0.065
	var rail := Kit.ring(Vector3(0, roof_y + 0.32, rcz), rx * 0.82, rz * 0.7, 3.4, 20)
	rail.append(rail[0])
	Kit.tube(batch.st("metal"), rail, 0.02, 5)
	for i in range(0, 20, 4):
		var p: Vector3 = rail[i]
		Kit.rod(batch.st("metal"), Vector3(p.x, roof_y, p.z), p, 0.016, 5)
	var arch := PackedVector3Array()
	for i in 9:
		var a := PI * float(i) / 8.0
		arch.append(Vector3(cos(a) * rx * 0.7, roof_y + sin(a) * 0.75, rcz + rz * 0.45))
	Kit.tube(batch.st("paint_white"), arch, 0.06, 6)
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.2
	sm.height = 0.24
	sm.material = batch.mats["paint_white"]
	dome.mesh = sm
	dome.position = Vector3(0, roof_y + 0.82, rcz + rz * 0.45)
	boat.add_child(dome)
	# Bow railings (stanchions + top rail) along both sides.
	for side in [-1.0, 1.0]:
		var top := PackedVector3Array()
		for i in 9:
			var s := lerpf(0.03, de, float(i) / 8.0)
			var z := station_z(sp, s)
			var x: float = side * (half_beam(sp, s) - 0.07)
			var g := gunwale_y(sp, s)
			top.append(Vector3(x, g + 0.62, z))
			Kit.rod(batch.st("metal"), Vector3(x, g, z), Vector3(x, g + 0.62, z), 0.014, 5)
		Kit.tube(batch.st("metal"), top, 0.02, 5)
	# Cockpit bench, table, swim platform and ensign pole.
	var bz := station_z(sp, 0.92)
	var bfy := floor_y(sp, 0.92)
	var bw := (half_beam(sp, 0.92) - 0.15) * 2.0
	_seat(batch, Vector3(0, bfy + 0.46, bz), bw, 0.5, true, 0.12)
	var tz := station_z(sp, 0.82)
	var tfy := floor_y(sp, 0.82)
	Kit.cylinder(batch.st("metal"), Transform3D(Basis(), Vector3(0, tfy + 0.35, tz)), 0.04, 0.7, 8)
	Kit.cylinder(batch.st("deck"), Transform3D(Basis(), Vector3(0, tfy + 0.72, tz)), 0.42, 0.04, 16)
	var zt := station_z(sp, 1.0)
	Kit.box(batch.st("deck"), Transform3D(Basis(), Vector3(0, 0.16, zt + 0.32)), Vector3(B * 0.82, 0.08, 0.62))
	for side in [-1.0, 1.0]:
		Kit.box(batch.st("metal"), Transform3D(Basis(), Vector3(side * B * 0.3, 0.06, zt + 0.12)), Vector3(0.05, 0.16, 0.3))
	var pg := gunwale_y(sp, 1.0)
	Kit.rod(batch.st("metal"), Vector3(0, pg, zt - 0.1), Vector3(0, pg + 1.3, zt + 0.15), 0.02, 5)
	var flag: SurfaceTool = batch.st("flag")
	batch.mats["flag"] = std(Color(0.1, 0.25, 0.6), 0.8)
	(batch.mats["flag"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	var fz := zt + 0.13
	Kit.quad(flag, Vector3(0, pg + 0.95, fz), Vector3(0, pg + 1.28, fz + 0.03), Vector3(0, pg + 1.2, fz + 0.55), Vector3(0, pg + 0.9, fz + 0.52))
	seats.append(_seat_entry(Vector3(-bw * 0.25, bfy, bz - 0.3)))
	seats.append(_seat_entry(Vector3(bw * 0.25, bfy, bz - 0.3)))
	seats.append(_seat_entry(Vector3(0, gunwale_y(sp, 0.14) + 0.08, station_z(sp, 0.14)), &"sunbathe", PI))
	seats.append(_seat_entry(Vector3(half_beam(sp, 0.8) - 0.45, floor_y(sp, 0.8), station_z(sp, 0.8)), &"stand", -PI * 0.5))
	# Hidden inboard: prop + rudder under the stern.
	var prop_root := Node3D.new()
	prop_root.name = "Sterndrive"
	prop_root.position = Vector3(0, -float(sp["draft"]) - 0.05, zt - 0.35)
	boat.add_child(prop_root)
	var pr := _prop(batch.mats["metal"], 1.3)
	prop_root.add_child(pr)
	var rud := Kit.Batch.new()
	rud.mats = {"metal": batch.mats["metal"]}
	Kit.box(rud.st("metal"), Transform3D(Basis(), Vector3(0, -0.05, 0.3)), Vector3(0.04, 0.5, 0.32))
	var rmi := MeshInstance3D.new()
	rmi.mesh = rud.commit()
	prop_root.add_child(rmi)
	(info["motors"] as Array).append({"pivot": prop_root, "prop": pr})


static func _police(batch: Object, sp: Dictionary, rng: RandomNumberGenerator, info: Dictionary, boat: Node3D) -> void:
	var de := 0.34
	_foredeck(batch, sp, de)
	var B: float = sp["beam"]
	# Centre console with windscreen and wheel.
	var cs := 0.5
	var cz := station_z(sp, cs)
	var fy := floor_y(sp, cs)
	Kit.rounded_box(batch.st("paint_white"), Transform3D(Basis(), Vector3(0, fy + 0.5, cz)), Vector3(0.95, 1.0, 0.75), 0.18)
	Kit.box(batch.st("dark_glass"), Transform3D(Basis(Vector3.RIGHT, -0.55), Vector3(0, fy + 1.02, cz + 0.12)), Vector3(0.7, 0.02, 0.34))
	var ws: SurfaceTool = batch.st("glass")
	Kit.quad(ws, Vector3(-0.46, fy + 1.0, cz - 0.36), Vector3(-0.42, fy + 1.42, cz - 0.2), Vector3(0.42, fy + 1.42, cz - 0.2), Vector3(0.46, fy + 1.0, cz - 0.36))
	_wheel(boat, batch.mats["paint_dark"], Vector3(0, fy + 0.95, cz + 0.42))
	# T-top: posts, roof, light bar, antennas.
	var top_y := fy + 2.1
	for x in [-0.55, 0.55]:
		for dz in [-0.45, 0.55]:
			Kit.rod(batch.st("metal"), Vector3(x * 0.9, fy, cz + dz * 0.8), Vector3(x, top_y, cz + dz), 0.035, 6)
	Kit.rounded_box(batch.st("paint_white"), Transform3D(Basis(), Vector3(0, top_y + 0.05, cz + 0.05)), Vector3(1.55, 0.1, 1.55), 0.3)
	Kit.box(batch.st("paint_dark"), Transform3D(Basis(), Vector3(0, top_y + 0.15, cz - 0.3)), Vector3(1.3, 0.08, 0.26))
	Kit.rod(batch.st("paint_dark"), Vector3(0.6, top_y + 0.1, cz + 0.5), Vector3(0.62, top_y + 1.4, cz + 0.6), 0.012, 4)
	Kit.rod(batch.st("paint_dark"), Vector3(-0.6, top_y + 0.1, cz + 0.5), Vector3(-0.62, top_y + 1.1, cz + 0.6), 0.012, 4)
	Kit.cylinder(batch.st("metal"), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.45, top_y + 0.2, cz - 0.55)), 0.09, 0.16, 12)
	var lb := {}
	for side in [-1.0, 1.0]:
		var color: Color = Color(1.0, 0.08, 0.06) if side < 0.0 else Color(0.1, 0.35, 1.0)
		var mat := emissive(color)
		var lens := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.58, 0.14, 0.22)
		bm.material = mat
		lens.mesh = bm
		lens.position = Vector3(side * 0.33, top_y + 0.26, cz - 0.3)
		boat.add_child(lens)
		var light := OmniLight3D.new()
		light.light_color = color
		light.omni_range = 9.0
		light.light_energy = 0.0
		light.shadow_enabled = false
		light.position = lens.position + Vector3(0, 0.3, 0)
		boat.add_child(light)
		lb["red" if side < 0.0 else "blue"] = {"mat": mat, "light": light}
	info["light_bar"] = lb
	# Rear bench.
	var bz := station_z(sp, 0.9)
	var bfy := floor_y(sp, 0.9)
	_seat(batch, Vector3(0, bfy + 0.46, bz), (half_beam(sp, 0.9) - 0.15) * 2.0, 0.48, true, 0.12)
	# Officer standing spots.
	var spots: Array = info["officer_spots"]
	spots.append(Vector3(-half_beam(sp, 0.68) * 0.55, floor_y(sp, 0.68), station_z(sp, 0.68)))
	spots.append(Vector3(half_beam(sp, 0.68) * 0.55, floor_y(sp, 0.68), station_z(sp, 0.68)))
	spots.append(Vector3(0.0, floor_y(sp, 0.25), station_z(sp, 0.25)) if rng.randf() < 0.5 else Vector3(0.0, floor_y(sp, 0.8), station_z(sp, 0.8)))
	# "ПОЛИЦИЯ" lettering on both sides.
	var font: Font = load(TITLE_FONT_PATH) as Font if ResourceLoader.exists(TITLE_FONT_PATH) else null
	var fb: float = sp["freeboard"]
	for side in [-1.0, 1.0]:
		var lbl := Label3D.new()
		lbl.text = "ПОЛИЦИЯ"
		if font:
			lbl.font = font
		lbl.font_size = 72
		lbl.pixel_size = 0.0042
		lbl.outline_size = 10
		lbl.modulate = Color(1, 1, 1)
		lbl.outline_modulate = Color(0.02, 0.08, 0.3)
		lbl.shaded = false
		lbl.double_sided = false
		lbl.position = Vector3(side * (half_beam(sp, 0.55) + 0.025), fb * 0.48, station_z(sp, 0.55))
		lbl.rotation = Vector3(0, side * PI * 0.5, 0)
		boat.add_child(lbl)
	var dark: Material = batch.mats["paint_dark"]
	_add_outboard(boat, sp, info, -0.42, 1.05, dark, batch.mats["metal"], batch.mats["rubber"])
	_add_outboard(boat, sp, info, 0.42, 1.05, dark, batch.mats["metal"], batch.mats["rubber"])


static func _wheel(boat: Node3D, mat: Material, pos: Vector3) -> void:
	var w := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.13
	tm.outer_radius = 0.165
	tm.rings = 16
	tm.ring_segments = 6
	tm.material = mat
	w.mesh = tm
	w.position = pos
	w.rotation = Vector3(PI * 0.5 - 0.5, 0, 0)
	boat.add_child(w)


# ------------------------------------------------------------------ outboard motor

static func _add_outboard(boat: Node3D, sp: Dictionary, info: Dictionary, x: float, scale: float,
		paint: Material, metal: Material, dark: Material) -> void:
	var zt := station_z(sp, 1.0)
	var g := gunwale_y(sp, 1.0)
	var clamp_y := g - 0.04
	var foot := clamp_y + float(sp["draft"]) + 0.2
	var pivot := Node3D.new()
	pivot.name = "Outboard"
	pivot.position = Vector3(x, clamp_y, zt + 0.03)
	boat.add_child(pivot)
	var s := scale
	var cz := 0.2 * s
	var b := Kit.Batch.new()
	b.mats = {"paint": paint, "metal": metal, "dark": dark}
	var rings := [
		Kit.ring(Vector3(0, 0.0, cz), 0.14 * s, 0.22 * s, 3.0, 16),
		Kit.ring(Vector3(0, 0.1 * s, cz + 0.01 * s), 0.2 * s, 0.31 * s, 3.2, 16),
		Kit.ring(Vector3(0, 0.44 * s, cz + 0.02 * s), 0.21 * s, 0.33 * s, 3.2, 16),
		Kit.ring(Vector3(0, 0.58 * s, cz + 0.03 * s), 0.15 * s, 0.26 * s, 3.0, 16),
	]
	Kit.loft(b.st("paint"), rings, true, true)
	Kit.loft(b.st("dark"), [Kit.ring(Vector3(0, 0.15 * s, cz + 0.012 * s), 0.205 * s, 0.316 * s, 3.2, 16),
		Kit.ring(Vector3(0, 0.2 * s, cz + 0.014 * s), 0.206 * s, 0.318 * s, 3.2, 16)], false, false)
	var top_y := 0.0
	var bot_y := -foot + 0.12 * s
	Kit.box(b.st("dark"), Transform3D(Basis(), Vector3(0, (top_y + bot_y) * 0.5, cz + 0.02 * s)), Vector3(0.12 * s, top_y - bot_y, 0.2 * s))
	Kit.box(b.st("metal"), Transform3D(Basis(), Vector3(0, -0.06 * s, 0.02 * s)), Vector3(0.18 * s, 0.16 * s, 0.1 * s))
	Kit.box(b.st("dark"), Transform3D(Basis(), Vector3(0, -foot + 0.12 * s, cz + 0.06 * s)), Vector3(0.3 * s, 0.025 * s, 0.4 * s))
	var tor := []
	for pr in [[-0.08, 0.025], [-0.04, 0.06], [0.06, 0.075], [0.18, 0.07], [0.27, 0.045]]:
		tor.append(Kit.ring_axis(Vector3(0, -foot, cz + float(pr[0]) * s), Vector3(0, 0, 1), Vector3(1, 0, 0), float(pr[1]) * s, float(pr[1]) * s, 2.0, 10))
	Kit.loft(b.st("dark"), tor, true, true)
	Kit.box(b.st("dark"), Transform3D(Basis(), Vector3(0, -foot - 0.12 * s, cz + 0.12 * s)), Vector3(0.025 * s, 0.18 * s, 0.16 * s))
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit()
	pivot.add_child(mi)
	var prop := _prop(metal, s)
	prop.position = Vector3(0, -foot, cz + 0.29 * s)
	pivot.add_child(prop)
	(info["motors"] as Array).append({"pivot": pivot, "prop": prop})


static func _prop(metal: Material, s: float) -> Node3D:
	var prop := Node3D.new()
	prop.name = "Prop"
	var pb := Kit.Batch.new()
	pb.mats = {"metal": metal}
	var hub := [
		Kit.ring_axis(Vector3(0, 0, -0.02 * s), Vector3(0, 0, 1), Vector3(1, 0, 0), 0.04 * s, 0.04 * s, 2.0, 8),
		Kit.ring_axis(Vector3(0, 0, 0.07 * s), Vector3(0, 0, 1), Vector3(1, 0, 0), 0.025 * s, 0.025 * s, 2.0, 8),
	]
	Kit.loft(pb.st("metal"), hub, true, true)
	for i in 3:
		var rot := Basis(Vector3(0, 0, 1), TAU * float(i) / 3.0) * Basis(Vector3(0, 1, 0), 0.45)
		Kit.box(pb.st("metal"), Transform3D(rot, rot * Vector3(0, 0.1 * s, 0.02 * s)), Vector3(0.08 * s, 0.14 * s, 0.012 * s))
	var mi := MeshInstance3D.new()
	mi.mesh = pb.commit()
	prop.add_child(mi)
	return prop


# ------------------------------------------------------------------ physics info

static func _physics_info(sp: Dictionary, info: Dictionary) -> void:
	var pts := PackedVector3Array()
	var ss := stations()
	for i in range(0, ss.size(), 2):
		var s := ss[i]
		var z := station_z(sp, s)
		for p2 in merged_section(sp, s):
			pts.append(Vector3(p2.x, p2.y, z))
			pts.append(Vector3(-p2.x, p2.y, z))
	var last := merged_section(sp, 1.0)
	for p2 in last:
		pts.append(Vector3(p2.x, p2.y, station_z(sp, 1.0)))
		pts.append(Vector3(-p2.x, p2.y, station_z(sp, 1.0)))
	info["convex_points"] = pts
	var probes := PackedVector3Array()
	for s in [0.14, 0.4, 0.66, 0.93]:
		var bx := half_beam(sp, s) * 0.72
		var z := station_z(sp, s)
		probes.append(Vector3(bx, -float(sp["draft"]), z))
		probes.append(Vector3(-bx, -float(sp["draft"]), z))
	info["probes"] = probes
	var L: float = sp["length"]
	info["com"] = Vector3(0, -float(sp["draft"]) * 0.55, L * 0.04)
	info["stern_local"] = Vector3(0, -float(sp["draft"]) - 0.15, L * 0.5 + 0.2)
	info["bow_local"] = Vector3(0, gunwale_y(sp, 0.0) * 0.5, -L * 0.5)
	if not info.has("smoke_local"):
		info["smoke_local"] = Vector3(0, gunwale_y(sp, 1.0) + 0.7, L * 0.5 + 0.2)
