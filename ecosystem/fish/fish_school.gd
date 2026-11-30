extends Node3D
## A school of one fish species simulated with boids and drawn with a single
## MultiMeshInstance3D. Groups: "fish_school", "edible".
##
## Create with:
##   var s := FishSchool.new(); s.setup(&"sardine", world_pos, 24); parent.add_child(s)
## The node keeps an identity global transform; fish positions are world space.
## v1.1: fish steer around WorldInfo solids (cave rock). Cave schools set `roam_3d` (+ home_radius,
## set_depth_band) BEFORE setup() so they wander in 3D inside a chamber instead of the water column.

const FishSpecies := preload("res://ecosystem/fish/fish_species.gd")
const SolidAvoid := preload("res://ecosystem/common/solid_avoid.gd")
const SOLID_CLEARANCE := 1.4

const STRIDE := 16 # 12 transform + 4 custom
const FLEE_SPEED := 4.0 # player speed (m/s) above which fish flee

var species: StringName = &"sardine"
var spec: Dictionary = {}
var kind: StringName = &"small_fish"
var home: Vector3 = Vector3.ZERO
## Seconds between boid updates when far away (set by the manager for LOD).
var far_mode: bool = false
## Wander radius around home (< 0 → species default).
var home_radius: float = -1.0
## Wander in a 3D sphere around home (caves) instead of the whole water column.
var roam_3d: bool = false

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _ids := PackedInt32Array()
var _floor := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _scale := PackedFloat32Array()
var _buf := PackedFloat32Array()
var _capacity: int = 0
var _next_id: int = 1
var _rng := RandomNumberGenerator.new()
var _mmi: MultiMeshInstance3D
var _mm: MultiMesh
var _target: Vector3
var _retarget: float = 0.0
var _scatter: float = 0.0
var _cruise: float = 2.5
var _band := Vector2(-20.0, -1.0)
var _frame: int = 0
var _accum: float = 0.0
var _player: Node3D
var _player_timer: float = 0.0
var _bounds_center := Vector3.ZERO
var _bounds_radius: float = 0.0
var _size: float = 0.3
var _nutrition_scale: float = 1.0
var _solitary: bool = false
var _band_override: bool = false


func setup(species_id: StringName, center: Vector3, count: int, rng_seed: int = 0) -> void:
	species = species_id
	spec = FishSpecies.get_spec(species_id)
	kind = spec["kind"]
	home = center
	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	_cruise = float(spec["speed"])
	var d: Array = spec["depth"]
	if not _band_override:
		_band = Vector2(float(d[0]), float(d[1]))
	_size = float(Edibles.nutrition(kind)["size"])
	_nutrition_scale = float(spec.get("nutrition", 1.0))
	_solitary = int((spec["school"] as Array)[1]) <= 3
	_capacity = maxi(count, 1)
	for i in count:
		var p := _spawn_point(center, 2.0 + sqrt(float(count)) * 0.9)
		_add_fish(p)
	_target = center


## Overrides the species' preferred altitude band (world y).
func set_depth_band(lo: float, hi: float) -> void:
	_band = Vector2(lo, hi)
	_band_override = true


func _spawn_point(center: Vector3, radius: float) -> Vector3:
	if roam_3d:
		for i in 8:
			var q := center + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.6, 0.6), _rng.randf_range(-1, 1)) * radius * 0.6
			if WorldInfo.is_open_water(q, 0.8):
				return q
		return center
	for i in 4:
		var p := WorldInfo.random_water_point_near(center, radius, _rng, 0.8, 0.6)
		if SolidAvoid.is_free(p, 1.0):
			return p
	return WorldInfo.random_water_point_near(center, radius, _rng, 0.8, 0.6)


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	add_to_group(&"fish_school")
	add_to_group(Edibles.GROUP_EDIBLE)
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = FishSpecies.get_mesh(species)
	_mm.instance_count = _capacity
	_mm.visible_instance_count = _pos.size()
	_mmi = MultiMeshInstance3D.new()
	_mmi.multimesh = _mm
	_mmi.material_override = FishSpecies.make_material(species)
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var length := float(spec["length"])
	_mmi.visibility_range_end = 90.0 + length * 60.0
	_mmi.visibility_range_end_margin = 10.0
	_mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(_mmi)
	_buf.resize(_capacity * STRIDE)
	_pick_target()
	_write_buffer()


func get_fish_count() -> int:
	return _pos.size()


func get_center() -> Vector3:
	return _bounds_center


## Adds fish back (used by the manager to refill a depleted school far from the player).
func refill(count: int) -> void:
	var n := mini(count, _capacity - _pos.size())
	for i in n:
		_add_fish(_spawn_point(_bounds_center if not _pos.is_empty() else home, 3.0))
	if _mm:
		_mm.visible_instance_count = _pos.size()


func _add_fish(p: Vector3) -> void:
	_pos.append(p)
	var a := _rng.randf() * TAU
	_vel.append(Vector3(cos(a), 0.0, sin(a)) * _cruise)
	_ids.append(_next_id)
	_next_id += 1
	_floor.append(WorldInfo.get_terrain_height(p.x, p.z))
	_phase.append(_rng.randf())
	_scale.append(_rng.randf_range(0.85, 1.15))


func _remove_fish(i: int) -> void:
	_pos.remove_at(i)
	_vel.remove_at(i)
	_ids.remove_at(i)
	_floor.remove_at(i)
	_phase.remove_at(i)
	_scale.remove_at(i)
	if _mm:
		_mm.visible_instance_count = _pos.size()


func _pick_target() -> void:
	var radius := home_radius if home_radius > 0.0 else (10.0 if _solitary else 26.0)
	_retarget = _rng.randf_range(5.0, 11.0)
	if roam_3d:
		_target = home
		for i in 8:
			var q := home + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.5, 0.5), _rng.randf_range(-1, 1)) * radius
			if WorldInfo.is_open_water(q, 1.5):
				_target = q
				break
		return
	for i in 4:
		_target = WorldInfo.random_water_point_near(home, radius, _rng, 1.5, 1.2)
		_target.y = clampf(_target.y, maxf(_band.x, WorldInfo.get_terrain_height(_target.x, _target.z) + 1.5), _band.y)
		if SolidAvoid.is_free(_target, 2.0):
			break


# ------------------------------------------------------------------ simulation

func _process(delta: float) -> void:
	if _pos.is_empty():
		return
	_frame += 1
	_accum += delta
	var step_every := 3 if far_mode else 1
	if _frame % step_every != 0:
		return
	var dt := minf(_accum, 0.1)
	_accum = 0.0
	_update_player(dt)
	_simulate(dt)
	_write_buffer()


func _update_player(dt: float) -> void:
	_player_timer -= dt
	if _player_timer <= 0.0:
		_player_timer = 1.0
		_player = Edibles.get_player(get_tree())


func _simulate(dt: float) -> void:
	var n := _pos.size()
	_retarget -= dt
	_scatter = maxf(_scatter - dt * 0.6, 0.0)
	var center := Vector3.ZERO
	var avg_v := Vector3.ZERO
	for i in n:
		center += _pos[i]
		avg_v += _vel[i]
	center /= float(n)
	avg_v /= float(n)
	if _retarget <= 0.0 or center.distance_to(_target) < 3.0:
		_pick_target()

	# Player threat
	var threat := false
	var pp := Vector3.ZERO
	var p_speed := 0.0
	var flee_r := 7.0 + _size * 3.0
	if is_instance_valid(_player):
		pp = _player.global_position
		var pv: Variant = _player.get("velocity")
		if pv is Vector3:
			p_speed = (pv as Vector3).length()
		var dc := pp.distance_to(center)
		if dc < flee_r + _bounds_radius + 4.0:
			threat = true
			if dc < flee_r and p_speed > FLEE_SPEED * 1.6:
				_scatter = 1.0

	var sep_r := 0.6 + float(spec["length"]) * 1.4
	var sep_r2 := sep_r * sep_r
	var k_coh := 0.35 if _solitary else 0.9
	var k_align := 0.25 if _solitary else 1.2
	var max_speed := _cruise * (1.25 + _scatter * 1.6)
	var min_speed := _cruise * 0.45
	var stagger := _frame % 4
	# cave rock nearby? (INF far from every solid → no per-fish work)
	var near_solid := WorldInfo.get_solid_distance(center) < _bounds_radius + SOLID_CLEARANCE + 6.0
	var bmin := Vector3(INF, INF, INF)
	var bmax := Vector3(-INF, -INF, -INF)
	for i in n:
		var p := _pos[i]
		var v := _vel[i]
		var acc := (center - p) * k_coh * (1.0 - _scatter) + (avg_v - v) * k_align
		# separation against a rotating set of neighbours
		for off in [1, 3, 7]:
			var j: int = (i + int(off) + _frame) % n
			if j == i:
				continue
			var dvec := p - _pos[j]
			var dl := dvec.length_squared()
			if dl < sep_r2 and dl > 0.00001:
				acc += dvec / dl * (1.4 + _scatter * 3.0)
		# migrate towards the school target
		acc += (_target - p).normalized() * 0.9
		# seabed / surface / depth band
		if i % 4 == stagger:
			_floor[i] = WorldInfo.get_terrain_height(p.x, p.z)
		var floor_y := _floor[i] + 0.9
		var top_y := minf(_band.y, WorldInfo.WATER_LEVEL - 0.7)
		if p.y < floor_y:
			acc.y += (floor_y - p.y) * 6.0 + 1.0
			if floor_y > WorldInfo.WATER_LEVEL - 1.6:
				acc.z += 3.0 # too shallow → head out to sea
		if p.y > top_y:
			acc.y -= (p.y - top_y) * 5.0 + 0.5
		if p.y < _band.x:
			acc.y += (_band.x - p.y) * 0.8
		# world limits
		if not WorldInfo.is_inside_world(p, 12.0):
			acc += (home - p).normalized() * 4.0
		# flee
		if threat:
			var away := p - pp
			var dist := away.length()
			if dist < flee_r and dist > 0.001:
				acc += away / dist * (1.0 - dist / flee_r) * (18.0 + p_speed * 1.5)
		var sd := INF
		var sg := Vector3.ZERO
		if near_solid:
			sd = WorldInfo.get_solid_distance(p)
			if sd < SOLID_CLEARANCE + 1.0:
				sg = SolidAvoid.gradient(p, sd)
				acc += sg * (SOLID_CLEARANCE + 1.0 - sd) * 14.0
		v += acc * dt
		if sg != Vector3.ZERO:
			var vn := v.dot(sg)
			if vn < 0.0:
				v -= sg * vn
			if sd < SOLID_CLEARANCE * 0.4:
				p += sg * (SOLID_CLEARANCE * 0.4 - sd)
		# fish swim mostly horizontally
		v.y = clampf(v.y, -v.length() * (0.45 if sg == Vector3.ZERO else 0.8), v.length() * (0.45 if sg == Vector3.ZERO else 0.8))
		var sp := v.length()
		if sp > max_speed:
			v = v / sp * max_speed
		elif sp < min_speed:
			v = (v / maxf(sp, 0.0001)) * min_speed if sp > 0.0001 else Vector3(0, 0, -min_speed)
		p += v * dt
		_vel[i] = v
		_pos[i] = p
		bmin = bmin.min(p)
		bmax = bmax.max(p)
	_bounds_center = (bmin + bmax) * 0.5
	_bounds_radius = (bmax - bmin).length() * 0.5 + 1.0
	if _mmi:
		var margin := Vector3.ONE * (float(spec["length"]) + 0.5)
		_mmi.custom_aabb = AABB(bmin - margin, (bmax - bmin) + margin * 2.0)


func _write_buffer() -> void:
	if _mm == null:
		return
	var n := _pos.size()
	for i in n:
		var v := _vel[i]
		var dir := v.normalized() if v.length_squared() > 0.0001 else Vector3.FORWARD
		var b := Basis.looking_at(dir, Vector3.UP)
		var s := _scale[i]
		b = b.scaled(Vector3(s, s, s))
		var p := _pos[i]
		var o := i * STRIDE
		_buf[o] = b.x.x
		_buf[o + 1] = b.y.x
		_buf[o + 2] = b.z.x
		_buf[o + 3] = p.x
		_buf[o + 4] = b.x.y
		_buf[o + 5] = b.y.y
		_buf[o + 6] = b.z.y
		_buf[o + 7] = p.y
		_buf[o + 8] = b.x.z
		_buf[o + 9] = b.y.z
		_buf[o + 10] = b.z.z
		_buf[o + 11] = p.z
		_buf[o + 12] = _phase[i]
		_buf[o + 13] = clampf(v.length() / maxf(_cruise, 0.1), 0.0, 2.5) * 0.6
		_buf[o + 14] = 0.0
		_buf[o + 15] = 0.0
	_mm.buffer = _buf
	_mm.visible_instance_count = n


# ------------------------------------------------------------------ edible contract

func edible_query(center: Vector3, radius: float) -> Array:
	var out: Array = []
	if _pos.is_empty() or _bounds_center.distance_to(center) > _bounds_radius + radius:
		return out
	var r2 := radius * radius
	for i in _pos.size():
		if _pos[i].distance_squared_to(center) <= r2:
			out.append({"provider": self, "id": _ids[i], "position": _pos[i], "size": _size * _scale[i], "kind": kind})
	return out


func edible_consume(id: int, _eater: Node3D) -> Dictionary:
	var i := _ids.find(id)
	if i < 0:
		return {}
	var p := _pos[i]
	_remove_fish(i)
	_scatter = 1.0
	FX.blood(p, clampf(_size, 0.3, 1.2))
	FX.bubbles(p, 0.4)
	var res := Edibles.make_result(kind, p)
	if kind == &"rare_fish":
		EventBus.floating_text.emit(p + Vector3(0, 1.1, 0), "РЕДКАЯ РЫБА!", Color(1.0, 0.85, 0.3))
	res["hp"] = float(res["hp"]) * _nutrition_scale
	res["hunger"] = float(res["hunger"]) * _nutrition_scale
	res["score"] = int(round(float(res["score"]) * _nutrition_scale))
	return res
