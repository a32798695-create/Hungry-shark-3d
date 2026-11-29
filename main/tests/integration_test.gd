extends Node
## End-to-end gameplay smoke test across all modules.
##   godot --headless --path . res://main/tests/integration_test.tscn
## Drives the real game scene through a scripted scenario and prints
## "INTEGRATION OK" / "INTEGRATION FAILED" plus the signals that were observed.

const GAME := preload("res://main/game.tscn")

var game: Node3D
var player: Node3D
var t: float = 0.0
var phase: int = -1
var seen: Dictionary = {}
var notes: PackedStringArray = []
var _phase_start: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for sig in ["prey_eaten", "player_bite", "player_breached", "player_splashdown", "player_damaged",
			"combo_changed", "frenzy_started", "wanted_level_changed", "police_shot", "boat_damaged",
			"boat_sunk", "enemy_shark_killed", "player_died", "game_over", "quality_changed",
			"human_panicked", "show_message", "floating_text", "player_land_changed"]:
		EventBus.connect(sig, _mark.bind(sig).unbind(EventBus.get_signal_list().filter(
			func(s: Dictionary) -> bool: return s["name"] == sig)[0]["args"].size()))
	GameState.begin_run()
	game = GAME.instantiate()
	add_child(game)
	player = GameState.player
	_next()


func _mark(sig: String) -> void:
	seen[sig] = int(seen.get(sig, 0)) + 1


func _next() -> void:
	phase += 1
	_phase_start = t
	print("[it] phase ", phase, " t=", snappedf(t, 0.1))


func _elapsed() -> float:
	return t - _phase_start


func _physics_process(delta: float) -> void:
	t += delta
	if player == null or not is_instance_valid(player):
		_finish("player missing")
		return
	match phase:
		0: # cruise + boost + bites in the shallows
			player.set_touch_vector(Vector2(0.35, 0.0))
			player.set_boost_held(_elapsed() > 1.0 and _elapsed() < 2.5)
			if int(_elapsed() * 2.0) % 2 == 0:
				player.request_bite()
			if _elapsed() > 4.0:
				_next()
		1: # teleport onto a fish school and bite
			var schools := get_tree().get_nodes_in_group(&"fish_school")
			if not schools.is_empty() and _elapsed() < 0.1:
				var entries: Array = Edibles.query(get_tree(), player.global_position, 400.0, 99.0)
				if not entries.is_empty():
					var target: Vector3 = entries[0]["position"]
					player.global_position = target + Vector3(0, 0, 1.5)
			player.set_touch_vector(Vector2.ZERO)
			player.request_bite()
			if _elapsed() > 3.0:
				notes.append("kills after fish phase: %s" % str(GameState.kills))
				_next()
		2: # breach: swim up fast from below the surface
			if _elapsed() < 0.05:
				player.global_position = Vector3(30.0, -6.0, 90.0)
			player.set_touch_vector(Vector2(0.0, 1.0))
			player.set_boost_held(true)
			if _elapsed() > 4.0:
				player.set_boost_held(false)
				_next()
		3: # enemy shark duel (force kill through damage API, then eat the carcass)
			var sharks := get_tree().get_nodes_in_group(&"enemy_shark")
			if sharks.is_empty():
				notes.append("no enemy shark present")
				_next()
			else:
				var s: Node3D = sharks[0]
				if _elapsed() < 0.1:
					player.global_position = s.global_position + Vector3(0, 0, 4.0)
				if not s.is_dead():
					s.apply_damage(60.0, player, s.global_position)
				else:
					player.global_position = s.global_position + Vector3(0, 0, 2.0)
					player.request_bite()
				if _elapsed() > 5.0:
					_next()
		4: # wanted level: report human kills → police should be dispatched
			if _elapsed() < 0.1:
				for i in 6:
					GameState.register_kill(&"human", player.global_position, 100)
			player.global_position = Vector3(0.0, -0.6, 120.0)
			player.set_touch_vector(Vector2(0.2, 0.3))
			if _elapsed() > 12.0:
				notes.append("wanted level %d, police boats %d" % [GameState.wanted_level, get_tree().get_nodes_in_group(&"police_boat").size()])
				_next()
		5: # sink a boat with bites / damage, passengers fall overboard
			var boats := get_tree().get_nodes_in_group(&"boat")
			if boats.is_empty():
				notes.append("no boats present")
				_next()
			else:
				var b: Node3D = boats[0]
				if is_instance_valid(b) and not b.is_dead():
					player.global_position = b.global_position + Vector3(0, -1.2, 2.0)
					b.apply_damage(40.0, player, b.global_position)
				player.request_bite()
				if _elapsed() > 8.0:
					notes.append("humans overboard/edible: %d" % get_tree().get_nodes_in_group(&"human").size())
					_next()
		6: # cycle graphics presets live + pause/unpause
			var q := int(_elapsed() / 0.7)
			if q <= 3 and GameSettings.quality != q:
				GameSettings.set_quality(q)
			if _elapsed() > 3.0 and _elapsed() < 3.1:
				GameState.set_paused(true)
			if _elapsed() > 3.3 and get_tree().paused:
				GameState.set_paused(false)
			if _elapsed() > 4.0:
				GameSettings.set_quality(2)
				_next()
		7: # beach: launch onto the sand
			if _elapsed() < 0.05:
				var x := 0.0
				var z := WorldInfo.get_shore_z(x) + 6.0
				player.global_position = Vector3(x, -0.4, z)
			player.set_touch_vector(Vector2(0.0, 0.6))
			player.set_boost_held(true)
			if _elapsed() > 5.0:
				player.set_boost_held(false)
				notes.append("on land: %s" % str(player.is_on_land()))
				_next()
		8: # death → game over panel
			if _elapsed() < 0.1:
				player.apply_damage(9999.0, null, player.global_position)
			if seen.has("game_over") or _elapsed() > 6.0:
				_finish("")


func _finish(reason: String) -> void:
	set_physics_process(false)
	print("[it] signals: ", seen)
	for n in notes:
		print("[it] ", n)
	print("[it] score=", GameState.score, " kills=", GameState.kills)
	var required := ["prey_eaten", "player_bite", "wanted_level_changed", "boat_damaged", "player_died", "game_over"]
	var missing: PackedStringArray = []
	for r in required:
		if not seen.has(r):
			missing.append(r)
	if reason != "" or not missing.is_empty():
		print("INTEGRATION FAILED ", reason, " missing=", missing)
	else:
		print("INTEGRATION OK")
	get_tree().paused = false
	get_tree().quit()
