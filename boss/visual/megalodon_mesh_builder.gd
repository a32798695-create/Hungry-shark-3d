extends RefCounted
## Procedural MEGALODON geometry (original design), built once and cached.
##
## A heavy, broad-headed giant: boxy flat-topped cranium with brow ridges, SIX deep gill
## slits (real grooves + raised septa), a huge mouth with three rows of serrated teeth on
## each jaw, a tall battle-notched dorsal fin, broad pectorals, a crescent tail with a torn
## lobe, and a row of bony scutes along the back.
##
## Everything is generated for a body of LENGTH 1 in "body space" (the visual scales it):
## snout tip at z = -0.5, tail tip ≈ +0.5, +Y up, origin at the body centre, facing -Z.
##
## Vertex attributes used by res://boss/shaders/megalodon_skin.gdshader:
##   UV.x  = u, position along the body (0 snout … 1 tail)  (u = z + 0.5)
##   UV.y  = v, 0 on the back … 0.5 on the flank … 1 on the belly
##   COLOR = (fin mask, fin span 0..1, mouth-interior mask, baked ambient occlusion)
## Teeth: UV = (tooth id 0..1, height along the tooth 0 base … 1 tip).

const RING := 48
const BASE_RINGS := 86
const FIN_POINTS := 16

static var _cache: Dictionary = {}


## Returns { body, jaw, upper_teeth, lower_teeth, cavity: ArrayMesh, params: Dictionary,
##   hinge, mouth_tip, palate_front, snout_tip, dorsal_root, dorsal_tip: Vector3,
##   eyes: Array[Vector3], eye_normals: Array[Vector3], eye_radius: float,
##   harpoon: Dictionary, hooks: Array }
static func get_meshes() -> Dictionary:
	if _cache.is_empty():
		_cache = _build()
	return _cache


static func params() -> Dictionary:
	return {
		"trunk": 0.78, "peak": 0.37,
		"w": 0.104, "hu": 0.116, "hl": 0.11,
		"fpw": 0.5, "fph": 0.6, "fpl": 0.72,
		"tail_w": 0.15, "tail_h": 0.2,
		"snout_drop": 0.01, "jt0": 0.03, "jt1": 0.245,
		"eye_t": 0.118, "eye_r": 0.0088,
		# t, span, chord, tip chord, sweep, curve
		"dorsal": [0.385, 0.185, 0.17, 0.026, 0.5, 0.16],
		"dorsal2": [0.815, 0.036, 0.046, 0.01, 0.5, 0.1],
		# t, span, chord, tip chord, sweep
		"pect": [0.29, 0.235, 0.125, 0.028, 0.36],
		"pelvic": [0.62, 0.062, 0.066, 0.014, 0.5],
		"anal": [0.835, 0.034, 0.046, 0.01, 0.45],
		# upper span, lower span, chord, tip chord
		"caudal": [0.27, 0.235, 0.115, 0.02],
		"keel": 0.022,
		# Gills (u coordinates): first slit, spacing, slant per unit v, count, groove depth.
		"gill_u0": 0.212, "gill_sp": 0.019, "gill_slant": 0.022, "gills": 6, "gill_depth": 0.0055,
		"brow": 0.0045,
	}


# ------------------------------------------------------------------ profiles

static func _width(t: float, p: Dictionary) -> float:
	var peak: float = p["peak"]
	var f: float
	if t < peak:
		f = pow(sin(clampf(t / peak, 0.0, 1.0) * PI * 0.5), p["fpw"])
	else:
		var s := (t - peak) / (1.0 - peak)
		f = lerpf(1.0, p["tail_w"], pow(s, 1.1))
	return float(p["w"]) * f


static func _height_up(t: float, p: Dictionary) -> float:
	var peak: float = float(p["peak"]) - 0.02
	var f: float
	if t < peak:
		f = pow(sin(clampf(t / peak, 0.0, 1.0) * PI * 0.5), p["fph"])
	else:
		var s := (t - peak) / (1.0 - peak)
		f = lerpf(1.0, p["tail_h"], pow(s, 1.05))
	return float(p["hu"]) * f


static func _height_low(t: float, p: Dictionary) -> float:
	var peak: float = float(p["peak"]) + 0.03
	var tt := maxf(t - 0.01, 0.0)
	var f: float
	if t < peak:
		f = pow(sin(clampf(tt / peak, 0.0, 1.0) * PI * 0.5), p["fpl"])
	else:
		var s := (t - peak) / (1.0 - peak)
		f = lerpf(1.0, float(p["tail_h"]) * 0.9, pow(s, 1.0))
	return maxf(float(p["hl"]) * f, 0.002)


static func _center(t: float, p: Dictionary) -> float:
	return -float(p["snout_drop"]) * (1.0 - smoothstep(0.0, 0.25, t)) + 0.012 * smoothstep(0.7, 1.0, t)


static func _jaw_factor(t: float, p: Dictionary) -> float:
	var jt0: float = p["jt0"]
	var jt1: float = p["jt1"]
	return smoothstep(jt0, jt0 + 0.025, t) * (1.0 - smoothstep(jt1 - 0.035, jt1, t))


static func _z(t: float, p: Dictionary) -> float:
	return -0.5 + t * float(p["trunk"])


## Centre line of gill slit i at body-v (matches the skin shader).
static func gill_u(i: int, v: float, p: Dictionary) -> float:
	var dv := v - 0.42
	return float(p["gill_u0"]) + float(i) * float(p["gill_sp"]) + dv * float(p["gill_slant"]) + dv * dv * 0.03


## 0..1 vertical extent of gill slit i (the rear slits are shorter).
static func gill_band(i: int, v: float) -> float:
	var top := 0.2 + 0.012 * float(i)
	var bot := 0.63 - 0.018 * float(i)
	return smoothstep(top, top + 0.035, v) * (1.0 - smoothstep(bot - 0.035, bot, v))


## Signed radial displacement of the skin by the gill grooves / septa, and an AO factor.
static func _gill_relief(u: float, v: float, p: Dictionary) -> Vector2:
	var n: int = p["gills"]
	var sp: float = p["gill_sp"]
	var g := (u - gill_u(0, v, p)) / sp
	if g < -0.6 or g > float(n) - 0.2:
		return Vector2(0.0, 1.0)
	var i := clampi(int(round(g)), 0, n - 1)
	var dk := (u - gill_u(i, v, p)) / sp
	var band := gill_band(i, v)
	var groove := exp(-dk * dk / 0.0256)
	var septum := 0.45 * exp(-pow((dk - 0.28) / 0.2, 2.0))
	var disp := float(p["gill_depth"]) * (septum - groove) * band
	return Vector2(disp, 1.0 - 0.55 * groove * band)


## Body surface point at section t, angle theta (0 = right flank, PI/2 = back, 3PI/2 = belly).
## palate = true uses the raised underside inside the jaw zone (the roof of the mouth).
## Returns the position; `relief` adds gills / brows (AO is returned through _ring_ao()).
static func _ring_point(t: float, theta: float, p: Dictionary, palate: bool = true, relief: bool = true) -> Vector3:
	var w := _width(t, p)
	var hu := _height_up(t, p)
	var hl := _height_low(t, p)
	var ct := cos(theta)
	var st := sin(theta)
	var c := _center(t, p)
	var h := hu
	if st < 0.0:
		h = hl * (1.0 - 0.5 * _jaw_factor(t, p)) if palate else hl
	# Boxy cross-section, flat-topped head.
	var ey := 1.0
	if st >= 0.0:
		ey = lerpf(0.74, 1.0, smoothstep(0.12, 0.45, t))
	elif t < 0.3:
		ey = 0.9
	var x := w * signf(ct) * pow(absf(ct), 0.86)
	var y := c + h * signf(st) * pow(absf(st), ey)
	# Caudal keels on the peduncle.
	x += signf(ct) * float(p["keel"]) * smoothstep(0.84, 0.94, t) * pow(absf(ct), 12.0)
	var z := _z(t, p)
	if relief:
		var u := t * float(p["trunk"])
		var v := (1.0 - st) * 0.5
		var disp := _gill_relief(u, v, p).x
		# Brow ridges above the eyes.
		var et: float = float(p["eye_t"]) * float(p["trunk"]) - 0.004
		disp += float(p["brow"]) * exp(-pow((u - et) / 0.016, 2.0)) * exp(-pow((st - 0.62) / 0.16, 2.0)) * smoothstep(0.25, 0.5, absf(ct))
		if absf(disp) > 0.0:
			var out := Vector2(x, y - c)
			if out.length() > 0.0001:
				out = out.normalized() * disp
				x += out.x
				y += out.y
	return Vector3(x, y, z)


static func _ring_ao(t: float, theta: float, p: Dictionary) -> float:
	var u := t * float(p["trunk"])
	var st := sin(theta)
	var v := (1.0 - st) * 0.5
	var ao := _gill_relief(u, v, p).y
	# Mouth line (lips) and under the brow.
	ao *= 1.0 - 0.3 * _jaw_factor(t, p) * exp(-pow((v - 0.5) / 0.03, 2.0))
	var et: float = float(p["eye_t"]) * float(p["trunk"])
	ao *= 1.0 - 0.25 * exp(-pow((u - et) / 0.02, 2.0)) * exp(-pow((st - 0.4) / 0.12, 2.0))
	# Pectoral fin roots.
	var pt: float = (p["pect"] as Array)[0]
	ao *= 1.0 - 0.3 * exp(-pow((t - pt - 0.03) / 0.05, 2.0)) * exp(-pow((v - 0.64) / 0.06, 2.0))
	return clampf(ao, 0.3, 1.0)


# ------------------------------------------------------------------ mesh helper

class MB:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var outs := PackedVector3Array()
	var idx := PackedInt32Array()

	func add(pos: Vector3, uv: Vector2, col: Color, out: Vector3) -> int:
		verts.append(pos)
		uvs.append(uv)
		cols.append(col)
		outs.append(out)
		return verts.size() - 1

	## Adds a triangle, flipped if needed so its front face points along the summed
	## "outward" hints of its vertices (Godot: normal = (c - a) x (b - a)).
	func tri(a: int, b: int, c: int) -> void:
		var n := (verts[c] - verts[a]).cross(verts[b] - verts[a])
		var o := outs[a] + outs[b] + outs[c]
		idx.append(a)
		if n.dot(o) < 0.0:
			idx.append(c)
			idx.append(b)
		else:
			idx.append(b)
			idx.append(c)

	## a-b on one row, c-d on the next (a↔c, b↔d).
	func quad(a: int, b: int, c: int, d: int) -> void:
		tri(a, b, c)
		tri(b, d, c)

	func commit(smooth: bool = true) -> ArrayMesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if not smooth:
			st.set_smooth_group(-1)
		for i in verts.size():
			st.set_uv(uvs[i])
			st.set_color(cols[i])
			st.add_vertex(verts[i])
		for i in idx:
			st.add_index(i)
		st.generate_normals()
		st.generate_tangents()
		return st.commit()


static func _uv(pos: Vector3, v: float) -> Vector2:
	return Vector2(clampf(pos.z + 0.5, 0.0, 1.0), v)


# ------------------------------------------------------------------ build

static func _build() -> Dictionary:
	var p := params()
	var body := MB.new()
	_build_trunk(body, p)
	_build_fins(body, p)
	_build_scutes(body, p)
	var res := {}
	res["body"] = body.commit()
	res["params"] = p

	var jaw := MB.new()
	var jaw_info := _build_jaw(jaw, p)
	res["jaw"] = jaw.commit()
	res["hinge"] = jaw_info["hinge"]
	res["mouth_tip"] = jaw_info["tip"]

	var up := MB.new()
	var low := MB.new()
	_build_teeth(up, low, p)
	res["upper_teeth"] = up.commit(false)
	res["lower_teeth"] = low.commit(false)

	var cav := MB.new()
	_build_cavity(cav, p)
	res["cavity"] = cav.commit()

	var jt0: float = p["jt0"]
	res["palate_front"] = Vector3(0.0, _center(jt0 + 0.03, p) - _height_low(jt0 + 0.03, p) * 0.5, _z(jt0 + 0.03, p))
	res["snout_tip"] = Vector3(0.0, _center(0.0, p), -0.5)

	# Eyes: small, deep-set under the brow, looking sideways and a little forward.
	var eyes: Array[Vector3] = []
	var eye_normals: Array[Vector3] = []
	var et: float = p["eye_t"]
	for s in [1.0, -1.0]:
		var th := deg_to_rad(27.0) if s > 0.0 else PI - deg_to_rad(27.0)
		var pt := _ring_point(et, th, p, true, false)
		var axis := Vector3(0.0, _center(et, p), pt.z)
		var nrm := (pt - axis).normalized()
		eyes.append(pt - nrm * float(p["eye_r"]) * 0.35)
		eye_normals.append((nrm + Vector3(0.0, 0.0, -0.25)).normalized())
	res["eyes"] = eyes
	res["eye_normals"] = eye_normals
	res["eye_radius"] = p["eye_r"]

	var d: Array = p["dorsal"]
	var droot := _ring_point(float(d[0]), PI * 0.5, p, true, false)
	res["dorsal_root"] = droot + Vector3(0.0, 0.0, float(d[2]) * 0.3)
	res["dorsal_tip"] = droot + Vector3(0.0, 1.0, 0.12).normalized() * float(d[1]) + Vector3(0.0, 0.0, float(d[4]) * float(d[1]))

	res["harpoon"] = _harpoon_path(p)
	res["hooks"] = _hook_paths(p)
	return res


static func _ring_ts(p: Dictionary) -> PackedFloat32Array:
	var trunk: float = p["trunk"]
	var raw: Array[float] = []
	var t0 := 0.004
	for i in BASE_RINGS:
		raw.append(t0 + (1.0 - t0) * pow(float(i) / float(BASE_RINGS - 1), 1.12))
	# Extra rings through the gill zone so the grooves are real geometry.
	var n: int = p["gills"]
	var u_a := float(p["gill_u0"]) - 0.014
	var u_b := float(p["gill_u0"]) + float(n - 1) * float(p["gill_sp"]) + 0.016
	var u := u_a
	while u < u_b:
		raw.append(u / trunk)
		u += 0.0031
	raw.sort()
	var out := PackedFloat32Array()
	for t in raw:
		if out.is_empty() or t - out[out.size() - 1] > 0.0016:
			out.append(t)
	return out


static func _build_trunk(mb: MB, p: Dictionary) -> void:
	var ts := _ring_ts(p)
	var rows: Array = []
	for t in ts:
		var row := PackedInt32Array()
		var jf := _jaw_factor(t, p)
		var axis := Vector3(0.0, _center(t, p), _z(t, p))
		for j in RING:
			var th := float(j) / float(RING) * TAU
			var pos := _ring_point(t, th, p)
			var v := (1.0 - sin(th)) * 0.5
			var mouth := jf * smoothstep(0.66, 0.74, v)
			var out := pos - Vector3(0.0, axis.y, pos.z)
			row.append(mb.add(pos, _uv(pos, v), Color(0.0, 0.0, mouth, _ring_ao(t, th, p)), out))
		rows.append(row)
	for i in rows.size() - 1:
		var r0: PackedInt32Array = rows[i]
		var r1: PackedInt32Array = rows[i + 1]
		for j in RING:
			var jn := (j + 1) % RING
			mb.quad(r0[j], r0[jn], r1[j], r1[jn])
	# Blunt snout tip.
	var first: PackedInt32Array = rows[0]
	var tip_pos := Vector3(0.0, _center(0.0, p) - 0.002, -0.502)
	var tip := mb.add(tip_pos, _uv(tip_pos, 0.45), Color(0, 0, 0, 1), Vector3(0, 0, -1))
	for j in RING:
		mb.tri(tip, first[j], first[(j + 1) % RING])
	# Tail end cap (inside the caudal fin).
	var last: PackedInt32Array = rows[rows.size() - 1]
	var end_pos := Vector3(0.0, _center(1.0, p), _z(1.0, p) + 0.004)
	var endv := mb.add(end_pos, _uv(end_pos, 0.5), Color(0, 0, 0, 1), Vector3(0, 0, 1))
	for j in RING:
		mb.tri(endv, last[j], last[(j + 1) % RING])


## Airfoil fin lofted from the root (leading-edge root point) outwards.
## notches: Array of [span position 0..1, depth 0..1] bitten out of the trailing edge.
static func _add_fin(mb: MB, root: Vector3, span_dir: Vector3, chord_dir: Vector3, span: float,
		root_chord: float, tip_chord: float, sweep: float, curve: float, thick: float,
		v_top: float, v_bottom: float, sections: int = 10, notches: Array = [], fray: float = 0.0) -> void:
	span_dir = span_dir.normalized()
	chord_dir = (chord_dir - span_dir * chord_dir.dot(span_dir)).normalized()
	var side := span_dir.cross(chord_dir).normalized()
	var rows: Array = []
	var last_base := root
	var last_chord := root_chord
	for k in sections:
		var s := float(k) / float(sections)
		var chord := lerpf(root_chord, tip_chord, 1.0 - pow(1.0 - s, 1.6))
		for nt in notches:
			var na: Array = nt
			chord *= 1.0 - float(na[1]) * exp(-pow((s - float(na[0])) / 0.045, 2.0))
		chord *= 1.0 - fray * (0.5 + 0.5 * sin(s * 57.0 + 1.3)) * smoothstep(0.1, 0.3, s)
		var le := sweep * span * pow(s, 1.25) + curve * span * s * s
		var base := root + span_dir * (s * span) + chord_dir * le
		last_base = base
		last_chord = chord
		var row := PackedInt32Array()
		var ao := lerpf(0.6, 1.0, smoothstep(0.0, 0.22, s))
		for q in FIN_POINTS:
			var phi := float(q) / float(FIN_POINTS) * TAU
			var xc := 0.5 - 0.5 * cos(phi)
			var th := thick * chord * (sqrt(xc) * (1.0 - xc)) / 0.385 * 0.5 * (1.0 - 0.55 * s)
			var sgn := 1.0 if sin(phi) >= 0.0 else -1.0
			var mid := base + chord_dir * (xc * chord)
			var pos := mid + side * (th * sgn)
			var centre := base + chord_dir * (0.5 * chord)
			var out := (pos - mid) * 4.0 + (mid - centre) * 0.3
			var v := v_top if (side * sgn).y >= 0.0 else v_bottom
			if absf(sin(phi)) < 0.01:
				v = (v_top + v_bottom) * 0.5
			row.append(mb.add(pos, _uv(pos, v), Color(1.0, s, 0.0, ao), out))
		rows.append(row)
	for k in sections - 1:
		var r0: PackedInt32Array = rows[k]
		var r1: PackedInt32Array = rows[k + 1]
		for q in FIN_POINTS:
			var qn := (q + 1) % FIN_POINTS
			mb.quad(r0[q], r0[qn], r1[q], r1[qn])
	var tip_pos := last_base + span_dir * (span / float(sections) * 0.6) + chord_dir * (last_chord * 0.6)
	var tipv := mb.add(tip_pos, _uv(tip_pos, (v_top + v_bottom) * 0.5), Color(1.0, 1.0, 0.0, 1.0), span_dir)
	var lr: PackedInt32Array = rows[sections - 1]
	for q in FIN_POINTS:
		mb.tri(tipv, lr[q], lr[(q + 1) % FIN_POINTS])


static func _build_fins(mb: MB, p: Dictionary) -> void:
	# First dorsal fin: tall, falcate, two old bite notches + a frayed trailing edge.
	var d: Array = p["dorsal"]
	var droot := _ring_point(float(d[0]), PI * 0.5, p, true, false) - Vector3(0.0, 0.014, 0.0)
	_add_fin(mb, droot, Vector3(0.0, 1.0, 0.12), Vector3(0.0, 0.0, 1.0), d[1], d[2], d[3], d[4], d[5],
		0.17, 0.1, 0.1, 22, [[0.38, 0.26], [0.7, 0.2]], 0.035)
	var d2: Array = p["dorsal2"]
	var d2root := _ring_point(float(d2[0]), PI * 0.5, p, true, false) - Vector3(0.0, 0.004, 0.0)
	_add_fin(mb, d2root, Vector3(0.0, 1.0, 0.2), Vector3(0.0, 0.0, 1.0), d2[1], d2[2], d2[3], d2[4], d2[5], 0.2, 0.12, 0.12, 8)
	var an: Array = p["anal"]
	var aroot := _ring_point(float(an[0]), PI * 1.5, p, true, false) + Vector3(0.0, 0.004, 0.0)
	_add_fin(mb, aroot, Vector3(0.0, -1.0, 0.25), Vector3(0.0, 0.0, 1.0), an[1], an[2], an[3], an[4], 0.1, 0.2, 0.75, 0.75, 8)
	for sgn in [-1.0, 1.0]:
		var pe: Array = p["pect"]
		var th := -deg_to_rad(30.0) if sgn > 0.0 else PI + deg_to_rad(30.0)
		var proot := _ring_point(float(pe[0]), th, p, true, false) * Vector3(0.8, 1.0, 1.0)
		var pn: Array = [[0.55, 0.16]] if sgn > 0.0 else []
		_add_fin(mb, proot, Vector3(sgn, -0.4, 0.3), Vector3(0.0, 0.1, 1.0), pe[1], pe[2], pe[3], pe[4], 0.1,
			0.14, 0.14, 0.86, 14, pn, 0.02)
		var pv: Array = p["pelvic"]
		var vth := -deg_to_rad(62.0) if sgn > 0.0 else PI + deg_to_rad(62.0)
		var vroot := _ring_point(float(pv[0]), vth, p, true, false) * Vector3(0.8, 1.0, 1.0)
		_add_fin(mb, vroot, Vector3(sgn * 0.8, -0.6, 0.4), Vector3(0.0, 0.0, 1.0), pv[1], pv[2], pv[3], pv[4], 0.05, 0.15, 0.3, 0.8, 8)
	# Crescent caudal fin; the upper lobe has a chunk torn out.
	var cd: Array = p["caudal"]
	var ct := 0.955
	var croot := Vector3(0.0, _center(ct, p), _z(ct, p))
	var up_dir := Vector3(0.0, 0.76, 0.65)
	_add_fin(mb, croot + Vector3(0.0, _height_up(ct, p) * 0.4, -0.02), up_dir, Vector3(0.0, -0.65, 0.76),
		cd[0], cd[2], cd[3], 0.4, 0.2, 0.09, 0.2, 0.2, 20, [[0.56, 0.38]], 0.03)
	var low_dir := Vector3(0.0, -0.8, 0.6)
	_add_fin(mb, croot - Vector3(0.0, _height_low(ct, p) * 0.4, 0.02), low_dir, Vector3(0.0, 0.6, 0.8),
		cd[1], float(cd[2]) * 0.95, cd[3], 0.38, 0.16, 0.09, 0.45, 0.45, 16, [], 0.025)


## Bony scutes along the dorsal midline between the two dorsal fins.
static func _build_scutes(mb: MB, p: Dictionary) -> void:
	var n := 8
	for i in n:
		var t := lerpf(0.565, 0.79, float(i) / float(n - 1))
		var top := _ring_point(t, PI * 0.5, p, true, false)
		var s := lerpf(1.0, 0.6, float(i) / float(n - 1))
		var hgt := 0.0075 * s
		var half_w := 0.006 * s
		var half_l := 0.011 * s
		var c := top - Vector3(0.0, 0.002, 0.0)
		var pts := [
			c + Vector3(0.0, 0.0, -half_l), c + Vector3(half_w, 0.0, 0.0),
			c + Vector3(0.0, 0.0, half_l * 0.8), c + Vector3(-half_w, 0.0, 0.0),
		]
		var apex := c + Vector3(0.0, hgt, half_l * 0.35)
		for k in 4:
			var a: Vector3 = pts[k]
			var b: Vector3 = pts[(k + 1) % 4]
			var o := ((a + b) * 0.5 + apex) * 0.5 - (c + Vector3(0.0, hgt * 0.3, 0.0))
			var ia := mb.add(a, _uv(a, 0.03), Color(0.0, 0.0, 0.0, 0.85), o)
			var ib := mb.add(b, _uv(b, 0.03), Color(0.0, 0.0, 0.0, 0.85), o)
			var ic := mb.add(apex, _uv(apex, 0.0), Color(0.0, 0.0, 0.0, 1.0), o)
			mb.tri(ia, ib, ic)


## Lower jaw: outer skin + mouth floor + tongue, in body space (hinge-relative rotation
## is done by the visual's jaw pivot).
static func _build_jaw(mb: MB, p: Dictionary) -> Dictionary:
	var jt0: float = p["jt0"]
	var jt1: float = p["jt1"]
	var rows_arc: Array = []
	var rows_floor: Array = []
	const N := 18
	const ARC := 19
	const FLOOR := 9
	for i in N:
		var s := float(i) / float(N - 1)
		var t := lerpf(jt0, jt1, s)
		var wscale := 0.97 * (0.55 + 0.45 * smoothstep(0.0, 0.3, s))
		var dscale := 0.72 + 0.28 * smoothstep(0.0, 0.25, s)
		var w := _width(t, p) * wscale
		var hl := _height_low(t, p) * dscale
		var c := _center(t, p)
		var z := _z(t, p)
		var axis := Vector3(0.0, c - hl * 0.4, z)
		var arc := PackedInt32Array()
		for j in ARC:
			var th := PI + float(j) / float(ARC - 1) * PI
			var pos := Vector3(w * signf(cos(th)) * pow(absf(cos(th)), 0.86), c + hl * sin(th), z)
			var v := (1.0 - sin(th)) * 0.5
			var ao := 1.0 - 0.3 * exp(-pow((v - 0.5) / 0.04, 2.0))
			arc.append(mb.add(pos, _uv(pos, v), Color(0, 0, 0, ao), pos - axis))
		rows_arc.append(arc)
		var fl := PackedInt32Array()
		for j in FLOOR:
			var fx := lerpf(-w, w, float(j) / float(FLOOR - 1)) * 0.98
			var sag := 1.0 - pow(absf(fx) / maxf(w, 0.0001), 2.0)
			var pos := Vector3(fx, c - hl * (0.04 + 0.2 * sag), z)
			fl.append(mb.add(pos, _uv(pos, 0.9), Color(0, 0, 1, lerpf(1.0, 0.55, s)), Vector3(0, 1, 0)))
		rows_floor.append(fl)
	for i in N - 1:
		var a0: PackedInt32Array = rows_arc[i]
		var a1: PackedInt32Array = rows_arc[i + 1]
		for j in ARC - 1:
			mb.quad(a0[j], a0[j + 1], a1[j], a1[j + 1])
		var f0: PackedInt32Array = rows_floor[i]
		var f1: PackedInt32Array = rows_floor[i + 1]
		for j in FLOOR - 1:
			mb.quad(f0[j], f0[j + 1], f1[j], f1[j + 1])
	for cap in [0, N - 1]:
		var arc: PackedInt32Array = rows_arc[cap]
		var fl: PackedInt32Array = rows_floor[cap]
		var centre := Vector3.ZERO
		for j in ARC:
			centre += mb.verts[arc[j]]
		centre /= float(ARC)
		var outward := Vector3(0, 0, -1) if cap == 0 else Vector3(0, 0, 1)
		var col := Color(0, 0, 0, 1) if cap == 0 else Color(0, 0, 1, 0.5)
		var cv := mb.add(centre + outward * 0.003, _uv(centre, 0.8), col, outward)
		var ring: Array[int] = []
		for j in ARC:
			ring.append(arc[j])
		for j in range(FLOOR - 1, -1, -1):
			ring.append(fl[j])
		for j in ring.size():
			var a: int = ring[j]
			var b: int = ring[(j + 1) % ring.size()]
			var pa := mb.add(mb.verts[a], mb.uvs[a], col, outward)
			var pb := mb.add(mb.verts[b], mb.uvs[b], col, outward)
			mb.tri(cv, pa, pb)
	# Tongue: a flattened ellipsoid lying on the rear half of the floor.
	var tt := lerpf(jt0, jt1, 0.62)
	var tw := _width(tt, p) * 0.42
	var thl := _height_low(tt, p)
	var tc := Vector3(0.0, _center(tt, p) - thl * 0.16, _z(tt, p))
	_ellipsoid(mb, tc, Vector3(tw, thl * 0.12, (jt1 - jt0) * float(p["trunk"]) * 0.33), 10, 6,
		Color(0, 0, 1, 0.8), true)
	var hinge := Vector3(0.0, _center(jt1, p) - _height_low(jt1, p) * 0.15, _z(jt1, p) - 0.01)
	var tipv := Vector3(0.0, _center(jt0, p) - _height_low(jt0, p) * 0.45, _z(jt0, p) + 0.006)
	return {"hinge": hinge, "tip": tipv}


## Ellipsoid in body space (upper half only when `half`).
static func _ellipsoid(mb: MB, c: Vector3, r: Vector3, seg: int, rings: int, col: Color, half: bool = false) -> void:
	var rows: Array = []
	var lat0 := 0.0 if half else -PI * 0.5
	for i in rings + 1:
		var lat := lerpf(lat0, PI * 0.5, float(i) / float(rings))
		var row := PackedInt32Array()
		for j in seg:
			var lon := float(j) / float(seg) * TAU
			var n := Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
			var pos := c + n * r
			row.append(mb.add(pos, _uv(pos, 0.9), col, n))
		rows.append(row)
	for i in rings:
		var r0: PackedInt32Array = rows[i]
		var r1: PackedInt32Array = rows[i + 1]
		for j in seg:
			var jn := (j + 1) % seg
			mb.quad(r0[j], r0[jn], r1[j], r1[jn])


## Fake mouth interior / throat seen when the jaw opens (lifted with the head).
static func _build_cavity(mb: MB, p: Dictionary) -> void:
	var jt0: float = p["jt0"]
	var jt1: float = p["jt1"]
	var tm := (jt0 + jt1) * 0.5 + 0.02
	var wm := _width(tm, p)
	var hlm := _height_low(tm, p)
	var c := Vector3(0.0, _center(tm, p) - hlm * 0.34, _z(tm, p) + 0.008)
	_ellipsoid(mb, c, Vector3(wm * 0.8, hlm * 0.6, (jt1 - jt0) * float(p["trunk"]) * 0.56), 18, 10, Color(0, 0, 1, 1))


## Serrated triangular blade. `bend` = direction the tip curls towards (into the mouth).
static func _add_blade(mb: MB, base: Vector3, dir: Vector3, along: Vector3, bend: Vector3,
		width: float, height: float, curl: float, id: float) -> void:
	dir = dir.normalized()
	along = (along - dir * along.dot(dir)).normalized()
	var inward := dir.cross(along).normalized()
	var th := width * 0.17
	const SERR := 3
	# Outline in (a = across, h = up) coordinates: left base → serrated edge → tip → right base.
	var outline: Array[Vector2] = [Vector2(-0.5, 0.0)]
	for k in range(1, SERR + 1):
		var f := float(k) / float(SERR + 1)
		var a := -0.5 * (1.0 - f) - 0.06 * sin(PI * f) - (0.035 if k % 2 == 1 else 0.0)
		outline.append(Vector2(a, f))
	outline.append(Vector2(0.0, 1.0))
	for k in range(SERR, 0, -1):
		var f := float(k) / float(SERR + 1)
		var a := 0.5 * (1.0 - f) + 0.06 * sin(PI * f) + (0.035 if k % 2 == 1 else 0.0)
		outline.append(Vector2(a, f))
	outline.append(Vector2(0.5, 0.0))
	var n := outline.size()
	var front := PackedVector3Array()
	var back := PackedVector3Array()
	for k in n:
		var o: Vector2 = outline[k]
		var h := o.y
		var mid := base + along * (o.x * width) + dir * (h * height) + bend.normalized() * (curl * height * h * h)
		var tk := th * (1.0 - h * 0.9)
		front.append(mid + inward * tk)
		back.append(mid - inward * tk)
	var cf := base + dir * (height * 0.3) + bend.normalized() * (curl * height * 0.09)
	var col := Color(0, 0, 0, 1)
	for face in 2:
		var pts: PackedVector3Array = front if face == 0 else back
		var o: Vector3 = inward if face == 0 else -inward
		var ci := mb.add(cf + o * th * 0.75, Vector2(id, 0.3), col, o)
		var ids := PackedInt32Array()
		for k in n:
			ids.append(mb.add(pts[k], Vector2(id, outline[k].y), col, o))
		for k in n - 1:
			mb.tri(ci, ids[k], ids[k + 1])
		mb.tri(ci, ids[n - 1], ids[0])
	for k in n - 1:
		var e: Vector2 = (outline[k] + outline[k + 1]) * 0.5
		var o := (along * e.x + dir * (e.y - 0.3)).normalized()
		var a0 := mb.add(front[k], Vector2(id, outline[k].y), col, o)
		var a1 := mb.add(front[k + 1], Vector2(id, outline[k + 1].y), col, o)
		var b0 := mb.add(back[k], Vector2(id, outline[k].y), col, o)
		var b1 := mb.add(back[k + 1], Vector2(id, outline[k + 1].y), col, o)
		mb.quad(a0, a1, b0, b1)


static func _build_teeth(up: MB, low: MB, p: Dictionary) -> void:
	var jt0: float = p["jt0"]
	var jt1: float = p["jt1"]
	var insets_u := [0.93, 0.84, 0.75]
	var sizes_u := [1.0, 0.72, 0.5]
	var counts := [14, 12, 10]
	var folds := [0.05, 0.55, 0.95]
	var tooth_id := 0
	for row in 3:
		var count: int = counts[row]
		# Upper rows: along the palate rim, pointing down (back rows folded towards the throat).
		var ups: Array[Vector3] = []
		var sizes: Array[float] = []
		for k in range(-count, count + 1):
			var s := float(k) / float(count)
			var a := absf(s)
			var tu := jt0 + 0.014 + float(row) * 0.01 + pow(a, 1.2) * (jt1 - 0.06 - jt0 - float(row) * 0.012)
			var ang := PI * 1.5 + signf(s) * (PI * 0.5 - 0.32) * minf(1.0, a * 2.4)
			var rim := _ring_point(tu, ang, p, true, false)
			rim.x *= float(insets_u[row])
			rim.y += 0.0025 + float(row) * 0.0045
			ups.append(rim)
			sizes.append((0.021 - 0.009 * a) * float(sizes_u[row]))
		for i in ups.size():
			var prev: Vector3 = ups[maxi(i - 1, 0)]
			var nxt: Vector3 = ups[mini(i + 1, ups.size() - 1)]
			var along := nxt - prev
			var rim: Vector3 = ups[i]
			var dir := Vector3(-rim.x * 1.4, -1.0, 0.04).normalized()
			var f: float = folds[row]
			dir = (dir * cos(f) + Vector3(0.0, 0.0, 1.0) * sin(f)).normalized()
			var bend := Vector3(-rim.x * 3.0, 0.0, 1.0)
			tooth_id += 1
			_add_blade(up, rim, dir, along, bend, sizes[i] * 0.82, sizes[i], 0.16 + float(row) * 0.1, fmod(float(tooth_id) * 0.618, 1.0))
		# Lower rows: along the jaw floor rim, pointing up; narrower grasping teeth.
		var lows: Array[Vector3] = []
		var lsizes: Array[float] = []
		var insets_l := [0.88, 0.79, 0.7]
		var sizes_l := [0.95, 0.68, 0.48]
		for k in range(-count, count + 1):
			var s := float(k) / float(count)
			var a := absf(s)
			var tl := jt0 + 0.022 + float(row) * 0.01 + pow(a, 1.2) * (jt1 - 0.075 - jt0 - float(row) * 0.012)
			var sj := clampf((tl - jt0) / (jt1 - jt0), 0.0, 1.0)
			var wj := _width(tl, p) * 0.97 * (0.55 + 0.45 * smoothstep(0.0, 0.3, sj))
			var hlj := _height_low(tl, p) * (0.72 + 0.28 * smoothstep(0.0, 0.25, sj))
			var lx := signf(s) * wj * 0.88 * float(insets_l[row]) * minf(1.0, a * 2.2)
			lows.append(Vector3(lx, _center(tl, p) - hlj * (0.05 + 0.05 * float(row)), _z(tl, p)))
			lsizes.append((0.02 - 0.008 * a) * float(sizes_l[row]))
		for i in lows.size():
			var prev: Vector3 = lows[maxi(i - 1, 0)]
			var nxt: Vector3 = lows[mini(i + 1, lows.size() - 1)]
			var along := nxt - prev
			var lpos: Vector3 = lows[i]
			var dir := Vector3(lpos.x * 1.2, 1.0, -0.08).normalized()
			var f: float = folds[row]
			dir = (dir * cos(f) + Vector3(0.0, 0.0, 1.0) * sin(f)).normalized()
			var bend := Vector3(-lpos.x * 3.0, 0.0, 1.0)
			tooth_id += 1
			_add_blade(low, lpos, dir, along, bend, lsizes[i] * 0.62, lsizes[i], 0.2 + float(row) * 0.1, fmod(float(tooth_id) * 0.618, 1.0))


# ------------------------------------------------------------------ battle relics

## Broken harpoon embedded behind the right pectoral fin + a frayed trailing line.
static func _harpoon_path(p: Dictionary) -> Dictionary:
	var t := 0.425
	var th := deg_to_rad(34.0)
	var anchor := _ring_point(t, th, p, true, false)
	var axis := Vector3(0.0, _center(t, p), anchor.z)
	var nrm := (anchor - axis).normalized()
	var dir := (nrm * 0.72 + Vector3(0.0, 0.22, 0.62)).normalized()
	var shaft := PackedVector3Array([anchor - dir * 0.012, anchor + dir * 0.034, anchor + dir * 0.068])
	var end := anchor + dir * 0.068
	var rope := PackedVector3Array()
	for i in 7:
		var k := float(i) / 6.0
		rope.append(end + Vector3(0.004 * sin(k * 5.0), -0.022 * k * k - 0.006 * k, 0.07 * k))
	return {"shaft": shaft, "rope": rope, "anchor": anchor, "dir": dir}


## Rusty hooks with broken line near the left corner of the mouth (head pivot space = body space).
static func _hook_paths(p: Dictionary) -> Array:
	var out: Array = []
	var specs := [[0.15, PI - 0.22], [0.175, PI - 0.3]]
	for sp in specs:
		var arr: Array = sp
		var t: float = arr[0]
		var anchor := _ring_point(t, float(arr[1]), p, true, false)
		var down := Vector3(-0.25, -1.0, 0.1).normalized()
		var pts := PackedVector3Array()
		# Shank out of the skin, then the J bend.
		pts.append(anchor + Vector3(0.002, 0.0, 0.0))
		pts.append(anchor + Vector3(-0.004, -0.004, 0.0))
		pts.append(anchor + Vector3(-0.007, -0.010, 0.001))
		for i in 6:
			var a := PI * float(i) / 5.0
			pts.append(anchor + Vector3(-0.007, -0.010, 0.001) + Vector3(-0.0025 * sin(a), -0.0035 * sin(a) - 0.0025 * (1.0 - cos(a)) * 0.2, -0.0035 * (1.0 - cos(a))))
		var line := PackedVector3Array()
		for i in 5:
			var k := float(i) / 4.0
			line.append(anchor + Vector3(-0.004, -0.004, 0.0) + down * (0.03 * k) + Vector3(0.0, 0.0, 0.012 * k * k))
		out.append({"hook": pts, "line": line})
	return out


## Tube along a polyline (radius may taper with `radius_end`).
static func tube(points: PackedVector3Array, radius: float, radius_end: float = -1.0, sides: int = 6) -> ArrayMesh:
	var mb := MB.new()
	if radius_end < 0.0:
		radius_end = radius
	var rows: Array = []
	var n := points.size()
	var ref := Vector3.UP
	for i in n:
		var fwd: Vector3
		if i == 0:
			fwd = points[1] - points[0]
		elif i == n - 1:
			fwd = points[n - 1] - points[n - 2]
		else:
			fwd = points[i + 1] - points[i - 1]
		fwd = fwd.normalized()
		if absf(fwd.dot(ref)) > 0.95:
			ref = Vector3.RIGHT
		var s1 := fwd.cross(ref).normalized()
		var s2 := fwd.cross(s1).normalized()
		var r := lerpf(radius, radius_end, float(i) / float(maxi(n - 1, 1)))
		var row := PackedInt32Array()
		for j in sides:
			var a := float(j) / float(sides) * TAU
			var o := s1 * cos(a) + s2 * sin(a)
			row.append(mb.add(points[i] + o * r, Vector2(float(i) / float(n), float(j) / float(sides)), Color(1, 1, 1, 1), o))
		rows.append(row)
	for i in n - 1:
		var r0: PackedInt32Array = rows[i]
		var r1: PackedInt32Array = rows[i + 1]
		for j in sides:
			var jn := (j + 1) % sides
			mb.quad(r0[j], r0[jn], r1[j], r1[jn])
	for end in [0, n - 1]:
		var row: PackedInt32Array = rows[end]
		var dirv: Vector3 = (points[0] - points[1]) if end == 0 else (points[n - 1] - points[n - 2])
		var c := mb.add(points[end], Vector2.ZERO, Color(1, 1, 1, 1), dirv)
		for j in sides:
			mb.tri(c, row[j], row[(j + 1) % sides])
	return mb.commit()
