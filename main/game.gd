extends Node3D
## Gameplay composition root. Instances every module's entry scene, then calls
## `on_game_ready(ctx)` on each module root that implements it, where
## ctx = { "game", "world", "player", "camera", "ecosystem", "boats", "hud",
##         "caves", "subs", "boss" }  (v1.1 modules may be null when missing).

const WORLD_SCENE := "res://world/world.tscn"
const PLAYER_SCENE := "res://player/shark.tscn"
const CAMERA_SCENE := "res://player/shark_camera.tscn"
const ECOSYSTEM_SCENE := "res://ecosystem/ecosystem.tscn"
const BOATS_SCENE := "res://boats/boat_manager.tscn"
const HUD_SCENE := "res://ui/hud.tscn"
# v1.1 modules
const BOSS_SCENE := "res://boss/boss_manager.tscn"
const SUBS_SCENE := "res://subs/sub_manager.tscn"
const CAVES_SCENE := "res://caves/cave_system.tscn"

var world: Node
var player: Node3D
var camera: Node
var ecosystem: Node
var boats: Node
var hud: Node
var boss: Node
var subs: Node
var caves: Node


func _ready() -> void:
	GameState.begin_run()
	world = _spawn(WORLD_SCENE, "World")
	caves = _spawn(CAVES_SCENE, "Caves")
	player = _spawn(PLAYER_SCENE, "Player") as Node3D
	if player:
		player.global_position = WorldInfo.PLAYER_SPAWN
		GameState.player = player
	camera = _spawn(CAMERA_SCENE, "SharkCamera")
	if camera and player and camera.has_method("set_target"):
		camera.set_target(player)
	if camera is Camera3D:
		(camera as Camera3D).make_current()
	ecosystem = _spawn(ECOSYSTEM_SCENE, "Ecosystem")
	boats = _spawn(BOATS_SCENE, "Boats")
	subs = _spawn(SUBS_SCENE, "Subs")
	boss = _spawn(BOSS_SCENE, "Boss")
	hud = _spawn(HUD_SCENE, "HUD")

	var ctx := {
		"game": self, "world": world, "player": player, "camera": camera,
		"ecosystem": ecosystem, "boats": boats, "hud": hud,
		"caves": caves, "subs": subs, "boss": boss,
	}
	for m in [world, caves, player, camera, ecosystem, boats, subs, boss, hud]:
		if m and m.has_method("on_game_ready"):
			m.on_game_ready(ctx)
	if player:
		EventBus.player_spawned.emit(player)
	EventBus.game_started.emit()
	Sfx.play_music(&"music_game")


func _spawn(path: String, node_name: String) -> Node:
	if not ResourceLoader.exists(path):
		push_warning("Game: missing module scene %s" % path)
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		push_error("Game: failed to load %s" % path)
		return null
	var node := scene.instantiate()
	node.name = node_name
	add_child(node)
	return node
