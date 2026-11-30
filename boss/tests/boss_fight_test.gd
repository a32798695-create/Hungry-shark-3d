extends Node3D
## Scripted boss fight with the REAL player / camera / HUD / boss manager:
## reef → deep crossing (spawn_chance forced to 1) → boss_spawned → fin approaches →
## boss_engaged → autopilot player bites the boss while the boss circles / charges / bites
## → finishing damage → boss_defeated → rewards (score, heal_full, frenzy) → v1.1 HUD alerts
## (sonic pulse stun + ripple, photo flash, searchlight alarm, cave title).
## Prints "[boss_test] PASS/FAIL ..." lines and quits (exit code 0 = all passed).
## Run headless with --fixed-fps 60. Env BOSS_RIPPLE=1 fires a sonic pulse at the start (shader check).

const SharkScene = preload("res://player/shark.tscn")
const CameraScene = preload("res://player/shark_camera.tscn")
const HudScene = preload("res://ui/hud.tscn")
const ManagerScene = preload("res://boss/boss_manager.tscn")

var shark: CharacterBody3D
var cam: Camera3D
var hud: CanvasLayer
var mgr: Node3D
var boss: Node3D

var _t := 0.0
var _phase := "setup"
var _phase_t := 0.0
var _log_t := 0.0
var _results: Array[String] = []
var _fails := 0
var _spawned := false
var _engaged := false
var _defeated := false
var _reward_hp_ok := false
var _reward_frenzy := false
var _boss_hits := 0
var _boss_dmg_to_player := 0.0
var _boss_bites := 0
var _player_bites := 0
var _last_boss_hp := 1000.0
var _heals := 0


func _ready() -> void:
	_build_env()
	GameState.begin_run()
	shark = SharkScene.instantiate()
	add_child(shark)
	var x := 0.0
	shark.global_position = Vector3(x, -9.0, WorldInfo.get_shore_z(x) + WorldInfo.ZONE_REEF_END - 12.0)
	GameState.player = shark
	cam = CameraScene.instantiate()
	add_child(cam)
	cam.call("set_target", shark)
	cam.make_current()
	mgr = ManagerScene.instantiate()
	mgr.set("spawn_chance", 1.0)
	add_child(mgr)
	hud = HudScene.instantiate()
	add_child(hud)
	var ctx := {"player": shark, "boss": mgr, "hud": hud}
	mgr.call("on_game_ready", ctx)
	hud.call("on_game_ready", ctx)
	EventBus.player_spawned.emit(shark)
	EventBus.boss_spawned.connect(func(b: Node3D) -> void:
		_spawned = true
		boss = b)
	EventBus.boss_engaged.connect(func(_b: Node3D) -> void: _engaged = true)
	EventBus.boss_health_changed.connect(func(_b: Node3D, hp: float, _m: float) -> void:
		if hp < _last_boss_hp:
			_boss_hits += 1
		_last_boss_hp = hp)
	EventBus.player_damaged.connect(func(amount: float, source: Node, _hp: float, _m: float) -> void:
		if source and source.is_in_group(&"boss"):
			_boss_dmg_to_player += amount
			if amount >= 60.0:
				_boss_bites += 1)
	EventBus.player_bite.connect(func(_p: Vector3, hit: bool) -> void:
		if hit and _phase == "fight":
			_player_bites += 1)
	EventBus.boss_defeated.connect(func(_b: Node3D, _p: Vector3) -> void:
		_defeated = true
		_reward_hp_ok = is_equal_approx(float(shark.get("hp")), float(shark.get("max_hp")))
		_reward_frenzy = bool(shark.call("is_frenzy")))


func _check(ok: bool, what: String) -> void:
	var line := "[boss_test] %s %s" % ["PASS" if ok else "FAIL", what]
	print(line)
	_results.append(line)
	if not ok:
		_fails += 1


func _set_phase(p: String) -> void:
	print("[boss_test] t=%.1f phase -> %s" % [_t, p])
	_phase = p
	_phase_t = 0.0


func _physics_process(delta: float) -> void:
	# FX.hit_stop() restores by wall-clock time; with --fixed-fps keep the timeline running.
	Engine.time_scale = 1.0
	_t += delta
	_phase_t += delta
	var v := Vector2.ZERO
	var boost := false
	match _phase:
		"setup":
			if OS.get_environment("BOSS_RIPPLE") == "1" and absf(_phase_t - 0.1) < delta * 0.6:
				EventBus.sonic_pulse.emit(shark.global_position + Vector3(0.0, 0.0, 6.0), 20.0, 1.0)
			if _phase_t > 0.3:
				# Cross the reef edge into the deep zone.
				var p := shark.global_position
				shark.global_position = Vector3(p.x, -9.0, WorldInfo.get_shore_z(p.x) + WorldInfo.ZONE_REEF_END + 6.0)
				_set_phase("spawn")
		"spawn":
			if _spawned:
				var bp := boss.global_position
				var d := bp.distance_to(shark.global_position)
				var band := WorldInfo.get_shore_distance(bp.x, bp.z) - WorldInfo.ZONE_REEF_END
				var L := float(boss.call("get_body_length"))
				_check(true, "boss_spawned after reef→deep crossing (rolls=%d)" % int(mgr.call("get_roll_count")))
				_check(d >= 60.0, "spawn distance %.0f m (fin seen approaching)" % d)
				_check(band >= 19.0 and band <= 31.0, "spawn band ZONE_REEF_END + %.1f m" % band)
				_check(is_equal_approx(L, 3.0 * float(shark.call("get_body_length"))), "body length %.2f m = 3 × player" % L)
				_check(boss.is_in_group(&"boss") and boss.is_in_group(&"damageable"), "groups boss + damageable")
				_set_phase("approach")
			elif _phase_t > 2.0:
				_check(false, "boss_spawned after crossing")
				boss = mgr.call("force_spawn")
				_spawned = boss != null
				_set_phase("approach")
		"approach":
			# Hold position near the drop-off; the fin comes to us.
			v = Vector2(0.0, 0.0)
			if _engaged:
				_check(true, "boss_engaged naturally after %.1f s (state %s)" % [_phase_t, boss.call("get_state_name")])
				_set_phase("fight")
			elif _phase_t > 30.0:
				_check(false, "boss_engaged naturally (state %s)" % boss.call("get_state_name"))
				boss.call("force_engage")
				_set_phase("fight")
		"fight":
			var r := _autopilot()
			v = r[0]
			boost = r[1]
			if float(shark.get("hp")) < 110.0:
				shark.call("heal", 180.0)
				_heals += 1
			if (_player_bites >= 4 and _boss_dmg_to_player > 0.0) or _phase_t > 45.0:
				_check(_player_bites >= 1 and _boss_hits >= 1, "player bit the boss %d× (boss hp %.0f)" % [_player_bites, float(boss.get("hp"))])
				_check(_boss_dmg_to_player > 0.0, "boss hurt the player: %.0f HP, %d bite(s) of 60–80 (test heals: %d)" % [_boss_dmg_to_player, _boss_bites, _heals])
				_set_phase("finish")
		"finish":
			if is_instance_valid(boss) and not bool(boss.call("is_dead")) and _phase_t > 0.25:
				_phase_t = 0.0
				boss.call("apply_damage", 150.0, shark, boss.global_position)
			if _defeated:
				_check(true, "boss_defeated emitted")
				_check(GameState.score >= 5000, "score %d (>= 5000)" % GameState.score)
				_check(GameState.get_kill_count(&"megalodon") == 1, "register_kill(&\"megalodon\")")
				_check(_reward_hp_ok, "player.heal_full() on defeat")
				_check(_reward_frenzy, "player.trigger_frenzy() on defeat")
				_check(not boss.is_in_group(&"damageable"), "dead boss left the damageable group")
				_check(not bool(mgr.call("is_boss_alive")), "manager: no boss alive")
				_set_phase("extras")
		"extras":
			if _phase_t < delta * 1.5:
				EventBus.sonic_pulse.emit(shark.global_position + Vector3(4.0, 0.0, 0.0), 25.0, 1.0)
			elif absf(_phase_t - 0.2) < delta * 0.6:
				var alerts := hud.get_node_or_null("Root/Alerts")
				_check(bool(shark.call("is_stunned")), "sonic_pulse → player stunned")
				_check(alerts != null and bool(alerts.call("is_ripple_active")), "sonic_pulse → HUD ripple")
				EventBus.shark_photographed.emit(shark.global_position)
				_check(alerts != null and String(alerts.call("get_banner_text")) == "ВАС СФОТОГРАФИРОВАЛИ!", "shark_photographed → flash + banner")
				EventBus.submarine_alarm.emit(null, shark.global_position)
				_check(alerts != null and String(alerts.call("get_banner_text")) == "ТРЕВОГА! ПРОЖЕКТОР", "submarine_alarm → banner")
				EventBus.cave_entered.emit("Грот Тишины")
				shark.call("trigger_frenzy", 3.0)
				_check(bool(shark.call("is_frenzy")), "trigger_frenzy(3.0) while frenzied")
				var stun_before := bool(shark.call("is_stunned"))
				shark.call("apply_stun", 0.5, Vector3(0, 0, 3))
				_check(stun_before or bool(shark.call("is_stunned")), "apply_stun()")
			elif _phase_t > 3.0:
				_finish()
	shark.call("set_touch_vector", v)
	shark.call("set_boost_held", boost)
	_log_t -= delta
	if _log_t <= 0.0 and boss and is_instance_valid(boss):
		_log_t = 2.0
		var bp := boss.global_position
		print("[boss_test] t=%.1f %s boss=%s hp=%.0f d=%.1f y=%.1f | player hp=%.0f y=%.1f" % [
			_t, _phase, boss.call("get_state_name"), float(boss.get("hp")),
			bp.distance_to(shark.global_position), bp.y, float(shark.get("hp")), shark.global_position.y])


## Steers the player at the closest hit sphere of the boss and bites in range.
func _autopilot() -> Array:
	if boss == null or not is_instance_valid(boss) or bool(boss.call("is_dead")):
		return [Vector2.ZERO, false]
	var pp := shark.global_position
	var target := boss.global_position
	var best := INF
	for n in boss.get_children():
		if n.has_method("get_hit_radius"):
			var d := (n as Node3D).global_position.distance_to(pp)
			if d < best:
				best = d
				target = (n as Node3D).global_position
	var to := target - pp
	var f: Vector3 = shark.call("get_forward")
	var want_yaw := atan2(-to.x, -to.z)
	var cur_yaw := atan2(-f.x, -f.z)
	var dyaw := wrapf(want_yaw - cur_yaw, -PI, PI)
	var ix := clampf(-dyaw * 2.0, -1.0, 1.0)
	var iy := clampf(to.y * 0.25, -1.0, 1.0)
	var mouth: Node3D = shark.call("get_mouth_node")
	if mouth.global_position.distance_to(target) < 4.2:
		shark.call("request_bite")
	return [Vector2(ix, iy), to.length() > 12.0]


func _finish() -> void:
	print("[boss_test] ---- %d check(s) failed ----" % _fails)
	get_tree().quit(1 if _fails > 0 else 0)


func _build_env() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.2, 0.3)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.6, 0.7)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.06, 0.3, 0.42)
	env.fog_density = 0.008
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60, 30, 0)
	add_child(sun)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 8.0
	for iz in 45:
		for ix in 40:
			var xa := -160.0 + ix * step
			var za := 60.0 + iz * step
			var q := [Vector2(xa, za), Vector2(xa + step, za), Vector2(xa, za + step), Vector2(xa + step, za + step)]
			for idx in [0, 2, 1, 1, 2, 3]:
				var c: Vector2 = q[idx]
				st.add_vertex(Vector3(c.x, WorldInfo.get_terrain_height(c.x, c.y), c.y))
	st.generate_normals()
	var ground := MeshInstance3D.new()
	ground.mesh = st.commit()
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.55, 0.5, 0.4)
	ground.material_override = gm
	add_child(ground)
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	water.mesh = pm
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.1, 0.45, 0.6, 0.5)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	water.material_override = wm
	water.position = Vector3(0, 0, 230)
	add_child(water)
