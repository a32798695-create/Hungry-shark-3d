extends Node3D
## HUD panels without gameplay. M2_UI = pause | settings | over | frenzy | damage (default over).

func _ready() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.35, 0.5)
	we.environment = env
	add_child(we)
	var cam := Camera3D.new()
	add_child(cam)
	var hud: CanvasLayer = load("res://ui/hud.tscn").instantiate()
	add_child(hud)
	GameState.begin_run()
	await get_tree().process_frame
	EventBus.player_stats_changed.emit(64.0, 300.0, 12.0, 100.0, 35.0, 100.0)
	GameState.register_kill(&"fish", Vector3.ZERO, 20)
	GameState.register_kill(&"human", Vector3.ZERO, 100)
	GameState.register_kill(&"human", Vector3.ZERO, 120)
	GameState.register_kill(&"turtle", Vector3.ZERO, 60)
	GameState.register_kill(&"police", Vector3.ZERO, 160)
	GameState.set_wanted(2, 2.5)
	EventBus.combo_changed.emit(4, 1.3)
	var mode := OS.get_environment("M2_UI")
	match mode:
		"pause":
			GameState.set_paused(true)
		"settings":
			GameState.set_paused(true)
			hud.call("_open_settings")
		"frenzy":
			EventBus.frenzy_started.emit(10.0)
			EventBus.frenzy_progress.emit(0.8)
			EventBus.show_message.emit("БЕЗУМИЕ!", Color(1.0, 0.72, 0.12), 3.0)
		"damage":
			EventBus.player_damaged.emit(60.0, null, 64.0, 300.0)
		_:
			GameState.time_alive = 187.0
			EventBus.player_died.emit("Подстрелена полицией")
			GameState.trigger_game_over()
