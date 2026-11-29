extends Node
## Run state, score and scene flow (autoload "GameState").

const MENU_SCENE := "res://main/main_menu.tscn"
const GAME_SCENE := "res://main/game.tscn"
const SAVE_PATH := "user://progress.cfg"
## Seconds between EventBus.player_died and EventBus.game_over (death animation time).
const GAME_OVER_DELAY := 2.5

var score: int = 0
var best_score: int = 0
## kind (StringName) -> count, for the current run.
var kills: Dictionary = {}
var time_alive: float = 0.0
var in_game: bool = false
var is_game_over: bool = false
## Mirrors of the wanted system (written by the boats/police module via set_wanted()).
var wanted_level: int = 0
var wanted_heat: float = 0.0
## The current player node (set by res://main/game.gd). May be null in menus.
var player: Node3D = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_progress()
	EventBus.player_died.connect(_on_player_died)


func _process(delta: float) -> void:
	if in_game and not is_game_over and not get_tree().paused:
		time_alive += delta


# ------------------------------------------------------------------ scene flow

func start_game() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file(GAME_SCENE)


func restart() -> void:
	start_game()


func go_to_menu() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	in_game = false
	player = null
	get_tree().change_scene_to_file(MENU_SCENE)


## Called by res://main/game.gd when the gameplay scene is ready.
func begin_run() -> void:
	score = 0
	kills.clear()
	time_alive = 0.0
	wanted_level = 0
	wanted_heat = 0.0
	is_game_over = false
	in_game = true
	EventBus.score_changed.emit(score)


func set_paused(p: bool) -> void:
	if is_game_over and p:
		return
	get_tree().paused = p
	EventBus.game_paused.emit(p)


func toggle_pause() -> void:
	set_paused(not get_tree().paused)


# ------------------------------------------------------------------ scoring

func add_score(points: int) -> void:
	if is_game_over:
		return
	score += points
	EventBus.score_changed.emit(score)


## The ONLY way a kill is reported. Updates stats + score and emits EventBus.prey_eaten.
## `points` should already include combo / frenzy multipliers.
func register_kill(kind: StringName, position: Vector3, points: int) -> void:
	if is_game_over:
		return
	kills[kind] = int(kills.get(kind, 0)) + 1
	add_score(points)
	EventBus.prey_eaten.emit(kind, position, points)


func get_kill_count(kind: StringName) -> int:
	return int(kills.get(kind, 0))


## Called by the wanted system (boats module).
func set_wanted(level: int, heat: float) -> void:
	var changed := level != wanted_level or absf(heat - wanted_heat) > 0.01
	wanted_level = level
	wanted_heat = heat
	if changed:
		EventBus.wanted_level_changed.emit(level, heat)


func get_run_stats() -> Dictionary:
	return {
		"score": score,
		"best_score": best_score,
		"new_best": score >= best_score and score > 0,
		"time_alive": time_alive,
		"kills": kills.duplicate(),
		"humans": get_kill_count(&"human") + get_kill_count(&"police"),
	}


# ------------------------------------------------------------------ game over

func _on_player_died(_cause: String) -> void:
	if is_game_over or not in_game:
		return
	await get_tree().create_timer(GAME_OVER_DELAY, true, false, true).timeout
	trigger_game_over()


func trigger_game_over() -> void:
	if is_game_over:
		return
	is_game_over = true
	var stats := get_run_stats()
	if score > best_score:
		best_score = score
		stats["best_score"] = best_score
		stats["new_best"] = true
		_save_progress()
	EventBus.game_over.emit(stats)


func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "best_score", best_score)
	cfg.save(SAVE_PATH)


func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best_score = int(cfg.get_value("progress", "best_score", 0))
