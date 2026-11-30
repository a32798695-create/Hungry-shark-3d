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
# v1.1 bookkeeping
var _boss: Node3D = null
var _fishing: Node3D = null
var _research: Node3D = null
var _sub: Node3D = null
var _boss_reported: bool = false
var _wl_type_max: Dictionary = {}
var _wl_type_phase: Dictionary = {}
var _wl_over: int = 0
var _wl_max: float = 0.0
var _wl_sum: float = 0.0
var _wl_n: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for sig in ["prey_eaten", "player_bite", "player_breached", "player_splashdown", "player_damaged",
			"combo_changed", "frenzy_started", "wanted_level_changed", "police_shot", "boat_damaged",
			"boat_sunk", "enemy_shark_killed", "player_died", "game_over", "quality_changed",
			"human_panicked", "show_message", "floating_text", "player_land_changed",
			# v1.1
			"boss_spawned", "boss_engaged", "boss_defeated", "net_torn", "shark_photographed",
			"sonic_pulse", "buoy_destroyed", "submarine_alarm", "submarine_destroyed",
			"diver_alerted", "cave_entered", "cave_exited"]:
		EventBus.connect(sig, _mark.bind(sig).unbind(EventBus.get_signal_list().filter(
			func(s: Dictionary) -> bool: return s["name"] == sig)[0]["args"].size()))
	GameState.begin_run()
	game = GAME.instantiate()
	add_child(game)
	player = GameState.player
	_next()


func _mark(sig: String) -> void:
	seen[sig] = int(seen.get(sig, 0)) + 1
	if sig == "player_died":
		notes.append("player died in phase %d" % phase)


func _next() -> void:
	phase += 1
	_phase_start = t
	print("[it] phase ", phase, " t=", snappedf(t, 0.1))


func _elapsed() -> float:
	return t - _phase_start


func _physics_process(delta: float) -> void:
	t += delta
	Engine.time_scale = 1.0  # FX.hit_stop restores by wall clock; keep the scripted timeline steady
	if player == null or not is_instance_valid(player):
		_finish("player missing")
		return
	_sample_waterline()
	if phase < 13 and not player.is_dead() and not (phase == 8 and _boss_reported):
		# This is an integration run, not a balance test: wanted level 5 police fire, enemy
		# sharks and the megalodon would otherwise end the run before every system is exercised.
		player.heal(3.0)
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
		8: # v1.1 megalodon: force spawn, fight to the death, check rewards
			if _elapsed() < 0.05:
				player.heal_full()
				var bm: Node = game.get("boss")
				if bm and bm.has_method("force_spawn"):
					_boss = bm.force_spawn()
			if _boss == null or not is_instance_valid(_boss):
				notes.append("megalodon: not spawned")
				_next()
			else:
				player.global_position = _boss.global_position + Vector3(0, 0, 8.0)
				if not _boss.is_dead():
					player.heal(4.0)  # police keep shooting at wanted level 5; keep the shark alive
					if _elapsed() > 2.0:  # let it engage and bite first
						_boss.apply_damage(40.0, player, _boss.global_position)
				elif not _boss_reported:
					_boss_reported = true
					notes.append("megalodon defeated: player hp %.0f/%.0f, frenzy=%s, boss length %.1f m vs player %.1f m" % [
						float(player.get("hp")), float(player.get("max_hp")), str(player.is_frenzy()),
						float(_boss.call("get_body_length")) if _boss.has_method("get_body_length") else -1.0,
						float(player.call("get_body_length"))])
				if (_boss_reported and _elapsed() > 3.0) or _elapsed() > 12.0:
					if not _boss_reported:
						notes.append("megalodon: not defeated in time")
					_next()
		9: # v1.1 fishing trawler + research vessel
			var bmgr: Node = game.get("boats")
			if _elapsed() < 0.05 and bmgr and bmgr.has_method("spawn_boat"):
				var fz := WorldInfo.get_shore_z(60.0) + 90.0
				_fishing = bmgr.spawn_boat(&"fishing", Vector3(60.0, 0.0, fz), 0.0)
				var rz := WorldInfo.get_shore_z(-60.0) + 260.0
				_research = bmgr.spawn_boat(&"research", Vector3(-60.0, 0.0, rz), 0.0)
			if _elapsed() > 0.5 and _elapsed() < 4.0 and is_instance_valid(_fishing):
				player.global_position = _fishing.global_position + Vector3(0, -1.5, 8.0)
				for d in Edibles.find_damageables(get_tree(), _fishing.global_position + Vector3(0, -2.0, 6.0), 10.0, player):
					if d != _fishing:
						d.apply_damage(25.0, player, (d as Node3D).global_position)
			if _elapsed() > 4.0 and _elapsed() < 9.0 and is_instance_valid(_research):
				player.global_position = _research.global_position + Vector3(0, -0.8, 16.0)
				if _elapsed() > 6.0 and not _research.is_dead():
					_research.apply_damage(4.0, player, _research.global_position)
			if _elapsed() > 9.0:
				_next()
		10: # v1.1 submarine: get caught in a searchlight, then destroy it
			if _elapsed() < 0.05:
				var subs := get_tree().get_nodes_in_group(&"submarine")
				if subs.is_empty():
					var sm: Node = game.get("subs")
					if sm and sm.has_method("spawn_submarine"):
						_sub = sm.spawn_submarine(player.global_position, WorldInfo.random_water_point(&"reef"))
				else:
					_sub = subs[0]
			if _sub == null or not is_instance_valid(_sub):
				notes.append("submarine: none")
				_next()
			else:
				if _elapsed() < 4.0 and _sub.has_method("get_lamp_transforms"):
					var lamps: Array = _sub.get_lamp_transforms()
					if not lamps.is_empty():
						var lx: Transform3D = lamps[0]
						player.global_position = lx.origin - lx.basis.z * 10.0
				elif not _sub.is_dead():
					player.global_position = _sub.global_position + Vector3(0, 3.0, 6.0)
					_sub.apply_damage(60.0, player, _sub.global_position)
				if (_sub.is_dead() and _elapsed() > 5.0) or _elapsed() > 12.0:
					_next()
		11: # v1.1 divers: find one and eat it
			var divers := Edibles.query(get_tree(), player.global_position, 900.0, 99.0).filter(
				func(e: Dictionary) -> bool: return e["kind"] == &"diver")
			if not divers.is_empty():
				var fwd: Vector3 = player.get_forward()
				player.global_position = (divers[0]["position"] as Vector3) - fwd * 1.6
				player.velocity = Vector3.ZERO
				player.request_bite()
			if GameState.get_kill_count(&"diver") > 0 or _elapsed() > 6.0:
				notes.append("divers eaten: %d (visible divers %d)" % [GameState.get_kill_count(&"diver"), divers.size()])
				_next()
		12: # v1.1 caves: swim into the first cave's main chamber
			var cs: Node = game.get("caves")
			if cs == null or not cs.has_method("get_caves") or (cs.get_caves() as Array).is_empty():
				notes.append("caves: none")
				_next()
			else:
				var c: Dictionary = cs.get_caves()[0]
				var center: Vector3 = c["center"]
				player.global_position = center
				player.velocity = Vector3.ZERO
				player.set_touch_vector(Vector2.ZERO)
				player.set_boost_held(false)
				if _elapsed() > 4.0:
					notes.append("cave '%s': center free=%s, darkness=%.2f" % [c["name"], str(not WorldInfo.is_inside_solid(center)), WorldInfo.cave_darkness])
					_next()
		13: # death → game over panel
			if _elapsed() < 0.1:
				player.apply_damage(9999.0, null, player.global_position)
			if seen.has("game_over") or _elapsed() > 6.0:
				_finish("")


func _sample_waterline() -> void:
	for b in get_tree().get_nodes_in_group(&"boat"):
		if not is_instance_valid(b) or not b.has_method("get_surface_error"):
			continue
		if b.is_dead() or (b.has_method("get_hp_ratio") and b.get_hp_ratio() < 0.999):
			continue
		var e := absf(float(b.get_surface_error()))
		_wl_max = maxf(_wl_max, e)
		_wl_sum += e
		_wl_n += 1
		if e > 0.25:
			_wl_over += 1
		var bt := str(b.get("boat_type"))
		if e > float(_wl_type_max.get(bt, 0.0)):
			_wl_type_max[bt] = e
			_wl_type_phase[bt] = phase


func _finish(reason: String) -> void:
	set_physics_process(false)
	print("[it] signals: ", seen)
	for n in notes:
		print("[it] ", n)
	print("[it] score=", GameState.score, " kills=", GameState.kills)
	print("[it] waterline (undamaged afloat boats): max %.3f m, mean %.3f m, >0.25 m in %d of %d samples, per type %s at phase %s" % [
		_wl_max, _wl_sum / maxf(1.0, _wl_n), _wl_over, _wl_n, str(_wl_type_max), str(_wl_type_phase)])
	var required := ["prey_eaten", "player_bite", "wanted_level_changed", "boat_damaged", "player_died", "game_over",
		"boss_spawned", "boss_defeated", "net_torn", "sonic_pulse", "submarine_destroyed", "cave_entered"]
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
