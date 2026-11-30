extends Node
## World geometry oracle (autoload "WorldInfo").
##
## The single source of truth for: the shoreline, terrain height (beach + seabed),
## ocean depth zones and the wave function. The world module builds its meshes /
## collision FROM these functions; gameplay modules (player, NPCs, boats) query
## them instead of raycasting. Keep `get_wave_height()` in sync with
## res://core/shaders/waves.gdshaderinc (the water shader includes that file).
##
## Coordinate convention: +Y up, water surface at y = WATER_LEVEL (0).
## The beach / land is towards -Z, the open ocean towards +Z.
## d = z - get_shore_z(x) is the signed distance from the waterline
## (d < 0 → land side, d > 0 → sea side).

const WATER_LEVEL := 0.0
## Playable area (x, z). Outside it the world module may place distant scenery only.
const WORLD_MIN := Vector2(-320.0, -130.0)
const WORLD_MAX := Vector2(320.0, 520.0)
const PLAYER_SPAWN := Vector3(0.0, -2.5, 38.0)

## Zone boundaries in shore distance d (metres from the waterline).
const ZONE_BEACH_END := -1.5      # d < this → beach / land
const ZONE_SHALLOWS_END := 45.0   # d < this → shallows (0..-6 m)
const ZONE_REEF_END := 165.0      # d < this → reef / shelf (-6..-25 m); beyond → deep ocean

## Seabed / beach height profile: (d, height) control points, linearly interpolated.
const PROFILE: Array[Vector2] = [
	Vector2(-200.0, 7.0),
	Vector2(-90.0, 5.2),
	Vector2(-60.0, 4.2),
	Vector2(-35.0, 2.6),
	Vector2(-14.0, 1.0),
	Vector2(-4.0, 0.25),
	Vector2(0.0, -0.35),
	Vector2(14.0, -1.9),
	Vector2(45.0, -6.0),
	Vector2(100.0, -12.0),
	Vector2(150.0, -18.0),
	Vector2(172.0, -30.0),
	Vector2(195.0, -46.0),
	Vector2(240.0, -58.0),
	Vector2(360.0, -66.0),
	Vector2(800.0, -74.0),
]

## Waves: [dir_x, dir_z, amplitude (m), wavelength (m), speed multiplier].
## MUST match wi_wave_height() in res://core/shaders/waves.gdshaderinc.
const WAVES: Array = [
	[0.15, -1.0, 0.32, 38.0, 1.0],
	[-0.45, -0.9, 0.2, 21.0, 1.1],
	[0.8, -0.55, 0.11, 11.0, 1.25],
	[-0.9, 0.35, 0.06, 6.5, 1.5],
]

## Seconds; drives the waves. Mirrored into the global shader uniform `wave_time`.
var time: float = 0.0
## v1.1: 0 = open water … 1 = deep inside a cave (written by the caves module from the
## camera position; mirrored into the global shader uniform `cave_darkness`).
var cave_darkness: float = 0.0

## v1.1: solid obstacles that the heightfield cannot express (caves, arches, big wrecks).
## id -> {"aabb": AABB, "sdf": Callable(Vector3) -> float (signed distance, < 0 inside rock)}
var _solids: Dictionary = {}

var _noise: FastNoiseLite
var _detail: FastNoiseLite
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_noise = FastNoiseLite.new()
	_noise.seed = 1337
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.012
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 4
	_detail = FastNoiseLite.new()
	_detail.seed = 4242
	_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_detail.frequency = 0.07
	_rng.randomize()


func _process(delta: float) -> void:
	# Waves freeze with the rest of the game while paused; otherwise floating objects
	# (paused) would lag behind the water and jump when the game resumes.
	if not get_tree().paused:
		time += delta
	RenderingServer.global_shader_parameter_set(&"wave_time", time)
	RenderingServer.global_shader_parameter_set(&"cave_darkness", cave_darkness)


# ------------------------------------------------------------------ v1.1 solid obstacles

## Register a solid volume (e.g. a cave rock mass). `sdf(pos)` returns the signed distance
## to the rock surface in metres (negative inside rock). Only queried inside `aabb`.
func register_solid(id: StringName, aabb: AABB, sdf: Callable) -> void:
	_solids[id] = {"aabb": aabb, "sdf": sdf}


func unregister_solid(id: StringName) -> void:
	_solids.erase(id)


## Signed distance to the nearest registered solid (INF when far from all of them).
## Cheap when `pos` is outside every AABB, so NPC steering may call it per frame.
func get_solid_distance(pos: Vector3) -> float:
	var best := INF
	for id in _solids:
		var s: Dictionary = _solids[id]
		var box: AABB = s["aabb"]
		if not box.grow(2.0).has_point(pos):
			continue
		var c: Callable = s["sdf"]
		if c.is_valid():
			best = minf(best, float(c.call(pos)))
	return best


func is_inside_solid(pos: Vector3, margin: float = 0.0) -> bool:
	return get_solid_distance(pos) < margin


## Free water (not land, not under the seabed, not inside a registered solid).
func is_open_water(pos: Vector3, margin: float = 0.5) -> bool:
	if pos.y > WATER_LEVEL - margin * 0.5:
		return false
	if pos.y < get_terrain_height(pos.x, pos.z) + margin:
		return false
	return not is_inside_solid(pos, margin)


# ------------------------------------------------------------------ shoreline / terrain

## z coordinate of the (static) waterline for a given x.
func get_shore_z(x: float) -> float:
	return 7.0 * sin(x * 0.018) + 3.5 * sin(x * 0.047 + 1.3) + 1.5 * sin(x * 0.11 + 0.4)


## Signed distance from the waterline along z (d < 0 = land).
func get_shore_distance(x: float, z: float) -> float:
	return z - get_shore_z(x)


func _profile_height(d: float) -> float:
	if d <= PROFILE[0].x:
		return PROFILE[0].y
	for i in range(1, PROFILE.size()):
		var b: Vector2 = PROFILE[i]
		if d <= b.x:
			var a: Vector2 = PROFILE[i - 1]
			var t := (d - a.x) / (b.x - a.x)
			# Smooth the kinks a little while staying monotone.
			t = lerpf(t, t * t * (3.0 - 2.0 * t), 0.35)
			return lerpf(a.y, b.y, t)
	return PROFILE[PROFILE.size() - 1].y


## Terrain (sand / seabed) height at world x,z. Deterministic, cheap enough to call per frame.
func get_terrain_height(x: float, z: float) -> float:
	var d := get_shore_distance(x, z)
	var h := _profile_height(d)
	var n := _noise.get_noise_2d(x, z)
	if d < 0.0:
		# Land: low rolling dunes that grow away from the water.
		var land_amp := clampf((-d - 6.0) / 45.0, 0.0, 1.0)
		h += n * 1.1 * land_amp
	else:
		# Sea floor: gentle ripples in the shallows, rocky relief on the reef, big swells in the deep.
		var sea_amp := 0.25 + clampf(d / 160.0, 0.0, 1.0) * 1.6 + clampf((d - 170.0) / 80.0, 0.0, 1.0) * 3.0
		h += n * sea_amp
		h += _detail.get_noise_2d(x, z) * 0.18 * clampf(d / 30.0, 0.0, 1.0)
	return h


## Approximate terrain normal (finite differences).
func get_terrain_normal(x: float, z: float, e: float = 0.75) -> Vector3:
	var hl := get_terrain_height(x - e, z)
	var hr := get_terrain_height(x + e, z)
	var hd := get_terrain_height(x, z - e)
	var hu := get_terrain_height(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


## Water depth below the still water level (positive in water, negative on land).
func get_depth(x: float, z: float) -> float:
	return WATER_LEVEL - get_terrain_height(x, z)


func is_land(x: float, z: float) -> bool:
	return get_terrain_height(x, z) > WATER_LEVEL + 0.05


## &"beach", &"shallows", &"reef" or &"deep".
func get_zone(pos: Vector3) -> StringName:
	var d := get_shore_distance(pos.x, pos.z)
	if d < ZONE_BEACH_END:
		return &"beach"
	if d < ZONE_SHALLOWS_END:
		return &"shallows"
	if d < ZONE_REEF_END:
		return &"reef"
	return &"deep"


## 0 at the surface → 1 at 60 m depth. Handy for darkening / fog / spawn tables.
func get_depth_factor(y: float) -> float:
	return clampf((WATER_LEVEL - y) / 60.0, 0.0, 1.0)


# ------------------------------------------------------------------ waves

func get_wave_attenuation(x: float, z: float) -> float:
	var d := get_shore_distance(x, z)
	return clampf((d + 4.0) / 50.0, 0.3, 1.0)


## Vertical wave displacement at x,z (time defaults to the current wave time).
func get_wave_height(x: float, z: float, t: float = -1.0) -> float:
	if t < 0.0:
		t = time
	var h := 0.0
	for w in WAVES:
		var dir := Vector2(w[0], w[1]).normalized()
		var k: float = TAU / float(w[3])
		var omega: float = sqrt(9.8 * k) * float(w[4])
		h += float(w[2]) * sin(k * (dir.x * x + dir.y * z) - omega * t)
	return h * get_wave_attenuation(x, z)


## Absolute y of the water surface at x,z right now.
func get_water_height(x: float, z: float) -> float:
	return WATER_LEVEL + get_wave_height(x, z)


func get_wave_normal(x: float, z: float, e: float = 0.5) -> Vector3:
	var hl := get_wave_height(x - e, z)
	var hr := get_wave_height(x + e, z)
	var hd := get_wave_height(x, z - e)
	var hu := get_wave_height(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


func is_underwater(pos: Vector3) -> bool:
	return pos.y < get_water_height(pos.x, pos.z)


# ------------------------------------------------------------------ placement helpers

func clamp_to_world(p: Vector3) -> Vector3:
	p.x = clampf(p.x, WORLD_MIN.x, WORLD_MAX.x)
	p.z = clampf(p.z, WORLD_MIN.y, WORLD_MAX.y)
	return p


func is_inside_world(p: Vector3, margin: float = 0.0) -> bool:
	return p.x > WORLD_MIN.x + margin and p.x < WORLD_MAX.x - margin \
		and p.z > WORLD_MIN.y + margin and p.z < WORLD_MAX.y - margin


## Point on the sand surface. d_min/d_max = shore-distance band (negative = land).
func random_beach_point(d_min: float = -60.0, d_max: float = -4.0, rng: RandomNumberGenerator = null) -> Vector3:
	var r := rng if rng else _rng
	var x := r.randf_range(WORLD_MIN.x + 20.0, WORLD_MAX.x - 20.0)
	var z := get_shore_z(x) + r.randf_range(d_min, d_max)
	return Vector3(x, get_terrain_height(x, z), z)


## Random point inside the water column of a zone (&"shallows", &"reef", &"deep"),
## at least `floor_clearance` above the seabed and `surface_clearance` below the surface.
func random_water_point(zone: StringName, rng: RandomNumberGenerator = null,
		floor_clearance: float = 1.0, surface_clearance: float = 1.0) -> Vector3:
	var r := rng if rng else _rng
	var band := Vector2(4.0, ZONE_SHALLOWS_END)
	match zone:
		&"reef":
			band = Vector2(ZONE_SHALLOWS_END, ZONE_REEF_END)
		&"deep":
			band = Vector2(ZONE_REEF_END, WORLD_MAX.y - 20.0)
	var x := r.randf_range(WORLD_MIN.x + 10.0, WORLD_MAX.x - 10.0)
	var z := clampf(get_shore_z(x) + r.randf_range(band.x, band.y), WORLD_MIN.y, WORLD_MAX.y - 10.0)
	var floor_y := get_terrain_height(x, z) + floor_clearance
	var top_y := WATER_LEVEL - surface_clearance
	var y := top_y if floor_y >= top_y else r.randf_range(floor_y, top_y)
	return Vector3(x, y, z)


## Random water point near `center` (within radius) that is actually in water.
func random_water_point_near(center: Vector3, radius: float, rng: RandomNumberGenerator = null,
		floor_clearance: float = 1.0, surface_clearance: float = 0.8) -> Vector3:
	var r := rng if rng else _rng
	for i in 8:
		var a := r.randf() * TAU
		var dist := sqrt(r.randf()) * radius
		var x := clampf(center.x + cos(a) * dist, WORLD_MIN.x, WORLD_MAX.x)
		var z := clampf(center.z + sin(a) * dist, WORLD_MIN.y, WORLD_MAX.y)
		var floor_y := get_terrain_height(x, z) + floor_clearance
		var top_y := WATER_LEVEL - surface_clearance
		if floor_y < top_y:
			return Vector3(x, r.randf_range(floor_y, top_y), z)
	return Vector3(center.x, minf(center.y, WATER_LEVEL - surface_clearance), center.z)
