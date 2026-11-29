extends RefCounted
## Procedural shark geometry, built once per species and cached.
##
## Everything is generated for a body of LENGTH 1 in "body space":
## snout tip at z = -0.5, tail tip at z ≈ +0.5, +Y up, origin at the body centre.
## The visual node scales the model by the real body length.
##
## Vertex attributes used by res://player/shaders/shark_skin.gdshader:
##   UV.x  = u, normalised position along the body (0 snout … 1 tail)
##   UV.y  = v, 0 on the back … 0.5 on the flank … 1 on the belly
##   COLOR = (fin mask, fin span 0..1, mouth-interior mask, 1)

const RING := 32
const RINGS := 64
const FIN_SECTIONS := 9
const FIN_POINTS := 16

static var _cache: Dictionary = {}


## Returns { body, jaw, upper_teeth, lower_teeth: ArrayMesh, hinge, mouth_tip: Vector3,
##           eyes: Array[Vector3], eye_radius: float, cavity_center, cavity_size: Vector3, params }
static func get_meshes(species: StringName) -> Dictionary:
	if not _cache.has(species):
		_cache[species] = _build(species)
	return _cache[species]


static func params_for(species: StringName) -> Dictionary:
	var p := {
		"trunk": 0.77, "peak": 0.36,
		"w": 0.082, "hu": 0.098, "hl": 0.09,
		"fpw": 0.62, "fph": 0.78, "fpl": 0.9,
		"tail_w": 0.17, "tail_h": 0.26,
		"snout_drop": 0.012, "jt0": 0.05, "jt1": 0.205,
		"hammer": 0.0, "eye_t": 0.13, "eye_r": 0.0105,
		"dorsal": [0.40, 0.15, 0.145, 0.022, 0.55, 0.22],   # t, span, chord, tip chord, sweep, curve
		"dorsal2": [0.83, 0.03, 0.04, 0.008, 0.5, 0.1],
		"pect": [0.285, 0.2, 0.105, 0.022, 0.42],           # t, span, chord, tip chord, sweep
		"pelvic": [0.63, 0.055, 0.06, 0.012, 0.5],
		"anal": [0.845, 0.03, 0.04, 0.008, 0.45],
		"caudal": [0.245, 0.205, 0.1, 0.016],               # upper span, lower span, chord, tip chord
		"keel": 0.018,
	}
	match species:
		&"tiger":
			p["w"] = 0.086
			p["hu"] = 0.094
			p["hl"] = 0.086
			p["fpw"] = 0.45
			p["fph"] = 0.62
			p["peak"] = 0.33
			p["snout_drop"] = 0.006
			p["jt0"] = 0.04
			p["jt1"] = 0.19
			p["eye_t"] = 0.11
			p["dorsal"] = [0.39, 0.12, 0.13, 0.02, 0.5, 0.15]
			p["pect"] = [0.27, 0.17, 0.1, 0.022, 0.4]
			p["caudal"] = [0.27, 0.12, 0.09, 0.014]
			p["keel"] = 0.006
		&"hammerhead":
			p["w"] = 0.07
			p["hu"] = 0.09
			p["hl"] = 0.082
			p["fpw"] = 0.7
			p["peak"] = 0.36
			p["hammer"] = 0.125
			p["jt0"] = 0.1
			p["jt1"] = 0.21
			p["eye_t"] = 0.06
			p["dorsal"] = [0.37, 0.19, 0.13, 0.018, 0.45, 0.32]
			p["pect"] = [0.27, 0.15, 0.09, 0.02, 0.45]
			p["caudal"] = [0.27, 0.12, 0.09, 0.014]
			p["keel"] = 0.004
		&"mako":
			p["w"] = 0.068
			p["hu"] = 0.085
			p["hl"] = 0.078
			p["fpw"] = 0.85
			p["fph"] = 0.95
			p["fpl"] = 1.05
			p["peak"] = 0.38
			p["tail_w"] = 0.15
			p["tail_h"] = 0.22
			p["snout_drop"] = 0.008
			p["jt0"] = 0.055
			p["jt1"] = 0.2
			p["eye_t"] = 0.125
			p["eye_r"] = 0.0125
			p["dorsal"] = [0.41, 0.13, 0.13, 0.02, 0.5, 0.12]
			p["pect"] = [0.29, 0.17, 0.085, 0.02, 0.45]
			p["caudal"] = [0.26, 0.235, 0.09, 0.014]
			p["keel"] = 0.022
	return p


# ------------------------------------------------------------------ profiles

static func _width(t: float, p: Dictionary) -> float:
	var peak: float = p["peak"]
	var f: float
	if t < peak:
		f = pow(sin(clampf(t / peak, 0.0, 1.0) * PI * 0.5), p["fpw"])
	else:
		var s := (t - peak) / (1.0 - peak)
		f = lerpf(1.0, p["tail_w"], pow(s, 1.15))
	return float(p["w"]) * f


static func _height_up(t: float, p: Dictionary) -> float:
	var peak: float = float(p["peak"]) - 0.02
	var f: float
	if t < peak:
		f = pow(sin(clampf(t / peak, 0.0, 1.0) * PI * 0.5), p["fph"])
	else:
		var s := (t - peak) / (1.0 - peak)
		f = lerpf(1.0, p["tail_h"], pow(s, 1.1))
	return float(p["hu"]) * f


static func _height_low(t: float, p: Dictionary) -> float:
	var peak: float = float(p["peak"]) + 0.03
	var tt := maxf(t - 0.012, 0.0)
	var f: float
	if t < peak:
		f = pow(sin(clampf(tt / peak, 0.0, 1.0) * PI * 0.5), p["fpl"])
	else:
		var s := (t - peak) / (1.0 - peak)
		f = lerpf(1.0, float(p["tail_h"]) * 0.9, pow(s, 1.0))
	return maxf(float(p["hl"]) * f, 0.0015)


static func _center(t: float, p: Dictionary) -> float:
	return -float(p["snout_drop"]) * (1.0 - smoothstep(0.0, 0.25, t)) + 0.012 * smoothstep(0.7, 1.0, t)


static func _jaw_factor(t: float, p: Dictionary) -> float:
	var jt0: float = p["jt0"]
	var jt1: float = p["jt1"]
	return smoothstep(jt0, jt0 + 0.025, t) * (1.0 - smoothstep(jt1 - 0.035, jt1, t))


static func _z(t: float, p: Dictionary) -> float:
	return -0.5 + t * float(p["trunk"])


static func _hammer_factor(t: float, p: Dictionary) -> float:
	if float(p["hammer"]) <= 0.0:
		return 0.0
	return 1.0 - smoothstep(0.065, 0.13, t)


## Body surface point at section t, angle theta (0 = right flank, PI/2 = back, 3PI/2 = belly).
## palate = true uses the raised underside inside the jaw zone (the roof of the mouth).
static func _ring_point(t: float, theta: float, p: Dictionary, palate: bool = true) -> Vector3:
	var w := _width(t, p)
	var hu := _height_up(t, p)
	var hl := _height_low(t, p)
	var hf := _hammer_factor(t, p)
	if hf > 0.0:
		var hw: float = p["hammer"]
		w = lerpf(w, maxf(w, hw * (0.75 + 0.25 * smoothstep(0.0, 0.03, t))), hf)
		hu = lerpf(hu, minf(hu, 0.026), hf * 0.92)
		hl = lerpf(hl, minf(hl, 0.02), hf * 0.92)
	var ct := cos(theta)
	var st := sin(theta)
	var c := _center(t, p)
	var h := hu
	if st < 0.0:
		h = hl * (1.0 - 0.5 * _jaw_factor(t, p)) if palate else hl
	var ey := 1.0 if (st >= 0.0 or t > 0.3) else 0.88
	var x := w * signf(ct) * pow(absf(ct), 0.92)
	var y := c + h * signf(st) * pow(absf(st), ey)
	# Caudal keels on the peduncle.
	x += signf(ct) * float(p["keel"]) * smoothstep(0.84, 0.94, t) * pow(absf(ct), 12.0)
	var z := _z(t, p)
	if hf > 0.0:
		z += hf * 0.05 * pow(absf(x) / maxf(float(p["hammer"]), 0.001), 2.0)
	return Vector3(x, y, z)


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

	## Adds a triangle, flipping it if needed so that its front face points along the
	## summed "outward" hints of its vertices (Godot: normal = (c - a) x (b - a)).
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


# ------------------------------------------------------------------ build

static func _uv(pos: Vector3, v: float) -> Vector2:
	return Vector2(clampf(pos.z + 0.5, 0.0, 1.0), v)


static func _build(species: StringName) -> Dictionary:
	var p := params_for(species)
	var body := MB.new()
	_build_trunk(body, p)
	_build_fins(body, p)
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

	# Eyes
	var eyes: Array[Vector3] = []
	if float(p["hammer"]) > 0.0:
		for s in [-1.0, 1.0]:
			var tip := _ring_point(float(p["eye_t"]), 0.0 if s > 0.0 else PI, p)
			eyes.append(tip + Vector3(s * 0.002, 0.004, 0.0))
	else:
		var et: float = p["eye_t"]
		for s in [-1.0, 1.0]:
			var th := deg_to_rad(24.0) if s > 0.0 else PI - deg_to_rad(24.0)
			var pt := _ring_point(et, th, p)
			eyes.append(pt * Vector3(0.96, 1.0, 1.0))
	res["eyes"] = eyes
	res["eye_radius"] = p["eye_r"]

	# Mouth cavity (dark interior seen when the jaw opens).
	var jt0: float = p["jt0"]
	var jt1: float = p["jt1"]
	var tm := (jt0 + jt1) * 0.5 + 0.01
	var wm := _width(tm, p)
	var hlm := _height_low(tm, p)
	res["cavity_center"] = Vector3(0.0, _center(tm, p) - hlm * 0.28, _z(tm, p))
	res["cavity_size"] = Vector3(wm * 0.78, hlm * 0.5, (jt1 - jt0) * float(p["trunk"]) * 0.48)
	return res


static func _build_trunk(mb: MB, p: Dictionary) -> void:
	var t0 := 0.004
	var rows: Array = []
	for i in RINGS:
		var t := t0 + (1.0 - t0) * pow(float(i) / float(RINGS - 1), 1.18)
		var row := PackedInt32Array()
		var jf := _jaw_factor(t, p)
		var axis := Vector3(0.0, _center(t, p), _z(t, p))
		for j in RING:
			var th := float(j) / float(RING) * TAU
			var pos := _ring_point(t, th, p)
			var v := (1.0 - sin(th)) * 0.5
			var mouth := jf * smoothstep(0.66, 0.74, v)
			var out := pos - Vector3(0.0, axis.y, pos.z)
			row.append(mb.add(pos, _uv(pos, v), Color(0.0, 0.0, mouth, 1.0), out))
		rows.append(row)
	for i in RINGS - 1:
		var r0: PackedInt32Array = rows[i]
		var r1: PackedInt32Array = rows[i + 1]
		for j in RING:
			var jn := (j + 1) % RING
			mb.quad(r0[j], r0[jn], r1[j], r1[jn])
	# Snout tip.
	var first: PackedInt32Array = rows[0]
	var tip_pos := Vector3(0.0, _center(0.0, p) - 0.002, -0.5 - (0.0 if float(p["hammer"]) > 0.0 else 0.002))
	var tip := mb.add(tip_pos, _uv(tip_pos, 0.45), Color(0, 0, 0, 1), Vector3(0, 0, -1))
	for j in RING:
		mb.tri(tip, first[j], first[(j + 1) % RING])
	# Tail end cap (inside the caudal fin).
	var last: PackedInt32Array = rows[RINGS - 1]
	var end_pos := Vector3(0.0, _center(1.0, p), _z(1.0, p) + 0.004)
	var endv := mb.add(end_pos, _uv(end_pos, 0.5), Color(0, 0, 0, 1), Vector3(0, 0, 1))
	for j in RING:
		mb.tri(endv, last[j], last[(j + 1) % RING])


## Generic airfoil fin lofted from the root (leading-edge root point) outwards.
static func _add_fin(mb: MB, root: Vector3, span_dir: Vector3, chord_dir: Vector3, span: float,
		root_chord: float, tip_chord: float, sweep: float, curve: float, thick: float,
		v_top: float, v_bottom: float) -> void:
	span_dir = span_dir.normalized()
	chord_dir = (chord_dir - span_dir * chord_dir.dot(span_dir)).normalized()
	var side := span_dir.cross(chord_dir).normalized()
	var rows: Array = []
	var last_base := root
	var last_chord := root_chord
	for k in FIN_SECTIONS:
		var s := float(k) / float(FIN_SECTIONS)
		var chord := lerpf(root_chord, tip_chord, 1.0 - pow(1.0 - s, 1.6))
		var le := sweep * span * pow(s, 1.25) + curve * span * s * s
		var base := root + span_dir * (s * span) + chord_dir * le
		last_base = base
		last_chord = chord
		var row := PackedInt32Array()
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
			row.append(mb.add(pos, _uv(pos, v), Color(1.0, s, 0.0, 1.0), out))
		rows.append(row)
	for k in FIN_SECTIONS - 1:
		var r0: PackedInt32Array = rows[k]
		var r1: PackedInt32Array = rows[k + 1]
		for q in FIN_POINTS:
			var qn := (q + 1) % FIN_POINTS
			mb.quad(r0[q], r0[qn], r1[q], r1[qn])
	# Close the tip.
	var tip_pos := last_base + span_dir * (span / float(FIN_SECTIONS) * 0.6) + chord_dir * (last_chord * 0.6)
	var tipv := mb.add(tip_pos, _uv(tip_pos, (v_top + v_bottom) * 0.5), Color(1.0, 1.0, 0.0, 1.0), span_dir)
	var lr: PackedInt32Array = rows[FIN_SECTIONS - 1]
	for q in FIN_POINTS:
		mb.tri(tipv, lr[q], lr[(q + 1) % FIN_POINTS])


static func _build_fins(mb: MB, p: Dictionary) -> void:
	# First dorsal fin.
	var d: Array = p["dorsal"]
	var dt: float = d[0]
	var droot := _ring_point(dt, PI * 0.5, p) - Vector3(0.0, 0.012, 0.0)
	_add_fin(mb, droot, Vector3(0.0, 1.0, 0.12), Vector3(0.0, 0.0, 1.0), d[1], d[2], d[3], d[4], d[5], 0.16, 0.1, 0.1)
	# Second dorsal fin.
	var d2: Array = p["dorsal2"]
	var d2root := _ring_point(d2[0], PI * 0.5, p) - Vector3(0.0, 0.004, 0.0)
	_add_fin(mb, d2root, Vector3(0.0, 1.0, 0.2), Vector3(0.0, 0.0, 1.0), d2[1], d2[2], d2[3], d2[4], d2[5], 0.2, 0.12, 0.12)
	# Anal fin.
	var an: Array = p["anal"]
	var aroot := _ring_point(an[0], PI * 1.5, p) + Vector3(0.0, 0.004, 0.0)
	_add_fin(mb, aroot, Vector3(0.0, -1.0, 0.25), Vector3(0.0, 0.0, 1.0), an[1], an[2], an[3], an[4], 0.1, 0.2, 0.75, 0.75)
	for sgn in [-1.0, 1.0]:
		# Pectoral fins: long, swept, angled down.
		var pe: Array = p["pect"]
		var pt: float = pe[0]
		var th := -deg_to_rad(28.0) if sgn > 0.0 else PI + deg_to_rad(28.0)
		var proot := _ring_point(pt, th, p) * Vector3(0.82, 1.0, 1.0)
		_add_fin(mb, proot, Vector3(sgn, -0.42, 0.32), Vector3(0.0, 0.1, 1.0), pe[1], pe[2], pe[3], pe[4], 0.1, 0.13, 0.14, 0.86)
		# Pelvic fins.
		var pv: Array = p["pelvic"]
		var vth := -deg_to_rad(62.0) if sgn > 0.0 else PI + deg_to_rad(62.0)
		var vroot := _ring_point(pv[0], vth, p) * Vector3(0.8, 1.0, 1.0)
		_add_fin(mb, vroot, Vector3(sgn * 0.8, -0.6, 0.4), Vector3(0.0, 0.0, 1.0), pv[1], pv[2], pv[3], pv[4], 0.05, 0.15, 0.3, 0.8)
	# Caudal fin: heterocercal / lunate, two lobes from the peduncle.
	var cd: Array = p["caudal"]
	var ct := 0.955
	var croot := Vector3(0.0, _center(ct, p), _z(ct, p))
	var up_dir := Vector3(0.0, 0.74, 0.67)
	_add_fin(mb, croot + Vector3(0.0, _height_up(ct, p) * 0.4, -0.02), up_dir, Vector3(0.0, -0.67, 0.74),
		cd[0], cd[2], cd[3], 0.42, 0.18, 0.09, 0.2, 0.2)
	var low_dir := Vector3(0.0, -0.78, 0.62)
	_add_fin(mb, croot - Vector3(0.0, _height_low(ct, p) * 0.4, 0.02), low_dir, Vector3(0.0, 0.62, 0.78),
		cd[1], float(cd[2]) * 0.92, cd[3], 0.4, 0.14, 0.09, 0.45, 0.45)


## Lower jaw: outer skin (lower half-ellipse) + mouth floor, in body space.
static func _build_jaw(mb: MB, p: Dictionary) -> Dictionary:
	var jt0: float = p["jt0"]
	var jt1: float = p["jt1"]
	var rows_arc: Array = []
	var rows_floor: Array = []
	const N := 14
	const ARC := 15
	const FLOOR := 7
	var front_pts: Array[int] = []
	for i in N:
		var s := float(i) / float(N - 1)
		var t := lerpf(jt0, jt1, s)
		var wscale := 0.965 * (0.5 + 0.5 * smoothstep(0.0, 0.32, s))
		var dscale := 0.7 + 0.3 * smoothstep(0.0, 0.25, s)
		var w := _width(t, p) * wscale
		var hl := _height_low(t, p) * dscale
		var c := _center(t, p)
		var z := _z(t, p)
		var hf := _hammer_factor(t, p)
		if hf > 0.0:
			w = lerpf(w, w * 1.6, hf)
		var axis := Vector3(0.0, c - hl * 0.4, z)
		var arc := PackedInt32Array()
		for j in ARC:
			var th := PI + float(j) / float(ARC - 1) * PI
			var pos := Vector3(w * signf(cos(th)) * pow(absf(cos(th)), 0.92), c + hl * sin(th), z)
			var v := (1.0 - sin(th)) * 0.5
			arc.append(mb.add(pos, _uv(pos, v), Color(0, 0, 0, 1), pos - axis))
		rows_arc.append(arc)
		var fl := PackedInt32Array()
		for j in FLOOR:
			var fx := lerpf(-w, w, float(j) / float(FLOOR - 1)) * 0.98
			var sag := 1.0 - pow(absf(fx) / maxf(w, 0.0001), 2.0)
			var pos := Vector3(fx, c - hl * (0.04 + 0.18 * sag), z)
			fl.append(mb.add(pos, _uv(pos, 0.9), Color(0, 0, 1, 1), Vector3(0, 1, 0)))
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
	# Front (chin) cap and back (throat) cap.
	for cap in [0, N - 1]:
		var arc: PackedInt32Array = rows_arc[cap]
		var fl: PackedInt32Array = rows_floor[cap]
		var centre := Vector3.ZERO
		for j in ARC:
			centre += mb.verts[arc[j]]
		centre /= float(ARC)
		var outward := Vector3(0, 0, -1) if cap == 0 else Vector3(0, 0, 1)
		var col := Color(0, 0, 0, 1) if cap == 0 else Color(0, 0, 1, 1)
		var cv := mb.add(centre + outward * 0.003, _uv(centre, 0.8), col, outward)
		var ring: Array[int] = []
		for j in ARC:
			ring.append(arc[j])
		for j in range(FLOOR - 1, -1, -1):
			ring.append(fl[j])
		for j in ring.size():
			var a: int = ring[j]
			var b: int = ring[(j + 1) % ring.size()]
			# Duplicate verts for the cap so the colour does not bleed.
			var pa := mb.add(mb.verts[a], mb.uvs[a], col, outward)
			var pb := mb.add(mb.verts[b], mb.uvs[b], col, outward)
			mb.tri(cv, pa, pb)
	var hinge := Vector3(0.0, _center(jt1, p) - _height_low(jt1, p) * 0.15, _z(jt1, p) - 0.01)
	var tipv := Vector3(0.0, _center(jt0, p) - _height_low(jt0, p) * 0.5, _z(jt0, p) + 0.005)
	return {"hinge": hinge, "tip": tipv}


static func _add_tooth(mb: MB, base: Vector3, dir: Vector3, along: Vector3, width: float, height: float) -> void:
	dir = dir.normalized()
	along = (along - dir * along.dot(dir)).normalized()
	var inward := dir.cross(along).normalized()
	var l := base - along * width * 0.5
	var r := base + along * width * 0.5
	var b := base + inward * width * 0.35
	# Serrated, slightly curved triangular tooth.
	var tip := base + dir * height + inward * height * 0.12
	var centre := (l + r + b + tip) * 0.25
	var col := Color(0, 0, 0, 1)
	for face in [[l, r, tip], [r, b, tip], [b, l, tip]]:
		var fc: Vector3 = (face[0] + face[1] + face[2]) / 3.0
		var o: Vector3 = fc - centre
		var i0 := mb.add(face[0], Vector2(0, 0), col, o)
		var i1 := mb.add(face[1], Vector2(1, 0), col, o)
		var i2 := mb.add(face[2], Vector2(0.5, 1), col, o)
		mb.tri(i0, i1, i2)


static func _build_teeth(up: MB, low: MB, p: Dictionary) -> void:
	var jt0: float = p["jt0"]
	var jt1: float = p["jt1"]
	var count := 13
	for row in 2:
		var inset := 0.92 if row == 0 else 0.8
		var size_k := 1.0 if row == 0 else 0.7
		for k in range(-count, count + 1):
			var s := float(k) / float(count)
			var a := absf(s)
			# Upper teeth along the palate rim, pointing down.
			var tu := jt0 + 0.012 + pow(a, 1.25) * (jt1 - 0.055 - jt0)
			var ang := PI * 1.5 + signf(s) * (PI * 0.5 - 0.3) * minf(1.0, a * 2.6)
			var rim := _ring_point(tu, ang, p)
			rim.x *= inset
			rim.y += 0.002
			var tsize := (0.024 - 0.012 * a) * size_k
			var along := (_ring_point(tu + 0.01, ang, p) - _ring_point(tu, ang, p))
			if a < 0.15:
				along = Vector3(1, 0, 0)
			_add_tooth(up, rim, Vector3(-rim.x * 1.5, -1.0, 0.05), along, tsize * 0.75, tsize)
			# Lower teeth along the jaw floor rim, pointing up.
			var tl := jt0 + 0.02 + pow(a, 1.25) * (jt1 - 0.07 - jt0)
			var sj := clampf((tl - jt0) / (jt1 - jt0), 0.0, 1.0)
			var wj := _width(tl, p) * 0.965 * (0.5 + 0.5 * smoothstep(0.0, 0.32, sj))
			var hf := _hammer_factor(tl, p)
			if hf > 0.0:
				wj = lerpf(wj, wj * 1.6, hf)
			var hlj := _height_low(tl, p) * (0.7 + 0.3 * smoothstep(0.0, 0.25, sj))
			var lx := signf(s) * wj * 0.86 * inset * minf(1.0, a * 2.2)
			var lpos := Vector3(lx, _center(tl, p) - hlj * 0.05, _z(tl, p))
			var lalong := Vector3(1, 0, 0) if a < 0.2 else Vector3(0, 0, 1)
			_add_tooth(low, lpos, Vector3(lx * 1.2, 1.0, -0.08), lalong, tsize * 0.7, tsize * 0.85)
