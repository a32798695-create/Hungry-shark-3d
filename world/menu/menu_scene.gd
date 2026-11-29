extends Node3D
## Live 3D beach behind the main menu (res://world/menu/menu_scene.tscn).
## Own camera looking along the shoreline (sea + sky on the LEFT for the menu UI,
## beach / palms / people on the right), slow camera drift, a shark fin circling in
## the sea, seagulls, sunbathers, walkers and swimmers.

const TerrainBuilder := preload("res://world/terrain/terrain_builder.gd")
const WaterSurface := preload("res://world/water/water_surface.gd")
const Atmosphere := preload("res://world/environment/atmosphere.gd")
const GraphicsApplier := preload("res://world/graphics/graphics_applier.gd")
const Decorator := preload("res://world/props/decorator.gd")

const HUMAN_SCENE := "res://ecosystem/humans/human.tscn"
const SHARK_SCENE := "res://player/shark_visual.tscn"
const GULLS_SCENE := "res://ecosystem/birds/seagull_flock.tscn"

const CAM_X := 46.0
const LOOK_X := -40.0

var camera: Camera3D
var atmosphere: Node3D
var water: MeshInstance3D
var decor: Node3D
var graphics: Node
var shark: Node3D
var _t := 0.0
var _shark_angle := 0.0
var _splash_timer := 2.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 4242
	atmosphere = Atmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)

	var terrain := TerrainBuilder.new()
	terrain.name = "Terrain"
	terrain.area_min = Vector2(-240.0, -250.0)
	terrain.area_max = Vector2(150.0, 190.0)
	terrain.outer_margin = 260.0
	terrain.outer_spacing = 16.0
	terrain.build_collision = false
	terrain.spacing_override = 2.0
	add_child(terrain)
	terrain.build()

	water = WaterSurface.new()
	water.name = "Ocean"
	add_child(water)

	decor = Decorator.new()
	decor.name = "Decor"
	add_child(decor)
	decor.build_menu(777, Vector2(-170.0, -175.0), Vector2(90.0, 120.0))

	camera = Camera3D.new()
	camera.name = "MenuCamera"
	camera.fov = 52.0
	camera.near = 0.1
	camera.far = 700.0
	add_child(camera)
	camera.make_current()

	graphics = GraphicsApplier.new()
	graphics.name = "GraphicsApplier"
	graphics.atmosphere = atmosphere
	graphics.water = water
	graphics.decor = decor
	add_child(graphics)
	graphics.apply()
	# The menu always shows the full horizon regardless of the preset's view distance.
	atmosphere.set_view_distance(maxf(float(GameSettings.get_q("view_distance", 300.0)), 420.0))

	_spawn_people()
	_spawn_shark()
	_spawn_gulls()
	_update_camera(0.0)


func _process(delta: float) -> void:
	_t += delta
	_update_camera(_t)
	water.follow(camera.global_position)
	_update_shark(delta)
	_splash_timer -= delta
	if _splash_timer <= 0.0:
		_splash_timer = _rng.randf_range(1.5, 3.5)
		var x := _rng.randf_range(-70.0, 30.0)
		var p := Vector3(x, 0.0, WorldInfo.get_shore_z(x) + _rng.randf_range(1.0, 5.0))
		if FX.has_method("splash"):
			FX.splash(p, _rng.randf_range(0.3, 0.7))


func _update_camera(t: float) -> void:
	var cx := CAM_X + sin(t * 0.05) * 6.0
	var cz := WorldInfo.get_shore_z(cx) + 15.0 + sin(t * 0.07) * 2.0
	camera.global_position = Vector3(cx, 3.4 + sin(t * 0.11) * 0.35, cz)
	var lx := LOOK_X + sin(t * 0.04) * 5.0
	var target := Vector3(lx, 3.0, WorldInfo.get_shore_z(lx) - 6.0)
	camera.look_at(target, Vector3.UP)


# ------------------------------------------------------------------ inhabitants

func _spawn_people() -> void:
	if not ResourceLoader.exists(HUMAN_SCENE):
		return
	var scene := load(HUMAN_SCENE) as PackedScene
	if scene == null:
		return
	var placed := 0
	for s in decor.spots:
		var spot: Dictionary = s
		var p: Vector3 = spot["position"]
		if p.x < -110.0 or p.x > 40.0 or placed >= 16 or _rng.randf() < 0.35:
			continue
		var h := scene.instantiate()
		var typ: StringName = spot["type"]
		if typ == &"stand":
			h.set(&"initial_mode", &"menu")
		elif typ == &"towel":
			h.set(&"initial_mode", &"sunbathe")
		else:
			h.set(&"initial_mode", &"sit")
		h.set(&"allow_panic", false)
		if h is Node3D:
			(h as Node3D).position = p
			(h as Node3D).rotation.y = float(spot["yaw"]) + PI
		add_child(h)
		placed += 1
	# Strollers along the wet sand and swimmers in the shallows.
	for i in 9:
		var x := _rng.randf_range(-100.0, 30.0)
		var walk := i < 6
		var d := _rng.randf_range(-11.0, -4.0) if walk else _rng.randf_range(4.0, 12.0)
		var z := WorldInfo.get_shore_z(x) + d
		var h2 := scene.instantiate()
		h2.set(&"initial_mode", &"menu" if walk else &"swim")
		h2.set(&"allow_panic", false)
		if not walk:
			h2.set(&"outfit", &"swimmer")
		if h2 is Node3D:
			(h2 as Node3D).position = Vector3(x, WorldInfo.get_terrain_height(x, z) if walk else 0.0, z)
			(h2 as Node3D).rotation.y = _rng.randf() * TAU
		add_child(h2)


func _spawn_shark() -> void:
	if not ResourceLoader.exists(SHARK_SCENE):
		return
	var scene := load(SHARK_SCENE) as PackedScene
	if scene == null:
		return
	shark = scene.instantiate() as Node3D
	if shark == null:
		return
	shark.name = "MenuShark"
	shark.set(&"body_length", 6.0)
	add_child(shark)
	if shark.has_method("set_swim"):
		shark.set_swim(0.7)


func _shark_point(a: float) -> Vector3:
	var c := Vector3(6.0, 0.0, WorldInfo.get_shore_z(6.0) + 21.0)
	return c + Vector3(cos(a) * 11.0, 0.0, sin(a) * 4.5)


func _update_shark(delta: float) -> void:
	if shark == null:
		return
	_shark_angle += delta * 0.16
	var p := _shark_point(_shark_angle)
	var ahead := _shark_point(_shark_angle + 0.05)
	var wy := WorldInfo.get_water_height(p.x, p.z)
	p.y = wy - 0.42 + sin(_t * 0.9) * 0.06
	ahead.y = p.y
	shark.global_position = p
	shark.look_at(ahead, Vector3.UP)
	if shark.has_method("set_turn"):
		shark.set_turn(-0.35)
	if FX.has_method("wake") and fmod(_t, 0.12) < delta:
		FX.wake(Vector3(p.x, wy, p.z), (ahead - p).normalized(), 0.6)


func _spawn_gulls() -> void:
	if not ResourceLoader.exists(GULLS_SCENE):
		return
	var scene := load(GULLS_SCENE) as PackedScene
	if scene == null:
		return
	var g := scene.instantiate()
	if g is Node3D:
		(g as Node3D).position = Vector3(-20.0, 0.0, WorldInfo.get_shore_z(-20.0) + 8.0)
	g.set(&"radius", 30.0)
	add_child(g)
