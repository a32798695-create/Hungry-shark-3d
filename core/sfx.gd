extends Node
## Sound service (autoload "Sfx"). All audio is synthesised offline by
## tools/audio/gen_sfx.py into res://assets/audio/*.wav (no third-party audio).
##
## API (safe to call from anywhere, unknown names are ignored):
##   Sfx.play(name, at = null, volume_db = 0.0, pitch = 1.0)
##       at: Vector3 (or Node3D) → positional 3D sound; null → non-positional (UI / player's own sounds).
##   Sfx.play_attached(name, node, volume_db = 0.0, pitch = 1.0) -> AudioStreamPlayer3D
##       Looping sound that follows `node` (engine, siren). Free it with stop_attached().
##   Sfx.stop_attached(player)
##   Sfx.play_music(&"music_menu" | &"music_game"), Sfx.stop_music()
##
## Names: bite, chomp, crunch, gulp, splash_small, splash_big, whoosh, tail_slap,
##        gunshot, bullet_water, bullet_hit, scream, gull, wood_crack, metal_hit,
##        explosion, hurt, frenzy, combo, ui_click, bubbles, heartbeat,
##        engine (loop), siren (loop)
##   v1.1: boss_alarm, boss_roar, sonar_ping, ultrasonic, camera_shutter, net_tear,
##         motor_crank, metal_creak, sub_alarm (loop), cave_ambient (loop)
## Ambience (surf above water / muffled rumble under water) and the low-pass
## "underwater" filter are driven automatically from the current camera position.

const AUDIO_DIR := "res://assets/audio/"
## name -> number of variants (files "<name>_<i>.wav" when > 1, else "<name>.wav").
const VARIANTS := {
	&"ambient_surf": 1, &"ambient_underwater": 1, &"bite": 2, &"bubbles": 1, &"bullet_hit": 1,
	&"bullet_water": 1, &"chomp": 2, &"combo": 1, &"crunch": 1, &"engine": 1, &"explosion": 1,
	&"frenzy": 1, &"gull": 2, &"gulp": 1, &"gunshot": 2, &"heartbeat": 1, &"hurt": 1,
	&"metal_hit": 1, &"music_game": 1, &"music_menu": 1, &"scream": 3, &"siren": 1,
	&"splash_big": 1, &"splash_small": 2, &"tail_slap": 1, &"ui_click": 1, &"whoosh": 1,
	&"wood_crack": 2,
	# v1.1
	&"boss_alarm": 1, &"boss_roar": 1, &"sonar_ping": 1, &"sub_alarm": 1, &"ultrasonic": 1,
	&"camera_shutter": 1, &"net_tear": 1, &"motor_crank": 1, &"metal_creak": 1, &"cave_ambient": 1,
}
const LOOPS: Array[StringName] = [&"engine", &"siren", &"ambient_surf", &"ambient_underwater", &"music_menu",
	&"music_game", &"sub_alarm", &"cave_ambient"]

## Per-sound mix: db offset, unit_size (m at which volume is 0 dB), max_distance (m).
const MIX := {
	&"gunshot": [-2.0, 22.0, 320.0], &"explosion": [2.0, 30.0, 420.0], &"splash_big": [0.0, 18.0, 260.0],
	&"splash_small": [-3.0, 10.0, 140.0], &"scream": [-3.0, 11.0, 150.0], &"gull": [-9.0, 7.0, 110.0],
	&"wood_crack": [0.0, 14.0, 200.0], &"metal_hit": [-3.0, 14.0, 200.0], &"bullet_water": [-6.0, 6.0, 90.0],
	&"bullet_hit": [-2.0, 8.0, 90.0], &"engine": [-8.0, 7.0, 120.0], &"siren": [-6.0, 18.0, 320.0],
	&"bubbles": [-8.0, 5.0, 50.0], &"whoosh": [-6.0, 8.0, 80.0], &"tail_slap": [-3.0, 8.0, 90.0],
	&"bite": [-1.0, 12.0, 120.0], &"chomp": [-2.0, 12.0, 120.0], &"crunch": [-3.0, 10.0, 110.0],
	&"gulp": [-4.0, 8.0, 80.0], &"hurt": [-2.0, 10.0, 100.0], &"combo": [-6.0, 10.0, 100.0],
	&"frenzy": [-3.0, 10.0, 100.0], &"ui_click": [-10.0, 10.0, 60.0], &"heartbeat": [-4.0, 10.0, 60.0],
	&"boss_alarm": [0.0, 30.0, 400.0], &"boss_roar": [2.0, 30.0, 300.0], &"sonar_ping": [-6.0, 25.0, 250.0],
	&"sub_alarm": [-8.0, 15.0, 160.0], &"ultrasonic": [-2.0, 25.0, 200.0], &"camera_shutter": [-6.0, 8.0, 70.0],
	&"net_tear": [-2.0, 10.0, 110.0], &"motor_crank": [-4.0, 10.0, 120.0], &"metal_creak": [-3.0, 18.0, 200.0],
	&"cave_ambient": [-6.0, 25.0, 120.0],
}
const POOL_3D := 24
const POOL_2D := 10
const MIN_RETRIGGER_MS := 45

var _streams: Dictionary = {}          # StringName -> Array[AudioStream]
var _pool3d: Array[AudioStreamPlayer3D] = []
var _pool2d: Array[AudioStreamPlayer] = []
var _next3d: int = 0
var _next2d: int = 0
var _last_play: Dictionary = {}        # StringName -> msec
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_name: StringName = &""
var _surf: AudioStreamPlayer
var _under: AudioStreamPlayer
var _surf_vol: float = 0.0
var _under_vol: float = 0.0
var _underwater: bool = false
var _bus_music: int = -1
var _bus_sfx: int = -1
var _bus_amb: int = -1
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_setup_buses()
	_load_streams()
	_make_pools()
	_make_ambience()
	_apply_volumes()
	EventBus.settings_changed.connect(_on_settings_changed)


# ------------------------------------------------------------------ public API

func play(sound: StringName, at: Variant = null, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var stream := _pick(sound)
	if stream == null:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_play.get(sound, -1000)) < MIN_RETRIGGER_MS:
		return
	_last_play[sound] = now
	var mix: Array = MIX.get(sound, [0.0, 10.0, 140.0])
	var p_scale := maxf(0.05, pitch * _rng.randf_range(0.94, 1.06))
	var pos: Variant = at
	if at is Node3D:
		pos = (at as Node3D).global_position if (at as Node3D).is_inside_tree() else null
	if pos is Vector3:
		var p3 := _take_3d()
		p3.stream = stream
		p3.global_position = pos
		p3.volume_db = float(mix[0]) + volume_db
		p3.unit_size = float(mix[1])
		p3.max_distance = float(mix[2])
		p3.pitch_scale = p_scale
		p3.play()
	else:
		var p2 := _take_2d()
		p2.stream = stream
		p2.volume_db = float(mix[0]) + volume_db
		p2.pitch_scale = p_scale
		p2.play()


func play_attached(sound: StringName, node: Node3D, volume_db: float = 0.0, pitch: float = 1.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.bus = &"SFX"
	var mix: Array = MIX.get(sound, [0.0, 10.0, 140.0])
	p.stream = _pick(sound)
	p.volume_db = float(mix[0]) + volume_db
	p.unit_size = float(mix[1])
	p.max_distance = float(mix[2])
	p.pitch_scale = maxf(0.05, pitch)
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	if is_instance_valid(node):
		node.add_child(p)
		if p.stream != null:
			p.play()
	return p


func stop_attached(p: AudioStreamPlayer3D) -> void:
	if is_instance_valid(p):
		p.stop()
		p.queue_free()


func has_sound(sound: StringName) -> bool:
	return _streams.has(sound)


func play_music(track: StringName, fade_time: float = 1.5) -> void:
	if track == _music_name:
		return
	var stream := _pick(track)
	if stream == null:
		return
	_music_name = track
	var old := _music_a
	_music_a = _music_b
	_music_b = old
	_music_a.stream = stream
	_music_a.volume_db = -40.0
	_music_a.play()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_music_a, "volume_db", 0.0, fade_time)
	if _music_b.playing:
		tw.tween_property(_music_b, "volume_db", -40.0, fade_time)
		tw.chain().tween_callback(_music_b.stop)


func stop_music(fade_time: float = 1.0) -> void:
	_music_name = &""
	for m in [_music_a, _music_b]:
		if m.playing:
			var tw := create_tween()
			tw.tween_property(m, "volume_db", -40.0, fade_time)
			tw.tween_callback(m.stop)


func is_underwater() -> bool:
	return _underwater


# ------------------------------------------------------------------ setup

func _setup_buses() -> void:
	_bus_music = _ensure_bus(&"Music")
	_bus_sfx = _ensure_bus(&"SFX")
	_bus_amb = _ensure_bus(&"Ambience")
	for b in [_bus_sfx, _bus_amb]:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 850.0
		lp.resonance = 0.6
		AudioServer.add_bus_effect(b, lp, 0)
		AudioServer.set_bus_effect_enabled(b, 0, false)
	var mlp := AudioEffectLowPassFilter.new()
	mlp.cutoff_hz = 1600.0
	AudioServer.add_bus_effect(_bus_music, mlp, 0)
	AudioServer.set_bus_effect_enabled(_bus_music, 0, false)


func _ensure_bus(bus_name: StringName) -> int:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		return idx
	AudioServer.add_bus()
	idx = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, &"Master")
	return idx


func _load_streams() -> void:
	for sound in VARIANTS:
		var count: int = VARIANTS[sound]
		var list: Array[AudioStream] = []
		for i in count:
			var path := AUDIO_DIR + String(sound) + ("_%d" % (i + 1) if count > 1 else "") + ".wav"
			if not ResourceLoader.exists(path):
				continue
			var s := load(path) as AudioStream
			if s == null:
				continue
			if sound in LOOPS:
				_force_loop(s)
			list.append(s)
		if not list.is_empty():
			_streams[sound] = list


func _force_loop(s: AudioStream) -> void:
	var w := s as AudioStreamWAV
	if w == null or w.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		return
	var frames := 0
	match w.format:
		AudioStreamWAV.FORMAT_8_BITS:
			frames = w.data.size()
		AudioStreamWAV.FORMAT_16_BITS:
			frames = w.data.size() / 2
		AudioStreamWAV.FORMAT_IMA_ADPCM:
			frames = w.data.size() * 2
	if w.stereo:
		frames /= 2
	if frames > 0:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = frames


func _make_pools() -> void:
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = &"SFX"
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		p.attenuation_filter_cutoff_hz = 6000.0
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_pool3d.append(p)
	for i in POOL_2D:
		var q := AudioStreamPlayer.new()
		q.bus = &"SFX"
		q.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(q)
		_pool2d.append(q)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for m in [_music_a, _music_b]:
		m.bus = &"Music"
		m.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(m)


func _make_ambience() -> void:
	_surf = AudioStreamPlayer.new()
	_under = AudioStreamPlayer.new()
	for a in [_surf, _under]:
		a.bus = &"Ambience"
		a.volume_db = -60.0
		a.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(a)
	_surf.stream = _pick(&"ambient_surf")
	_under.stream = _pick(&"ambient_underwater")


func _take_3d() -> AudioStreamPlayer3D:
	for i in POOL_3D:
		var idx := (_next3d + i) % POOL_3D
		if not _pool3d[idx].playing:
			_next3d = (idx + 1) % POOL_3D
			return _pool3d[idx]
	var p := _pool3d[_next3d]
	_next3d = (_next3d + 1) % POOL_3D
	return p


func _take_2d() -> AudioStreamPlayer:
	for i in POOL_2D:
		var idx := (_next2d + i) % POOL_2D
		if not _pool2d[idx].playing:
			_next2d = (idx + 1) % POOL_2D
			return _pool2d[idx]
	var p := _pool2d[_next2d]
	_next2d = (_next2d + 1) % POOL_2D
	return p


func _pick(sound: StringName) -> AudioStream:
	var list: Array = _streams.get(sound, [])
	if list.is_empty():
		return null
	return list[_rng.randi() % list.size()]


# ------------------------------------------------------------------ runtime

func _process(delta: float) -> void:
	var surf_target := 0.0
	var under_target := 0.0
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp else null
	var under := false
	if cam and cam.is_inside_tree():
		var cp := cam.global_position
		under = cp.y < WorldInfo.get_water_height(cp.x, cp.z) - 0.05
		if under:
			under_target = 1.0
		else:
			var d := absf(WorldInfo.get_shore_distance(cp.x, cp.z))
			var height_fade := clampf(1.0 - (cp.y - 2.0) / 60.0, 0.3, 1.0)
			surf_target = clampf(1.0 - d / 220.0, 0.3, 1.0) * height_fade
	if under != _underwater:
		_underwater = under
		AudioServer.set_bus_effect_enabled(_bus_sfx, 0, under)
		AudioServer.set_bus_effect_enabled(_bus_amb, 0, under)
		AudioServer.set_bus_effect_enabled(_bus_music, 0, under)
	var k := clampf(delta * 3.0, 0.0, 1.0)
	_surf_vol = lerpf(_surf_vol, surf_target, k)
	_under_vol = lerpf(_under_vol, under_target, k)
	_set_amb(_surf, _surf_vol)
	_set_amb(_under, _under_vol * 0.9)


func _set_amb(p: AudioStreamPlayer, v: float) -> void:
	if p.stream == null:
		return
	if v < 0.01:
		if p.playing:
			p.stop()
		return
	if not p.playing:
		p.play()
	p.volume_db = linear_to_db(v)


func _on_settings_changed(_key: StringName) -> void:
	_apply_volumes()


func _apply_volumes() -> void:
	_set_bus(0, GameSettings.master_volume)
	_set_bus(_bus_music, GameSettings.music_volume)
	_set_bus(_bus_sfx, GameSettings.sfx_volume)
	_set_bus(_bus_amb, GameSettings.sfx_volume * 0.85)


func _set_bus(idx: int, v: float) -> void:
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, v <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.001)))
