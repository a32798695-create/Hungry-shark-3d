extends RefCounted
## One cave: compiled signed distance field (rock mass − tunnels/chambers + noise), the sampled
## distance grid, the light "exposure" field and surface-nets meshing.
##
## Build order (driven by res://caves/cave_system.gd):
##   setup(def, cell)            main thread, cheap
##   sample_slab(k)              any thread, one call per grid z-slice (k = 0 .. nz-1)
##   finish_grid()               main thread (concatenates the slices)
##   compute_exposure()          any thread
##   mesh_chunk(cx0, cx1, cz0, cz1) -> Dictionary   any thread (pure arrays, no resources)
## Runtime queries (main thread or any thread once built): sample(), gradient(), exposure_at(),
## raycast(), contains().
##
## Sign convention: value < 0 inside rock. Nodes more than UNDER_TERRAIN below the heightfield
## are forced solid, tunnels never dig below terrain + FLOOR_GAP (the cave floor is rock).

const FLOOR_GAP := 1.2
const UNDER_TERRAIN := 2.5
## Path distance (m) over which outside light fades inside a cave.
const EXPOSURE_FALLOFF := 6.5
const FAR := 4.5
## Value written below the seabed: beyond the meshing threshold, so no hidden triangles there.
const BURIED := -6.0

var id: StringName = &""
var display_name: String = ""
var def: Dictionary = {}
var aabb := AABB()
var origin := Vector3.ZERO
var cell: float = 1.0
var inv_cell: float = 1.0
var nx: int = 0
var ny: int = 0
var nz: int = 0
var values := PackedFloat32Array()
var col_terrain := PackedFloat32Array()
var built := false

# exposure grid (every 2nd node of the distance grid)
var e_nx: int = 0
var e_ny: int = 0
var e_nz: int = 0
var e_cell: float = 2.0
var exposure := PackedFloat32Array()

var noise_amp: float = 2.0
var carve_amp: float = 0.9
var mass_k: float = 4.0
var carve_k: float = 2.4
var add_k: float = 1.6

# --- compiled primitives
var _m_cx: float
var _m_cd: float
var _m_rx: float
var _m_rd: float
var _m_top: float
var _m_sx: float
var _m_sd: float
var _m_round: float
var _m_minr: float
var _me_c := PackedVector3Array()
var _me_r := PackedVector3Array()
var _me_rr := PackedVector3Array()   # r * r
var _me_h := PackedFloat32Array()     # horizontal bound radius
var _mc_a := PackedVector3Array()
var _mc_ba := PackedVector3Array()
var _mc_inv := PackedFloat32Array()
var _mc_ra := PackedFloat32Array()
var _mc_rb := PackedFloat32Array()
var _ce_c := PackedVector3Array()
var _ce_r := PackedVector3Array()
var _ce_rr := PackedVector3Array()
var _ce_h := PackedFloat32Array()
var _ct_a := PackedVector3Array()
var _ct_ba := PackedVector3Array()
var _ct_inv := PackedFloat32Array()
var _ct_ra := PackedFloat32Array()
var _ct_rb := PackedFloat32Array()
var _ac_a := PackedVector3Array()
var _ac_ba := PackedVector3Array()
var _ac_inv := PackedFloat32Array()
var _ac_r := PackedFloat32Array()
var _noise: FastNoiseLite

var _slabs: Array = []
var _rows_t: Array = []
var _mutex := Mutex.new()


# =================================================================== setup

func setup(cave_def: Dictionary, cell_size: float) -> void:
	def = cave_def
	id = def["id"]
	display_name = def["name"]
	cell = cell_size
	inv_cell = 1.0 / cell
	noise_amp = float(def.get("noise_amp", 2.0))
	carve_amp = float(def.get("carve_noise", 0.9))
	var m: Dictionary = def["mesa"]
	_m_cx = float(m["cx"])
	_m_cd = float(m["cd"])
	_m_rx = float(m["rx"])
	_m_rd = float(m["rd"])
	_m_top = float(m["top"])
	_m_sx = float(m["sx"])
	_m_sd = float(m["sd"])
	_m_round = float(m["round"])
	_m_minr = minf(_m_rx, _m_rd)
	for e in (def["mass_ell"] as Array):
		_add_ell(e[0], e[1], _me_c, _me_r, _me_rr, _me_h)
	for c in (def["mass_cap"] as Array):
		_add_cap(c[0], c[1], float(c[2]), float(c[3]), _mc_a, _mc_ba, _mc_inv, _mc_ra, _mc_rb)
	for e in (def["carve_ell"] as Array):
		_add_ell(e[0], e[1], _ce_c, _ce_r, _ce_rr, _ce_h)
	for tube in (def["carve_tube"] as Array):
		var pts: Array = tube
		for i in range(pts.size() - 1):
			_add_cap(pts[i][0], pts[i + 1][0], float(pts[i][1]), float(pts[i + 1][1]), _ct_a, _ct_ba, _ct_inv, _ct_ra, _ct_rb)
	for c in (def["add_cap"] as Array):
		var dummy := PackedFloat32Array()
		_add_cap(c[0], c[1], float(c[2]), float(c[2]), _ac_a, _ac_ba, _ac_inv, _ac_r, dummy)
	_noise = FastNoiseLite.new()
	_noise.seed = int(def.get("seed", 1))
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.065
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 3
	_noise.fractal_gain = 0.45
	_compute_bounds()


func _add_ell(c: Vector3, r: Vector3, cs: PackedVector3Array, rs: PackedVector3Array, rrs: PackedVector3Array, hs: PackedFloat32Array) -> void:
	cs.append(c)
	rs.append(r)
	rrs.append(r * r)
	hs.append(maxf(r.x, r.z))


func _add_cap(a: Vector3, b: Vector3, ra: float, rb: float, as_: PackedVector3Array, bas: PackedVector3Array,
		invs: PackedFloat32Array, ras: PackedFloat32Array, rbs: PackedFloat32Array) -> void:
	as_.append(a)
	var ba := b - a
	bas.append(ba)
	invs.append(1.0 / maxf(ba.length_squared(), 0.0001))
	ras.append(ra)
	rbs.append(rb)


func _compute_bounds() -> void:
	var pad := noise_amp + mass_k + 2.0
	var x0 := _m_cx - _m_rx - pad
	var x1 := _m_cx + _m_rx + pad
	var zmin := INF
	var zmax := -INF
	var x := x0
	while x <= x1:
		var sz := WorldInfo.get_shore_z(x)
		zmin = minf(zmin, sz + _m_cd - _m_rd - pad)
		zmax = maxf(zmax, sz + _m_cd + _m_rd + pad)
		x += 2.0
	var ytop := _m_top + absf(_m_sd) * _m_rd + absf(_m_sx) * _m_rx
	for i in _me_c.size():
		x0 = minf(x0, _me_c[i].x - _me_r[i].x - pad)
		x1 = maxf(x1, _me_c[i].x + _me_r[i].x + pad)
		zmin = minf(zmin, _me_c[i].z - _me_r[i].z - pad)
		zmax = maxf(zmax, _me_c[i].z + _me_r[i].z + pad)
		ytop = maxf(ytop, _me_c[i].y + _me_r[i].y)
	for i in _mc_a.size():
		var a := _mc_a[i]
		var b := a + _mc_ba[i]
		var r := maxf(_mc_ra[i], _mc_rb[i]) + pad
		x0 = minf(x0, minf(a.x, b.x) - r)
		x1 = maxf(x1, maxf(a.x, b.x) + r)
		zmin = minf(zmin, minf(a.z, b.z) - r)
		zmax = maxf(zmax, maxf(a.z, b.z) + r)
		ytop = maxf(ytop, maxf(a.y + _mc_ra[i], b.y + _mc_rb[i]))
	ytop = minf(ytop + noise_amp + 2.0, WorldInfo.WATER_LEVEL - 0.5)
	# lowest terrain under the footprint
	var ylow := INF
	var zz := zmin
	while zz <= zmax:
		x = x0
		while x <= x1:
			ylow = minf(ylow, WorldInfo.get_terrain_height(x, zz))
			x += 4.0
		zz += 4.0
	ylow -= UNDER_TERRAIN + 2.0
	origin = Vector3(x0, ylow, zmin)
	nx = int(ceil((x1 - x0) / cell)) + 1
	ny = int(ceil((ytop - ylow) / cell)) + 1
	nz = int(ceil((zmax - zmin) / cell)) + 1
	aabb = AABB(origin, Vector3((nx - 1) * cell, (ny - 1) * cell, (nz - 1) * cell))
	_slabs.resize(nz)
	_rows_t.resize(nz)


func node_count() -> int:
	return nx * ny * nz


# =================================================================== sampling (thread-safe)

func sample_slab(k: int) -> void:
	var slab := PackedFloat32Array()
	slab.resize(nx * ny)
	var trow := PackedFloat32Array()
	trow.resize(nx)
	var z := origin.z + k * cell
	var me_rel := PackedInt32Array()
	var mc_rel := PackedInt32Array()
	var ce_rel := PackedInt32Array()
	var ct_rel := PackedInt32Array()
	var ac_rel := PackedInt32Array()
	var margin := FAR + noise_amp + mass_k
	var cmargin := FAR + carve_amp + carve_k + 1.0
	for i in nx:
		var x := origin.x + i * cell
		var th := WorldInfo.get_terrain_height(x, z)
		trow[i] = th
		var d := z - WorldInfo.get_shore_z(x)
		var qx := (x - _m_cx) / _m_rx
		var qd := (d - _m_cd) / _m_rd
		var f2 := (sqrt(qx * qx + qd * qd) - 1.0) * _m_minr
		var top := _m_top + _m_sx * (x - _m_cx) + _m_sd * (d - _m_cd)
		# relevance per column (xz bounds)
		me_rel.clear()
		for e in _me_c.size():
			var c := _me_c[e]
			if Vector2(x - c.x, z - c.z).length() - _me_h[e] < margin:
				me_rel.append(e)
		mc_rel.clear()
		for e in _mc_a.size():
			if _seg_dist_xz(x, z, _mc_a[e], _mc_ba[e]) - maxf(_mc_ra[e], _mc_rb[e]) < margin:
				mc_rel.append(e)
		ce_rel.clear()
		for e in _ce_c.size():
			var c2 := _ce_c[e]
			if Vector2(x - c2.x, z - c2.z).length() - _ce_h[e] < cmargin:
				ce_rel.append(e)
		ct_rel.clear()
		for e in _ct_a.size():
			if _seg_dist_xz(x, z, _ct_a[e], _ct_ba[e]) - maxf(_ct_ra[e], _ct_rb[e]) < cmargin:
				ct_rel.append(e)
		ac_rel.clear()
		for e in _ac_a.size():
			if _seg_dist_xz(x, z, _ac_a[e], _ac_ba[e]) - _ac_r[e] < FAR + add_k:
				ac_rel.append(e)
		var open_column := f2 > margin and me_rel.is_empty() and mc_rel.is_empty()
		var floor_y := th + FLOOR_GAP
		for j in ny:
			var y := origin.y + j * cell
			var o := i + nx * j
			if y < th - UNDER_TERRAIN:
				slab[o] = BURIED
				continue
			# ---- rock mass (smooth union), mesa first
			var t := y - top
			var hh := clampf(0.5 + 0.5 * (f2 - t) / _m_round, 0.0, 1.0)
			var mass := lerpf(t, f2, hh) + _m_round * hh * (1.0 - hh)
			if open_column:
				slab[o] = mass - noise_amp
				continue
			var p := Vector3(x, y, z)
			for e in me_rel:
				var dv := p - _me_c[e]
				var k0 := (dv / _me_r[e]).length()
				var k1 := (dv / _me_rr[e]).length()
				var de := k0 * (k0 - 1.0) / maxf(k1, 0.0001)
				var h := clampf(0.5 + 0.5 * (de - mass) / mass_k, 0.0, 1.0)
				mass = lerpf(de, mass, h) - mass_k * h * (1.0 - h)
			for e in mc_rel:
				var pa := p - _mc_a[e]
				var ba := _mc_ba[e]
				var tt := clampf(pa.dot(ba) * _mc_inv[e], 0.0, 1.0)
				var dc := (pa - ba * tt).length() - lerpf(_mc_ra[e], _mc_rb[e], tt)
				var h2 := clampf(0.5 + 0.5 * (dc - mass) / mass_k, 0.0, 1.0)
				mass = lerpf(dc, mass, h2) - mass_k * h2 * (1.0 - h2)
			if mass > margin:
				slab[o] = mass - noise_amp
				continue
			# ---- carved space (tunnels + chambers), never below the floor
			var carve := INF
			for e in ce_rel:
				var dv2 := p - _ce_c[e]
				var q0 := (dv2 / _ce_r[e]).length()
				var q1 := (dv2 / _ce_rr[e]).length()
				var de2 := q0 * (q0 - 1.0) / maxf(q1, 0.0001)
				if carve == INF:
					carve = de2
				else:
					var h3 := clampf(0.5 + 0.5 * (de2 - carve) / carve_k, 0.0, 1.0)
					carve = lerpf(de2, carve, h3) - carve_k * h3 * (1.0 - h3)
			for e in ct_rel:
				var pa2 := p - _ct_a[e]
				var ba2 := _ct_ba[e]
				var t2 := clampf(pa2.dot(ba2) * _ct_inv[e], 0.0, 1.0)
				var dt := (pa2 - ba2 * t2).length() - lerpf(_ct_ra[e], _ct_rb[e], t2)
				if carve == INF:
					carve = dt
				else:
					var h4 := clampf(0.5 + 0.5 * (dt - carve) / carve_k, 0.0, 1.0)
					carve = lerpf(dt, carve, h4) - carve_k * h4 * (1.0 - h4)
			var v: float
			var n1 := _noise.get_noise_3d(x, y * 1.35, z)
			mass += n1 * noise_amp
			if carve == INF or carve > cmargin:
				v = mass
			else:
				carve = maxf(carve, floor_y - y)
				carve += _noise.get_noise_3d(x * 1.7 + 71.3, y * 1.7 - 13.1, z * 1.7 + 29.7) * carve_amp
				# rock = mass minus carve (smooth)
				var nc := -carve
				var h5 := clampf(0.5 + 0.5 * (mass - nc) / carve_k, 0.0, 1.0)
				v = lerpf(nc, mass, h5) + carve_k * h5 * (1.0 - h5)
			# columns / stalagnates added back
			for e in ac_rel:
				var pa3 := p - _ac_a[e]
				var ba3 := _ac_ba[e]
				var t3 := clampf(pa3.dot(ba3) * _ac_inv[e], 0.0, 1.0)
				var wob := 1.0 + 0.25 * sin(y * 0.9 + float(e) * 2.1) + 0.35 * absf(t3 - 0.5) * 2.0
				var da := (pa3 - ba3 * t3).length() - _ac_r[e] * wob
				var h6 := clampf(0.5 + 0.5 * (da - v) / add_k, 0.0, 1.0)
				var nv := lerpf(da, v, h6) - add_k * h6 * (1.0 - h6)
				if is_finite(nv):  # degenerate segments (0 * INF) must not poison the field
					v = nv
			slab[o] = v if is_finite(v) else 1.0
	_mutex.lock()
	_slabs[k] = slab
	_rows_t[k] = trow
	_mutex.unlock()


static func _seg_dist_xz(x: float, z: float, a: Vector3, ba: Vector3) -> float:
	var px := x - a.x
	var pz := z - a.z
	var l2 := ba.x * ba.x + ba.z * ba.z
	var t := 0.0
	if l2 > 0.0001:
		t = clampf((px * ba.x + pz * ba.z) / l2, 0.0, 1.0)
	var dx := px - ba.x * t
	var dz := pz - ba.z * t
	return sqrt(dx * dx + dz * dz)


func finish_grid() -> void:
	values = PackedFloat32Array()
	col_terrain = PackedFloat32Array()
	for k in nz:
		values.append_array(_slabs[k])
		col_terrain.append_array(_rows_t[k])
	_slabs.clear()
	_rows_t.clear()


# =================================================================== exposure (light reachability)

## Breadth-first "path distance to open water" on a coarse grid; exposure = exp(-dist / falloff).
## Seeds: open nodes with nothing but water above them (sunlit columns) and the domain sides.
func compute_exposure() -> void:
	e_nx = (nx - 1) / 2 + 1
	e_ny = (ny - 1) / 2 + 1
	e_nz = (nz - 1) / 2 + 1
	e_cell = cell * 2.0
	var n := e_nx * e_ny * e_nz
	var open := PackedByteArray()
	open.resize(n)
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(-1)
	var thr := cell * 0.3
	for K in e_nz:
		var k := mini(K * 2, nz - 1)
		for J in e_ny:
			var j := mini(J * 2, ny - 1)
			for I in e_nx:
				var i := mini(I * 2, nx - 1)
				open[I + e_nx * (J + e_ny * K)] = 1 if values[i + nx * (j + ny * k)] > thr else 0
	var queue := PackedInt32Array()
	queue.resize(n)
	var head := 0
	var tail := 0
	var exy := e_nx * e_ny
	for K in e_nz:
		for I in e_nx:
			var side := I == 0 or I == e_nx - 1 or K == 0 or K == e_nz - 1
			var sky := true
			for J in range(e_ny - 1, -1, -1):
				var idx := I + e_nx * (J + e_ny * K)
				if open[idx] == 0:
					sky = false
					if not side:
						break
					continue
				if (sky or side) and dist[idx] < 0:
					dist[idx] = 0
					queue[tail] = idx
					tail += 1
	while head < tail:
		var idx := queue[head]
		head += 1
		var dn := dist[idx] + 1
		var I := idx % e_nx
		var J := (idx / e_nx) % e_ny
		var K := idx / exy
		if I > 0 and open[idx - 1] == 1 and dist[idx - 1] < 0:
			dist[idx - 1] = dn
			queue[tail] = idx - 1
			tail += 1
		if I < e_nx - 1 and open[idx + 1] == 1 and dist[idx + 1] < 0:
			dist[idx + 1] = dn
			queue[tail] = idx + 1
			tail += 1
		if J > 0 and open[idx - e_nx] == 1 and dist[idx - e_nx] < 0:
			dist[idx - e_nx] = dn
			queue[tail] = idx - e_nx
			tail += 1
		if J < e_ny - 1 and open[idx + e_nx] == 1 and dist[idx + e_nx] < 0:
			dist[idx + e_nx] = dn
			queue[tail] = idx + e_nx
			tail += 1
		if K > 0 and open[idx - exy] == 1 and dist[idx - exy] < 0:
			dist[idx - exy] = dn
			queue[tail] = idx - exy
			tail += 1
		if K < e_nz - 1 and open[idx + exy] == 1 and dist[idx + exy] < 0:
			dist[idx + exy] = dn
			queue[tail] = idx + exy
			tail += 1
	exposure = PackedFloat32Array()
	exposure.resize(n)
	# 6-neighbour steps overestimate diagonal paths; 0.8 is a rough average correction.
	var step_m := e_cell * 0.8
	for idx in n:
		var dv := dist[idx]
		exposure[idx] = exp(-float(dv) * step_m / EXPOSURE_FALLOFF) if dv >= 0 else 0.0
	# rock nodes take the brightest open neighbour so interpolation does not bleed darkness
	var out := exposure.duplicate()
	for K in e_nz:
		for J in e_ny:
			for I in e_nx:
				var idx2 := I + e_nx * (J + e_ny * K)
				if open[idx2] == 1:
					continue
				var best := 0.0
				if I > 0: best = maxf(best, exposure[idx2 - 1] if open[idx2 - 1] == 1 else 0.0)
				if I < e_nx - 1: best = maxf(best, exposure[idx2 + 1] if open[idx2 + 1] == 1 else 0.0)
				if J > 0: best = maxf(best, exposure[idx2 - e_nx] if open[idx2 - e_nx] == 1 else 0.0)
				if J < e_ny - 1: best = maxf(best, exposure[idx2 + e_nx] if open[idx2 + e_nx] == 1 else 0.0)
				if K > 0: best = maxf(best, exposure[idx2 - exy] if open[idx2 - exy] == 1 else 0.0)
				if K < e_nz - 1: best = maxf(best, exposure[idx2 + exy] if open[idx2 + exy] == 1 else 0.0)
				out[idx2] = best
	exposure = out


# =================================================================== runtime queries

func contains(p: Vector3, margin: float = 0.0) -> bool:
	return aabb.grow(margin).has_point(p)


## Trilinear signed distance (m, < 0 inside rock). Outside the grid: distance to the box
## plus the border value (always positive there).
func sample(p: Vector3) -> float:
	if not built:
		return INF
	var fx := (p.x - origin.x) * inv_cell
	var fy := (p.y - origin.y) * inv_cell
	var fz := (p.z - origin.z) * inv_cell
	var extra := 0.0
	var mx := float(nx - 1)
	var my := float(ny - 1)
	var mz := float(nz - 1)
	if fx < 0.0 or fy < 0.0 or fz < 0.0 or fx > mx or fy > my or fz > mz:
		var cx := clampf(fx, 0.0, mx)
		var cy := clampf(fy, 0.0, my)
		var cz := clampf(fz, 0.0, mz)
		extra = Vector3(fx - cx, fy - cy, fz - cz).length() * cell
		fx = cx
		fy = cy
		fz = cz
	var i := mini(int(fx), nx - 2)
	var j := mini(int(fy), ny - 2)
	var k := mini(int(fz), nz - 2)
	var tx := fx - i
	var ty := fy - j
	var tz := fz - k
	var nxy := nx * ny
	var b := i + nx * j + nxy * k
	var c00 := lerpf(values[b], values[b + 1], tx)
	var c10 := lerpf(values[b + nx], values[b + nx + 1], tx)
	var c01 := lerpf(values[b + nxy], values[b + nxy + 1], tx)
	var c11 := lerpf(values[b + nxy + nx], values[b + nxy + nx + 1], tx)
	var v := lerpf(lerpf(c00, c10, ty), lerpf(c01, c11, ty), tz)
	return maxf(v, 0.0) + extra if extra > 0.0 else v


## Unit gradient of the distance field (points away from rock).
func gradient(p: Vector3, e: float = -1.0) -> Vector3:
	if e <= 0.0:
		e = cell * 0.75
	var g := Vector3(
		sample(p + Vector3(e, 0, 0)) - sample(p - Vector3(e, 0, 0)),
		sample(p + Vector3(0, e, 0)) - sample(p - Vector3(0, e, 0)),
		sample(p + Vector3(0, 0, e)) - sample(p - Vector3(0, 0, e)))
	return g.normalized() if g.length_squared() > 1e-10 else Vector3.UP


## 0 = no outside light reaches this point … 1 = open water. 1 outside the grid.
func exposure_at(p: Vector3) -> float:
	if exposure.is_empty() or not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)):
		return 1.0
	var fx := (p.x - origin.x) / e_cell
	var fy := (p.y - origin.y) / e_cell
	var fz := (p.z - origin.z) / e_cell
	if fx < 0.0 or fy < 0.0 or fz < 0.0 or fx > e_nx - 1 or fy > e_ny - 1 or fz > e_nz - 1:
		return 1.0
	var i := mini(int(fx), e_nx - 2)
	var j := mini(int(fy), e_ny - 2)
	var k := mini(int(fz), e_nz - 2)
	var tx := fx - i
	var ty := fy - j
	var tz := fz - k
	var exy := e_nx * e_ny
	var b := i + e_nx * j + exy * k
	var e := exposure
	var c00 := lerpf(e[b], e[b + 1], tx)
	var c10 := lerpf(e[b + e_nx], e[b + e_nx + 1], tx)
	var c01 := lerpf(e[b + exy], e[b + exy + 1], tx)
	var c11 := lerpf(e[b + exy + e_nx], e[b + exy + e_nx + 1], tx)
	return lerpf(lerpf(c00, c10, ty), lerpf(c01, c11, ty), tz)


## Sphere-traces the distance field. Returns {} or {"position", "normal", "distance"}.
func raycast(from: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var t := 0.0
	var d0 := sample(from)
	if d0 < 0.0:
		return {}
	while t < max_dist:
		var p := from + dir * t
		var d := sample(p)
		if d < 0.06:
			return {"position": p, "normal": gradient(p), "distance": t}
		t += maxf(d * 0.85, cell * 0.2)
	return {}


func terrain_at(x: float, z: float) -> float:
	if not (is_finite(x) and is_finite(z)):
		return WorldInfo.WATER_LEVEL - 50.0
	var fx := clampf((x - origin.x) * inv_cell, 0.0, float(nx - 1))
	var fz := clampf((z - origin.z) * inv_cell, 0.0, float(nz - 1))
	var i := mini(int(fx), nx - 2)
	var k := mini(int(fz), nz - 2)
	var tx := fx - i
	var tz := fz - k
	var b := i + nx * k
	return lerpf(lerpf(col_terrain[b], col_terrain[b + 1], tx), lerpf(col_terrain[b + nx], col_terrain[b + nx + 1], tx), tz)


# =================================================================== surface nets meshing

const _CORNERS: Array[Vector3] = [
	Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0),
	Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(0, 1, 1), Vector3(1, 1, 1),
]
const _EDGES: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 0, 2, 1, 3, 4, 6, 5, 7, 0, 4, 1, 5, 2, 6, 3, 7]


func _node_grad(i: int, j: int, k: int) -> Vector3:
	var nxy := nx * ny
	var b := i + nx * j + nxy * k
	var gx := values[b + 1] - values[b - 1] if i > 0 and i < nx - 1 else (values[b + 1] - values[b] if i == 0 else values[b] - values[b - 1])
	var gy := values[b + nx] - values[b - nx] if j > 0 and j < ny - 1 else (values[b + nx] - values[b] if j == 0 else values[b] - values[b - nx])
	var gz := values[b + nxy] - values[b - nxy] if k > 0 and k < nz - 1 else (values[b + nxy] - values[b] if k == 0 else values[b] - values[b - nxy])
	return Vector3(gx, gy, gz)


## Meshes the cells [cx0, cx1) × all y × [cz0, cz1). Returns plain arrays:
## {"verts", "normals", "uv2" (x = height above terrain, y = exposure), "indices", "faces"}.
func mesh_chunk(cx0: int, cx1: int, cz0: int, cz1: int) -> Dictionary:
	cx1 = mini(cx1, nx - 1)
	cz1 = mini(cz1, nz - 1)
	var lx0 := maxi(cx0 - 1, 0)
	var lz0 := maxi(cz0 - 1, 0)
	var lw := cx1 - lx0
	var lh := ny - 1
	var ld := cz1 - lz0
	var out := {"verts": PackedVector3Array(), "normals": PackedVector3Array(), "uv2": PackedVector2Array(),
		"indices": PackedInt32Array(), "faces": PackedVector3Array()}
	if lw <= 0 or ld <= 0:
		return out
	var vid := PackedInt32Array()
	vid.resize(lw * lh * ld)
	vid.fill(-1)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uv2 := PackedVector2Array()
	var nxy := nx * ny
	var thr := cell * 2.6
	var cv := PackedFloat32Array()
	cv.resize(8)
	var offs := PackedInt32Array([0, 1, nx, nx + 1, nxy, nxy + 1, nxy + nx, nxy + nx + 1])
	var surf := PackedInt32Array()   # surface cells owned by this chunk (edge owners)
	for k in range(lz0, cz1):
		for j in lh:
			for i in range(lx0, cx1):
				var b := i + nx * j + nxy * k
				var v0 := values[b]
				if absf(v0) > thr:
					continue
				var inside := 0
				for c in 8:
					var cvv := values[b + offs[c]]
					cv[c] = cvv
					if cvv < 0.0:
						inside += 1
				if inside == 0 or inside == 8:
					continue
				var acc := Vector3.ZERO
				var cnt := 0
				for e in 12:
					var ca := _EDGES[e * 2]
					var cb := _EDGES[e * 2 + 1]
					var va := cv[ca]
					var vb := cv[cb]
					if (va < 0.0) != (vb < 0.0):
						var t := va / (va - vb)
						acc += _CORNERS[ca].lerp(_CORNERS[cb], t)
						cnt += 1
				var lp := acc / float(cnt)
				if not (is_finite(lp.x) and is_finite(lp.y) and is_finite(lp.z)):
					lp = Vector3(0.5, 0.5, 0.5)
				# smooth normal: trilinear blend of central-difference node gradients
				var g000 := _node_grad(i, j, k)
				var g100 := _node_grad(i + 1, j, k)
				var g010 := _node_grad(i, j + 1, k)
				var g110 := _node_grad(i + 1, j + 1, k)
				var g001 := _node_grad(i, j, k + 1)
				var g101 := _node_grad(i + 1, j, k + 1)
				var g011 := _node_grad(i, j + 1, k + 1)
				var g111 := _node_grad(i + 1, j + 1, k + 1)
				var gx0 := g000.lerp(g100, lp.x)
				var gx1 := g010.lerp(g110, lp.x)
				var gx2 := g001.lerp(g101, lp.x)
				var gx3 := g011.lerp(g111, lp.x)
				var g := gx0.lerp(gx1, lp.y).lerp(gx2.lerp(gx3, lp.y), lp.z)
				var nrm := g.normalized() if g.length_squared() > 1e-12 else Vector3.UP
				if i >= cx0 and k >= cz0:
					surf.append(b)
				var wp := origin + (Vector3(i, j, k) + lp) * cell
				var above := wp.y - terrain_at(wp.x, wp.z)
				var ex := exposure_at(wp + nrm * maxf(cell, 1.0))
				vid[(i - lx0) + lw * (j + lh * (k - lz0))] = verts.size()
				verts.append(wp)
				norms.append(nrm)
				uv2.append(Vector2(above, ex))
	var idx := PackedInt32Array()
	var faces := PackedVector3Array()
	var axes: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	for b in surf:
		var i := b % nx
		var j := (b / nx) % ny
		var k := b / nxy
		var v0 := values[b]
		var s0 := v0 < 0.0
		for ax in 3:
			var q := PackedInt32Array()
			if ax == 0:
				if i >= nx - 1 or j < 1 or k < 1 or k - 1 < lz0:
					continue
				if (values[b + 1] < 0.0) == s0:
					continue
				q = PackedInt32Array([_vi(vid, i, j - 1, k - 1, lx0, lz0, lw, lh), _vi(vid, i, j, k - 1, lx0, lz0, lw, lh),
					_vi(vid, i, j, k, lx0, lz0, lw, lh), _vi(vid, i, j - 1, k, lx0, lz0, lw, lh)])
			elif ax == 1:
				if j >= ny - 1 or i < 1 or k < 1 or i - 1 < lx0 or k - 1 < lz0:
					continue
				if (values[b + nx] < 0.0) == s0:
					continue
				q = PackedInt32Array([_vi(vid, i - 1, j, k - 1, lx0, lz0, lw, lh), _vi(vid, i, j, k - 1, lx0, lz0, lw, lh),
					_vi(vid, i, j, k, lx0, lz0, lw, lh), _vi(vid, i - 1, j, k, lx0, lz0, lw, lh)])
			else:
				if k >= nz - 1 or i < 1 or j < 1 or i - 1 < lx0:
					continue
				if (values[b + nxy] < 0.0) == s0:
					continue
				q = PackedInt32Array([_vi(vid, i - 1, j - 1, k, lx0, lz0, lw, lh), _vi(vid, i, j - 1, k, lx0, lz0, lw, lh),
					_vi(vid, i, j, k, lx0, lz0, lw, lh), _vi(vid, i - 1, j, k, lx0, lz0, lw, lh)])
			if q[0] < 0 or q[1] < 0 or q[2] < 0 or q[3] < 0:
				continue
			# hidden under the seabed → skip
			if uv2[q[0]].x < -1.0 and uv2[q[1]].x < -1.0 and uv2[q[2]].x < -1.0 and uv2[q[3]].x < -1.0:
				continue
			var expected: Vector3 = axes[ax] if s0 else -axes[ax]
			var a := verts[q[0]]
			var bb := verts[q[1]]
			var c := verts[q[2]]
			var front := -(bb - a).cross(c - a)
			if front.dot(expected) >= 0.0:
				idx.append_array([q[0], q[1], q[2], q[0], q[2], q[3]])
			else:
				idx.append_array([q[0], q[2], q[1], q[0], q[3], q[2]])
			faces.append_array([a, bb, c, a, c, verts[q[3]]])
	out["verts"] = verts
	out["normals"] = norms
	out["uv2"] = uv2
	out["indices"] = idx
	out["faces"] = faces
	return out


static func _vi(vid: PackedInt32Array, i: int, j: int, k: int, lx0: int, lz0: int, lw: int, lh: int) -> int:
	return vid[(i - lx0) + lw * (j + lh * (k - lz0))]
