extends RefCounted
## Fish species catalogue + procedural fish mesh generator (cached).
##   const FishSpecies := preload("res://ecosystem/fish/fish_species.gd")
##   var spec: Dictionary = FishSpecies.get_spec(&"sardine")
##   var mesh: Mesh = FishSpecies.get_mesh(&"sardine")
##   var mat: Material = FishSpecies.make_material(&"sardine")

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const FISH_SHADER := preload("res://ecosystem/fish/fish.gdshader")
const TEXTURED_SHADER := preload("res://ecosystem/fish/fish_textured.gdshader")
const BARRAMUNDI_GLB := "res://assets/models/downloaded/barramundi_fish.glb"

## Species definitions.
##  kind       Edibles kind      length    metres
##  zones      where it spawns   school    [min, max] count
##  speed      cruise m/s        depth     [min_y, max_y] preferred altitude band (world y)
##  shape: height (half-height / length), width (half-width / length), peak (0..1 position of
##         the thickest point), blunt (head roundness), tail (caudal fin size), fork (0..1)
const SPECIES := {
	&"sardine": {
		"name": "Сардина", "kind": &"small_fish", "length": 0.28, "zones": [&"shallows", &"reef"],
		"school": [22, 36], "speed": 3.6, "depth": [-14.0, -1.2], "nutrition": 1.0,
		"height": 0.085, "width": 0.06, "peak": 0.33, "blunt": 0.7, "tail": 0.26, "fork": 0.8,
		"dorsal": 0.10, "colors": {
			"color_top": Color(0.1, 0.32, 0.46), "color_side": Color(0.75, 0.82, 0.88),
			"color_belly": Color(0.96, 0.97, 1.0), "color_fin": Color(0.62, 0.7, 0.78),
			"color_stripe": Color(0.15, 0.25, 0.4)},
		"stripe_mode": 2, "stripe_count": 1.0, "stripe_width": 0.3, "iridescence": 0.9,
		"metallic": 0.75, "roughness": 0.25, "scale_density": 34.0,
	},
	&"bandfin": {
		"name": "Полосатик", "kind": &"fish", "length": 0.42, "zones": [&"shallows", &"reef"],
		"school": [10, 18], "speed": 2.6, "depth": [-16.0, -1.5], "nutrition": 1.0,
		"height": 0.26, "width": 0.07, "peak": 0.38, "blunt": 0.45, "tail": 0.22, "fork": 0.15,
		"dorsal": 0.2, "colors": {
			"color_top": Color(1.0, 0.82, 0.1), "color_side": Color(1.0, 0.88, 0.18),
			"color_belly": Color(1.0, 0.95, 0.6), "color_fin": Color(1.0, 0.72, 0.05),
			"color_stripe": Color(0.04, 0.05, 0.12)},
		"stripe_mode": 1, "stripe_count": 3.2, "stripe_width": 0.32, "iridescence": 0.15,
		"metallic": 0.1, "roughness": 0.5, "scale_density": 24.0,
	},
	&"snapper": {
		"name": "Коралловый луциан", "kind": &"fish", "length": 0.62, "zones": [&"reef"],
		"school": [7, 12], "speed": 2.8, "depth": [-24.0, -3.0], "nutrition": 1.2,
		"height": 0.16, "width": 0.07, "peak": 0.36, "blunt": 0.55, "tail": 0.24, "fork": 0.55,
		"dorsal": 0.13, "colors": {
			"color_top": Color(0.78, 0.12, 0.14), "color_side": Color(0.95, 0.38, 0.38),
			"color_belly": Color(1.0, 0.8, 0.78), "color_fin": Color(0.9, 0.25, 0.22),
			"color_stripe": Color(1.0, 0.85, 0.3)},
		"stripe_mode": 2, "stripe_count": 1.0, "stripe_width": 0.25, "iridescence": 0.35,
		"metallic": 0.35, "roughness": 0.35, "scale_density": 26.0,
	},
	&"grouper": {
		"name": "Каменный окунь", "kind": &"big_fish", "length": 1.25, "zones": [&"reef", &"deep"],
		"school": [1, 3], "speed": 1.6, "depth": [-40.0, -6.0], "nutrition": 1.0,
		"height": 0.15, "width": 0.11, "peak": 0.4, "blunt": 0.35, "tail": 0.2, "fork": 0.0,
		"dorsal": 0.08, "colors": {
			"color_top": Color(0.3, 0.28, 0.18), "color_side": Color(0.52, 0.46, 0.3),
			"color_belly": Color(0.82, 0.78, 0.62), "color_fin": Color(0.35, 0.3, 0.2),
			"color_stripe": Color(0.18, 0.14, 0.08)},
		"stripe_mode": 3, "stripe_count": 4.0, "stripe_width": 0.3, "iridescence": 0.0,
		"metallic": 0.0, "roughness": 0.7, "scale_density": 20.0,
	},
	&"barramundi": {
		"name": "Баррамунди", "kind": &"big_fish", "length": 1.1, "zones": [&"shallows", &"reef"],
		"school": [3, 6], "speed": 2.2, "depth": [-18.0, -1.5], "nutrition": 1.0, "textured": true,
	},
	&"lanternfish": {
		"name": "Светящийся анчоус", "kind": &"deep_fish", "length": 0.3, "zones": [&"deep"],
		"school": [14, 24], "speed": 2.4, "depth": [-62.0, -28.0], "nutrition": 0.35,
		"height": 0.11, "width": 0.07, "peak": 0.3, "blunt": 0.95, "tail": 0.22, "fork": 0.6,
		"dorsal": 0.08, "eye_scale": 1.8, "colors": {
			"color_top": Color(0.05, 0.07, 0.12), "color_side": Color(0.22, 0.26, 0.34),
			"color_belly": Color(0.45, 0.5, 0.58), "color_fin": Color(0.12, 0.14, 0.2),
			"color_stripe": Color(0.0, 0.0, 0.0)},
		"stripe_mode": 0, "iridescence": 0.4, "metallic": 0.6, "roughness": 0.3,
		"glow_color": Color(0.25, 0.85, 1.0), "glow_strength": 7.0, "photophores": 1.0,
		"scale_density": 30.0,
	},
	&"anglerfish": {
		"name": "Удильщик", "kind": &"deep_fish", "length": 1.0, "zones": [&"deep"],
		"school": [1, 2], "speed": 1.0, "depth": [-70.0, -36.0], "nutrition": 1.0, "angler": true,
		"height": 0.3, "width": 0.25, "peak": 0.3, "blunt": 0.15, "tail": 0.18, "fork": 0.0,
		"dorsal": 0.04, "eye_scale": 0.8, "colors": {
			"color_top": Color(0.06, 0.05, 0.07), "color_side": Color(0.16, 0.12, 0.14),
			"color_belly": Color(0.25, 0.2, 0.22), "color_fin": Color(0.1, 0.08, 0.1),
			"color_stripe": Color(0.3, 0.25, 0.28)},
		"stripe_mode": 4, "stripe_count": 3.0, "iridescence": 0.0, "metallic": 0.0, "roughness": 0.55,
		"glow_color": Color(0.55, 1.0, 0.75), "glow_strength": 11.0, "photophores": 0.0,
		"glow_pulse": 0.75, "scale_density": 12.0,
	},
	# --- v1.1 rare cave species (kind rare_fish: bonus score). Empty "zones": spawned only by
	# res://caves/cave_fauna.gd inside / next to the caves.
	&"ghostfin": {
		"name": "Призрачный светлопёр", "kind": &"rare_fish", "length": 0.55, "zones": [],
		"school": [8, 14], "speed": 2.1, "depth": [-70.0, -5.0], "nutrition": 1.0,
		"height": 0.13, "width": 0.05, "peak": 0.34, "blunt": 0.6, "tail": 0.34, "fork": 0.85,
		"dorsal": 0.22, "eye_scale": 1.5, "colors": {
			"color_top": Color(0.16, 0.26, 0.4), "color_side": Color(0.62, 0.8, 0.92),
			"color_belly": Color(0.9, 0.96, 1.0), "color_fin": Color(0.55, 0.85, 1.0),
			"color_stripe": Color(0.35, 1.0, 0.95)},
		"stripe_mode": 2, "stripe_count": 1.0, "stripe_width": 0.45, "iridescence": 1.0,
		"metallic": 0.55, "roughness": 0.22, "scale_density": 30.0,
		"glow_color": Color(0.3, 1.0, 0.92), "glow_strength": 3.2, "photophores": 1.0,
		"glow_stripe": 1.0, "glow_fins": 0.55, "glow_pulse": 0.35,
	},
	&"emberfin": {
		"name": "Янтарный огнепёр", "kind": &"rare_fish", "length": 0.48, "zones": [],
		"school": [8, 12], "speed": 2.0, "depth": [-70.0, -5.0], "nutrition": 1.15,
		"height": 0.2, "width": 0.06, "peak": 0.38, "blunt": 0.55, "tail": 0.3, "fork": 0.4,
		"dorsal": 0.3, "eye_scale": 1.3, "colors": {
			"color_top": Color(0.35, 0.12, 0.05), "color_side": Color(0.95, 0.5, 0.15),
			"color_belly": Color(1.0, 0.85, 0.55), "color_fin": Color(1.0, 0.6, 0.2),
			"color_stripe": Color(1.0, 0.92, 0.45)},
		"stripe_mode": 1, "stripe_count": 4.0, "stripe_width": 0.22, "iridescence": 0.5,
		"metallic": 0.4, "roughness": 0.3, "scale_density": 26.0,
		"glow_color": Color(1.0, 0.65, 0.2), "glow_strength": 3.0, "photophores": 0.0,
		"glow_stripe": 0.9, "glow_fins": 0.8, "glow_pulse": 0.4,
	},
}

static var _mesh_cache: Dictionary = {}
static var _barramundi_material: Material = null


static func get_spec(id: StringName) -> Dictionary:
	return SPECIES.get(id, SPECIES[&"sardine"])


## Species ids that may live in a zone.
static func species_for_zone(zone: StringName) -> Array:
	var out: Array = []
	for id in SPECIES:
		if zone in (SPECIES[id]["zones"] as Array):
			out.append(id)
	return out


static func get_mesh(id: StringName) -> Mesh:
	if _mesh_cache.has(id):
		return _mesh_cache[id]
	var spec := get_spec(id)
	var mesh: Mesh
	if spec.get("textured", false):
		mesh = _build_barramundi(float(spec["length"]))
		if mesh == null:
			# Fallback: procedural grouper-like shape.
			mesh = _build_fish(SPECIES[&"grouper"], float(spec["length"]))
	else:
		mesh = _build_fish(spec, float(spec["length"]))
	_mesh_cache[id] = mesh
	return mesh


static func make_material(id: StringName) -> Material:
	var spec := get_spec(id)
	if spec.get("textured", false) and _barramundi_material != null:
		return _barramundi_material
	var mat := ShaderMaterial.new()
	mat.shader = FISH_SHADER
	var s := spec
	if spec.get("textured", false):
		s = SPECIES[&"grouper"]
	mat.set_shader_parameter("body_length", float(spec["length"]))
	var cols: Dictionary = s.get("colors", {})
	for k in cols:
		mat.set_shader_parameter(k, cols[k])
	mat.set_shader_parameter("stripe_mode", int(s.get("stripe_mode", 0)))
	mat.set_shader_parameter("stripe_count", float(s.get("stripe_count", 4.0)))
	mat.set_shader_parameter("stripe_width", float(s.get("stripe_width", 0.35)))
	mat.set_shader_parameter("iridescence", float(s.get("iridescence", 0.0)))
	mat.set_shader_parameter("metallic_amount", float(s.get("metallic", 0.2)))
	mat.set_shader_parameter("roughness_amount", float(s.get("roughness", 0.45)))
	mat.set_shader_parameter("scale_density", float(s.get("scale_density", 26.0)))
	mat.set_shader_parameter("glow_color", s.get("glow_color", Color(0.3, 0.9, 1.0)))
	mat.set_shader_parameter("glow_strength", float(s.get("glow_strength", 0.0)))
	mat.set_shader_parameter("photophores", float(s.get("photophores", 0.0)))
	mat.set_shader_parameter("glow_stripe", float(s.get("glow_stripe", 0.0)))
	mat.set_shader_parameter("glow_fins", float(s.get("glow_fins", 0.0)))
	mat.set_shader_parameter("glow_pulse", float(s.get("glow_pulse", 0.0)))
	var big := float(spec["length"]) > 0.9
	mat.set_shader_parameter("wiggle_speed", 5.5 if big else 9.0)
	mat.set_shader_parameter("wiggle_amp", 0.07 if big else 0.09)
	return mat


# ------------------------------------------------------------------ procedural body

static func _body_profile(t: float, peak: float, blunt: float) -> float:
	# 0..1 thickness along the body (t: 0 nose → 1 tail base)
	if t <= peak:
		var x := t / peak
		return pow(sin(x * PI * 0.5), lerpf(0.45, 1.1, 1.0 - blunt))
	var y := (t - peak) / (1.0 - peak)
	return lerpf(1.0, 0.12, pow(y, 1.25))


static func _build_fish(spec: Dictionary, length: float) -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.use_uv2 = true
	var L := length
	var hh := float(spec.get("height", 0.12)) * L
	var hw := float(spec.get("width", 0.06)) * L
	var peak := float(spec.get("peak", 0.35))
	var blunt := float(spec.get("blunt", 0.6))
	var body_end := 0.82 # fraction of length taken by the body, the rest is the caudal fin
	var rings := 14
	var segs := 12
	var white := Color.WHITE
	# --- body (rings around the Z axis)
	mb.part = 0.0
	var start := mb.verts.size()
	for i in rings + 1:
		var t := float(i) / rings
		var z := -L * 0.5 + t * L * body_end
		var p := _body_profile(t, peak, blunt)
		var ry := maxf(hh * p, 0.002)
		var rx := maxf(hw * p, 0.002)
		# belly slightly deeper than the back → asymmetric centre
		var cy := -hh * 0.08 * p
		for j in segs + 1:
			var th := TAU * float(j) / segs # 0 = top
			var sx := sin(th)
			var cyy := cos(th)
			var pos := Vector3(rx * sx, cy + ry * cyy, z)
			var n := Vector3(sx / rx, cyy / ry, 0.0).normalized()
			# head cone normal tilt
			if t < 0.08:
				n = (n + Vector3(0, 0, -0.8)).normalized()
			var v := (1.0 - cyy) * 0.5
			mb.add_vertex(pos, n, white, Vector2(t * body_end, v))
	mb.grid(start, rings + 1, segs + 1)
	# nose cap
	var nose := mb.add_vertex(Vector3(0, -hh * 0.02, -L * 0.5 - L * 0.005), Vector3(0, 0, -1), white, Vector2(0, 0.5))
	for j in segs:
		mb.tri(nose, start + j, start + j + 1)

	var tail_z := -L * 0.5 + L * body_end
	var ped := hh * 0.12
	# --- caudal fin (vertical, forked)
	mb.part = 1.0
	var tl := float(spec.get("tail", 0.22)) * L
	var fork := float(spec.get("fork", 0.5))
	var tail_pts := [
		Vector3(0, ped, tail_z - tl * 0.05),
		Vector3(0, ped + tl * 0.9, tail_z + tl * 0.95),
		Vector3(0, ped * 0.3, tail_z + tl * (1.0 - fork * 0.55)),
		Vector3(0, -ped - tl * 0.9, tail_z + tl * 0.95),
		Vector3(0, -ped, tail_z - tl * 0.05),
	]
	_fin(mb, tail_pts, Vector3(1, 0, 0))
	# --- dorsal fin
	var dz := -L * 0.5 + L * body_end * (peak + 0.05)
	var dh := float(spec.get("dorsal", 0.12)) * L
	var top_y := hh * 0.92
	_fin(mb, [
		Vector3(0, top_y * 0.95, dz - L * 0.12),
		Vector3(0, top_y + dh, dz - L * 0.02),
		Vector3(0, top_y + dh * 0.45, dz + L * 0.16),
		Vector3(0, top_y * 0.75, dz + L * 0.24),
	], Vector3(1, 0, 0))
	# --- anal fin
	_fin(mb, [
		Vector3(0, -hh * 0.85, dz + L * 0.1),
		Vector3(0, -hh * 0.85 - dh * 0.5, dz + L * 0.2),
		Vector3(0, -hh * 0.55, dz + L * 0.3),
	], Vector3(1, 0, 0))
	# --- pectoral fins
	var pz := -L * 0.5 + L * body_end * 0.28
	for side in [-1.0, 1.0]:
		var bx: float = side * hw * 0.85
		_fin(mb, [
			Vector3(bx, -hh * 0.25, pz),
			Vector3(bx + side * L * 0.09, -hh * 0.55, pz + L * 0.1),
			Vector3(bx + side * L * 0.03, -hh * 0.35, pz + L * 0.13),
		], Vector3(0, 1, 0))
	# --- eyes
	mb.part = 2.0
	var ez := -L * 0.5 + L * body_end * 0.1
	var er := minf(hh, hw) * 0.32 * float(spec.get("eye_scale", 1.0))
	er = clampf(er, L * 0.012, L * 0.05)
	var ep := _body_profile(0.1, peak, blunt)
	for side in [-1.0, 1.0]:
		var c := Vector3(side * hw * ep * 0.85, hh * ep * 0.3, ez)
		mb.ellipsoid(Transform3D(Basis(), c), Vector3(er * 0.6, er, er), white, 5, 8)
	# --- angler lure
	if spec.get("angler", false):
		mb.part = 1.0
		var base := Vector3(0, hh * 0.85, -L * 0.36)
		var tip := Vector3(0, hh * 1.75, -L * 0.7)
		var mid := Vector3(0, hh * 2.25, -L * 0.48)
		_stalk(mb, base, mid, L * 0.013)
		_stalk(mb, mid, tip, L * 0.01)
		# glowing esca (lure bulb) with three trailing filaments
		mb.part = 3.0
		var esca := tip + Vector3(0, -L * 0.035, 0)
		mb.ellipsoid(Transform3D(Basis(), esca), Vector3(L * 0.055, L * 0.068, L * 0.055), white, 6, 8)
		for f in 3:
			var fa := (float(f) - 1.0) * 0.7
			_stalk(mb, esca + Vector3(0, -L * 0.05, 0), esca + Vector3(sin(fa) * L * 0.05, -L * 0.16, cos(fa) * L * 0.03), L * 0.005)
		# protruding lower jaw
		mb.part = 0.0
		mb.ellipsoid(Transform3D(Basis(), Vector3(0, -hh * 0.42, -L * 0.42)), Vector3(hw * 0.75, hh * 0.22, L * 0.1), white, 5, 8)
		# long fangs along both jaws
		mb.part = 1.0
		for row in 2:
			var jy := -hh * 0.08 if row == 0 else -hh * 0.3
			var dir := 1.0 if row == 1 else -1.0
			for k in 8:
				var ang := lerpf(-1.0, 1.0, float(k) / 7.0)
				var tz := -L * 0.5 + L * 0.04 + absf(ang) * L * 0.09
				var tx := sin(ang) * hw * 0.62
				var th := hh * (0.34 if k % 2 == 0 else 0.22)
				_fin(mb, [
					Vector3(tx - L * 0.011, jy, tz),
					Vector3(tx, jy + th * dir, tz - L * 0.012),
					Vector3(tx + L * 0.011, jy, tz),
				], Vector3(0, 0, -1))
	return mb.commit()


static func _fin(mb: MeshBuilder, pts: Array, normal: Vector3) -> void:
	mb.polygon(Transform3D.IDENTITY, pts, Color.WHITE, normal, false)


static func _stalk(mb: MeshBuilder, a: Vector3, b: Vector3, r: float) -> void:
	var dir := b - a
	var basis := Basis()
	var up := dir.normalized()
	var side := up.cross(Vector3.FORWARD)
	if side.length_squared() < 0.001:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	basis = Basis(side, up, side.cross(up))
	mb.cylinder(Transform3D(basis, a), dir.length(), r, r * 0.7, Color.WHITE, 5, false)


# ------------------------------------------------------------------ CC0 barramundi model

static func _build_barramundi(length: float) -> ArrayMesh:
	if not ResourceLoader.exists(BARRAMUNDI_GLB):
		return null
	var ps := load(BARRAMUNDI_GLB) as PackedScene
	if ps == null:
		return null
	var root := ps.instantiate()
	var mi := _find_mesh_instance(root)
	if mi == null or mi.mesh == null:
		root.free()
		return null
	var src: Mesh = mi.mesh
	var aabb := src.get_aabb()
	# The model's long axis is Z with its head already at -Z in mesh space (Godot forward):
	# centre it and scale it to the requested length.
	var s := length / maxf(aabb.size.z, 0.001)
	var center := aabb.get_center()
	var xf := Transform3D(Basis().scaled(Vector3.ONE * s), Vector3.ZERO) * Transform3D(Basis(), -center)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(src, 0, xf)
	var out := st.commit()
	var src_mat := src.surface_get_material(0)
	if src_mat is StandardMaterial3D:
		var sm := src_mat as StandardMaterial3D
		var mat := ShaderMaterial.new()
		mat.shader = TEXTURED_SHADER
		mat.set_shader_parameter("albedo_tex", sm.albedo_texture)
		mat.set_shader_parameter("normal_tex", sm.normal_texture)
		mat.set_shader_parameter("orm_tex", sm.roughness_texture)
		mat.set_shader_parameter("use_normal", sm.normal_texture != null)
		mat.set_shader_parameter("use_orm", sm.roughness_texture != null)
		mat.set_shader_parameter("body_length", length)
		_barramundi_material = mat
	root.free()
	return out


static func _find_mesh_instance(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r := _find_mesh_instance(c)
		if r:
			return r
	return null
