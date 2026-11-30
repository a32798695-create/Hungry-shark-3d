extends Node3D
## Gameplay world (res://world/world.tscn): terrain + collision, ocean surface, sky/sun,
## underwater atmosphere & effects, beach and seabed decoration, graphics presets.
##
## Public API:
##   get_environment() -> Environment
##   get_sun() -> DirectionalLight3D
##   is_camera_underwater() -> bool
##   get_beach_spots() -> Array[Dictionary]   # {position, yaw, type: &"lounger"|&"towel"|&"umbrella"}
##   get_landmarks() -> Dictionary            # named positions (pier, wreck, plane, beach_bar, towers…,
##                                            #   v1.1: cave entrances "cave_firefly_reef", "cave_cathedral_west"…)
##   on_game_ready(ctx)                       # called by res://main/game.gd

const TerrainBuilder := preload("res://world/terrain/terrain_builder.gd")
const WaterSurface := preload("res://world/water/water_surface.gd")
const Atmosphere := preload("res://world/environment/atmosphere.gd")
const UnderwaterFX := preload("res://world/underwater/underwater_fx.gd")
const GraphicsApplier := preload("res://world/graphics/graphics_applier.gd")
const Decorator := preload("res://world/props/decorator.gd")
## v1.1 cave layout (static data owned by the caves module); optional.
const CAVE_LAYOUT_PATH := "res://caves/cave_layout.gd"

## Set false for quick tests.
@export var build_decor := true
@export var decor_seed := 20261129

var terrain: Node3D
var water: MeshInstance3D
var atmosphere: Node3D
var underwater_fx: Node3D
var graphics: Node
var decor: Node3D
var _camera_underwater := false


func _ready() -> void:
	atmosphere = Atmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)

	terrain = TerrainBuilder.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.build()

	water = WaterSurface.new()
	water.name = "Ocean"
	add_child(water)

	underwater_fx = UnderwaterFX.new()
	underwater_fx.name = "UnderwaterFX"
	add_child(underwater_fx)

	if build_decor:
		decor = Decorator.new()
		decor.name = "Decor"
		add_child(decor)
		decor.build_world(decor_seed, float(GameSettings.get_q("detail_density", 1.0)))

	graphics = GraphicsApplier.new()
	graphics.name = "GraphicsApplier"
	graphics.atmosphere = atmosphere
	graphics.water = water
	graphics.underwater = underwater_fx
	graphics.decor = decor
	add_child(graphics)
	graphics.apply()


func on_game_ready(_ctx: Dictionary) -> void:
	pass


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var p := cam.global_position
	water.follow(p)
	var surface := WorldInfo.get_water_height(p.x, p.z)
	_camera_underwater = p.y < surface - 0.04
	atmosphere.update_camera(p, _camera_underwater, graphics.wants_volumetric_fog())
	water.set_under_color(atmosphere.under_color)
	var sun_dir: Vector3 = -atmosphere.sun.global_transform.basis.z
	underwater_fx.update_camera(p, _camera_underwater, atmosphere.depth_factor, atmosphere.under_color, sun_dir)


func get_environment() -> Environment:
	return atmosphere.environment


func get_sun() -> DirectionalLight3D:
	return atmosphere.sun


func is_camera_underwater() -> bool:
	return _camera_underwater


func get_beach_spots() -> Array:
	return decor.spots if decor else []


func get_landmarks() -> Dictionary:
	var out: Dictionary = decor.landmarks.duplicate() if decor else {}
	if ResourceLoader.exists(CAVE_LAYOUT_PATH):
		var layout: Script = load(CAVE_LAYOUT_PATH)
		if layout:
			out.merge(layout.call("get_landmarks"), true)
	return out
