extends Node
## v1.1 research vessel brain: 2–3 scientists, a spinning radar, slow survey
## transects in the deep zone.
##   * Shark visible nearby → scientists raise their cameras and photograph it
##     (FX.camera_flash, Sfx camera_shutter, EventBus.shark_photographed) and the
##     ship drops research buoys next to it (research_buoy.gd, max 3 at a time).
##   * Hull attacked → siren + amber beacon and an ultrasonic repeller pulse every
##     few seconds (Sfx ultrasonic, FX.sonic_ring, EventBus.sonic_pulse(origin,
##     PULSE_RADIUS, 1.0)) until it has been calm for ALARM_TIME seconds.

const Buoy := preload("res://boats/scripts/research_buoy.gd")
const SEE_RADIUS := 38.0
const VISIBLE_DEPTH := 6.0
const PHOTO_COOLDOWN := 3.2
const BUOY_COOLDOWN := 9.0
const MAX_BUOYS := 3
const PULSE_RADIUS := 25.0
const PULSE_INTERVAL := 4.0
const ALARM_TIME := 22.0

var boat: RigidBody3D = null
var scientists: Array[Node3D] = []
var photos_taken: int = 0
var buoys_dropped: int = 0
var pulses: int = 0

var _rng := RandomNumberGenerator.new()
var _radar: Node3D
var _beacon_mat: StandardMaterial3D
var _beacon_light: OmniLight3D
var _think_t: float = 0.0
var _photo_t: float = 1.0
var _buoy_t: float = 2.5
var _seen_t: float = 0.0
var _alarm_t: float = 0.0
var _pulse_t: float = 0.0
var _siren: AudioStreamPlayer3D = null
var _buoys: Array[Node3D] = []
var _photo_idx: int = 0
var _nav_t: float = 0.0


func setup(b: RigidBody3D) -> void:
	boat = b
	_rng.randomize()
	var info: Dictionary = boat.get("info")
	_radar = info.get("radar") as Node3D
	_beacon_mat = info.get("beacon_mat") as StandardMaterial3D
	_beacon_light = info.get("beacon_light") as OmniLight3D
	var spots: Array = info.get("crew_spots", [])
	var count := 3 if _rng.randf() < 0.6 else 2
	for i in mini(count, spots.size()):
		var d: Dictionary = spots[i]
		var h: Node3D = boat.call("spawn_person", &"scientist", &"stand", d["pos"], float(d["rot"]))
		scientists.append(h)
	boat.call("hold_station", _rng.randf_range(20.0, 40.0))
	_nav_t = _rng.randf_range(20.0, 40.0)


func on_boat_destroyed() -> void:
	_stop_alarm()
	scientists.clear()


func on_attacked(_by: Node3D) -> void:
	_start_alarm()


func on_damaged(_amount: float, source: Node, _hit_position: Vector3) -> void:
	if source != null and source.is_in_group(&"player"):
		_start_alarm()


func is_alarm_active() -> bool:
	return _alarm_t > 0.0


func _process(delta: float) -> void:
	if boat == null:
		return
	if is_instance_valid(_radar) and not boat.call("is_dead"):
		_radar.rotate_y(delta * 2.6)
	if _alarm_t > 0.0 and _beacon_mat:
		var ph := fmod(Time.get_ticks_msec() * 0.001, 0.7)
		_beacon_mat.emission_energy_multiplier = 7.0 if ph < 0.35 else 1.0
		if is_instance_valid(_beacon_light):
			_beacon_light.light_energy = 3.0 if ph < 0.35 else 0.6


func _physics_process(delta: float) -> void:
	if boat == null or boat.call("is_dead"):
		return
	# survey transects: hold station, then move slowly to a new deep-water point
	_nav_t -= delta
	if _nav_t <= 0.0:
		_nav_t = _rng.randf_range(35.0, 60.0)
		var st := StringName(boat.call("get_state_name"))
		if st == &"anchored":
			var p := boat.global_position + Vector3(_rng.randf_range(-70.0, 70.0), 0.0, _rng.randf_range(-30.0, 60.0))
			p.z = maxf(p.z, WorldInfo.get_shore_z(p.x) + WorldInfo.ZONE_REEF_END + 25.0)
			boat.call("cruise_to", WorldInfo.clamp_to_world(p), 0.45)
		else:
			boat.call("hold_station", _rng.randf_range(25.0, 45.0))
	# alarm: siren + repeller pulses
	if _alarm_t > 0.0:
		_alarm_t -= delta
		_pulse_t -= delta
		if _pulse_t <= 0.0:
			_pulse_t = PULSE_INTERVAL
			_pulse()
		if _alarm_t <= 0.0:
			_stop_alarm()
	_photo_t -= delta
	_buoy_t -= delta
	_think_t -= delta
	if _think_t > 0.0:
		return
	_think_t = 0.25
	var pl: Node3D = boat.call("get_player_node")
	var seen := pl != null and _shark_visible(pl)
	if seen:
		_seen_t = 6.0
		_observe(pl)
	else:
		_seen_t -= 0.25
		if _seen_t <= 0.0:
			for h in scientists:
				if is_instance_valid(h) and h.get("mode") == &"photo":
					h.call("set_mode", &"stand")


func _shark_visible(pl: Node3D) -> bool:
	if pl.has_method("is_dead") and pl.call("is_dead"):
		return false
	if pl.global_position.distance_to(boat.global_position) > SEE_RADIUS:
		return false
	if pl.has_method("is_airborne") and pl.call("is_airborne"):
		return true
	var wy := WorldInfo.get_water_height(pl.global_position.x, pl.global_position.z)
	return wy - pl.global_position.y < VISIBLE_DEPTH


func _observe(pl: Node3D) -> void:
	var target := pl.global_position
	for h in scientists:
		if not is_instance_valid(h) or h.get_parent() != boat:
			continue
		if h.get("mode") == &"stand" or h.get("mode") == &"scared":
			h.call("set_mode", &"photo")
		# turn to face the shark (yaw only, in the boat frame)
		var d := target - h.global_position
		var yaw := atan2(-d.x, -d.z)
		var by := boat.global_rotation.y
		h.rotation.y = lerp_angle(h.rotation.y, yaw - by, 0.5)
	if _photo_t <= 0.0:
		_photo_t = PHOTO_COOLDOWN * _rng.randf_range(0.8, 1.3)
		_take_photo(target)
	if _buoy_t <= 0.0:
		_buoy_t = BUOY_COOLDOWN * _rng.randf_range(0.8, 1.4)
		_drop_buoy(target)


func _take_photo(target: Vector3) -> void:
	var shooters: Array[Node3D] = []
	for h in scientists:
		if is_instance_valid(h) and h.get_parent() == boat and h.get("mode") == &"photo":
			shooters.append(h)
	if shooters.is_empty():
		return
	_photo_idx = (_photo_idx + 1) % shooters.size()
	var h: Node3D = shooters[_photo_idx]
	var p: Vector3 = h.call("get_prop_point") if h.has_method("get_prop_point") else h.global_position + Vector3.UP * 1.6
	FX.camera_flash(p, 1.0)
	Sfx.play(&"camera_shutter", p, 0.0, _rng.randf_range(0.95, 1.08))
	photos_taken += 1
	EventBus.shark_photographed.emit(target)


func _drop_buoy(target: Vector3) -> void:
	_buoys.assign(_buoys.filter(func(x: Variant) -> bool: return is_instance_valid(x) and not (x as Node).is_queued_for_deletion()))
	if _buoys.size() >= MAX_BUOYS:
		return
	var info: Dictionary = boat.get("info")
	var drops: Array = info.get("buoy_drops", [])
	if drops.is_empty():
		return
	# the side facing the shark
	var local_t := boat.to_local(target)
	var lp: Vector3 = drops[0] if (local_t.x >= 0.0) == ((drops[0] as Vector3).x >= 0.0) else drops[drops.size() - 1]
	var gp := boat.global_transform * lp
	var b := Buoy.new()
	b.name = "ResearchBuoy"
	var parent := boat.get_parent()
	if parent == null:
		return
	parent.add_child(b)
	b.global_position = gp
	var out := (gp - boat.global_position)
	out.y = 0.0
	out = out.normalized() if out.length() > 0.01 else Vector3.RIGHT
	b.velocity = out * _rng.randf_range(2.0, 3.2) + Vector3.UP * 1.5 + boat.linear_velocity
	_buoys.append(b)
	buoys_dropped += 1
	Sfx.play(&"metal_creak", gp, -6.0, 1.3)


func _start_alarm() -> void:
	if boat == null or boat.call("is_dead"):
		return
	var first := _alarm_t <= 0.0
	_alarm_t = ALARM_TIME
	if first:
		_pulse_t = 0.8
		if _siren == null:
			_siren = Sfx.play_attached(&"siren", boat, 0.0)
		if is_instance_valid(_beacon_light):
			FX.set_local_light_on(_beacon_light, true)
		EventBus.show_message.emit("УЛЬТРАЗВУКОВОЙ ОТПУГИВАТЕЛЬ!", Color(0.5, 0.85, 1.0), 1.8)
		for h in scientists:
			if is_instance_valid(h) and h.get_parent() == boat:
				h.call("set_mode", &"scared")
		_seen_t = 1.5


func _stop_alarm() -> void:
	_alarm_t = 0.0
	if _siren:
		Sfx.stop_attached(_siren)
		_siren = null
	if _beacon_mat:
		_beacon_mat.emission_energy_multiplier = 0.25
	if is_instance_valid(_beacon_light):
		FX.set_local_light_on(_beacon_light, false)


func _pulse() -> void:
	var info: Dictionary = boat.get("info")
	var origin: Vector3 = boat.global_transform * (info.get("transducer", Vector3(0, -1.5, 0)) as Vector3)
	Sfx.play(&"ultrasonic", origin)
	FX.sonic_ring(origin, PULSE_RADIUS, 1.3)
	var cam := boat.get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(origin) < PULSE_RADIUS * 1.4:
		FX.shake(0.18, 0.3)
	pulses += 1
	EventBus.sonic_pulse.emit(origin, PULSE_RADIUS, 1.0)
