extends Node
## Main menu composition: live 3D beach (world module) + left-aligned menu UI (ui module).

const BACKGROUND_SCENE := "res://world/menu/menu_scene.tscn"
const MENU_UI_SCENE := "res://ui/main_menu_ui.tscn"


func _ready() -> void:
	GameState.in_game = false
	GameState.player = null
	get_tree().paused = false
	_add_optional(BACKGROUND_SCENE)
	_add_optional(MENU_UI_SCENE)
	Sfx.play_music(&"music_menu")


func _add_optional(path: String) -> Node:
	if not ResourceLoader.exists(path):
		push_warning("MainMenu: missing module scene %s" % path)
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		push_error("MainMenu: failed to load %s" % path)
		return null
	var node := scene.instantiate()
	add_child(node)
	return node
