extends Node
## v1.1 fishing boat brain: 2–3 fishermen with rods + a skipper, the boat drifts
## with the motor off and a net full of fish hangs from the stern gantry.
## When the shark shows up close (near the surface / airborne) or attacks the
## hull or the net: screams, everyone drops their rods into the water, the skipper
## yanks the starter 2–3 times (Sfx motor_crank, exhaust puffs) and then the boat
## flees at full throttle. After a while it calms down and motors away.

const FishingNet := preload("res://boats/scripts/fishing_net.gd")
const ALERT_RADIUS := 20.0
const VISIBLE_DEPTH := 3.5

enum Phase { FISHING, PANIC, CRANKING, FLEEING, CALM }

var boat: RigidBody3D = null
var net: Node3D = null
var fishermen: Array[Node3D] = []
var skipper: Node3D = null
var phase: int = Phase.FISHING
var crank_attempts: int = 0

var _rng := RandomNumberGenerator.new()
var _think_t: float = 0.0
var _phase_t: float = 0.0
var _crank_needed: int = 2
var _next_crank: float = 0.0
var _threat := Vector3.INF


func setup(b: RigidBody3D) -> void:
	boat = b
	_rng.randomize()
	boat.call("set_engine_running", false)
	boat.call("hold_station")
	var info: Dictionary = boat.get("info")
	# the net + its catch
	net = FishingNet.new()
	net.name = "Net"
	var dens := float(GameSettings.get_q("creature_density", 1.0))
	net.set("fish_total", clampi(roundi(34.0 * dens), 14, 44))
	net.position = info.get("net_local", Vector3(0, -1.5, 6.0))
	boat.add_child(net)
	net.connect(&"torn", _on_net_torn)
	# crew
	var spots: Array = info.get("crew_spots", [])
	var n_fish := 2 if _rng.randf() < 0.55 else 3
	var placed := 0
	for sp in spots:
		var d: Dictionary = sp
		if d["role"] == &"skipper":
			skipper = boat.call("spawn_person", &"fisherman", &"stand", d["pos"], float(d["rot"]))
		elif placed < n_fish:
			var h: Node3D = boat.call("spawn_person", &"fisherman", &"fish", d["pos"], float(d["rot"]))
			fishermen.append(h)
			placed += 1


func on_boat_destroyed() -> void:
	if is_instance_valid(net) and net.has_method("release_all"):
		net.call("release_all")
	phase = Phase.CALM


func on_attacked(by: Node3D) -> void:
	_alarm(by.global_position if is_instance_valid(by) else boat.global_position)


func on_damaged(_amount: float, source: Node, hit_position: Vector3) -> void:
	if source != null and source is Node3D:
		_alarm((source as Node3D).global_position)
	else:
		_alarm(hit_position)


func _on_net_torn(_amount: float, source: Node) -> void:
	var p := net.global_position
	if source != null and source is Node3D:
		p = (source as Node3D).global_position
	_alarm(p)


func _physics_process(delta: float) -> void:
	if boat == null or boat.call("is_dead"):
		return
	_phase_t += delta
	match phase:
		Phase.PANIC:
			if _phase_t > 0.7:
				_set_phase(Phase.CRANKING)
				_next_crank = 0.1
		Phase.CRANKING:
			_next_crank -= delta
			if _next_crank <= 0.0:
				_crank()
		Phase.FLEEING:
			if _phase_t > 4.0:
				for h in fishermen:
					if is_instance_valid(h) and h.get("mode") == &"scared":
						h.call("set_mode", &"stand")
			if StringName(boat.call("get_state_name")) != &"flee" and _phase_t > 3.0:
				_set_phase(Phase.CALM)
				boat.call("cruise_to", boat.global_position + Vector3(_rng.randf_range(-80.0, 80.0), 0.0, _rng.randf_range(30.0, 90.0)), 0.6)
		Phase.CALM:
			# keep motoring around; panic again if the shark returns
			if StringName(boat.call("get_state_name")) == &"anchored":
				boat.call("cruise_to", boat.global_position + Vector3(_rng.randf_range(-80.0, 80.0), 0.0, _rng.randf_range(-40.0, 80.0)), 0.6)
	_think_t -= delta
	if _think_t > 0.0:
		return
	_think_t = 0.25
	if phase == Phase.FISHING or phase == Phase.CALM:
		var pl: Node3D = boat.call("get_player_node")
		if pl and _shark_visible(pl):
			_alarm(pl.global_position)


func _shark_visible(pl: Node3D) -> bool:
	if pl.has_method("is_dead") and pl.call("is_dead"):
		return false
	var d := pl.global_position.distance_to(boat.global_position)
	if d > ALERT_RADIUS:
		return false
	var wy := WorldInfo.get_water_height(pl.global_position.x, pl.global_position.z)
	if pl.has_method("is_airborne") and pl.call("is_airborne"):
		return true
	return wy - pl.global_position.y < VISIBLE_DEPTH or d < 7.0


func _alarm(threat: Vector3) -> void:
	_threat = threat
	match phase:
		Phase.FISHING, Phase.CALM:
			_start_panic()
		Phase.FLEEING:
			boat.call("flee_from", threat, _rng.randf_range(16.0, 22.0))


func _start_panic() -> void:
	var was_fishing := phase == Phase.FISHING
	_set_phase(Phase.PANIC)
	EventBus.human_panicked.emit(boat.global_position)
	var delay := 0.0
	for h in fishermen:
		if not is_instance_valid(h):
			continue
		if h.has_method("drop_prop"):
			h.call("drop_prop")
		h.call("set_mode", &"scared")
		get_tree().create_timer(delay).timeout.connect(_scream.bind(h))
		delay += _rng.randf_range(0.15, 0.4)
	if not was_fishing or bool(boat.call("is_engine_running")):
		# motor already running: just go
		_set_phase(Phase.FLEEING)
		boat.call("flee_from", _threat, _rng.randf_range(16.0, 22.0))
		return
	_crank_needed = _rng.randi_range(2, 3)
	crank_attempts = 0
	if is_instance_valid(skipper):
		var info: Dictionary = boat.get("info")
		skipper.position = info.get("motor_spot", skipper.position)
		skipper.rotation = Vector3(0, PI, 0)
		skipper.call("set_mode", &"crank")


func _scream(h: Node3D) -> void:
	if is_instance_valid(h) and is_instance_valid(boat):
		Sfx.play(&"scream", h.global_position + Vector3.UP * 1.5, 0.0, _rng.randf_range(0.85, 1.25))


func _crank() -> void:
	crank_attempts += 1
	var info: Dictionary = boat.get("info")
	var mp: Vector3 = boat.global_transform * (info.get("motor_spot", Vector3.ZERO) as Vector3)
	var ex: Vector3 = boat.global_transform * (info.get("smoke_local", Vector3.UP) as Vector3)
	Sfx.play(&"motor_crank", mp, 0.0, _rng.randf_range(0.92, 1.08))
	if crank_attempts < _crank_needed:
		FX.smoke_puff(ex, 0.6)
		_next_crank = _rng.randf_range(1.0, 1.4)
		return
	# it catches!
	FX.smoke_puff(ex, 1.4)
	boat.call("set_engine_running", true)
	boat.call("flee_from", _threat if _threat != Vector3.INF else boat.global_position + Vector3(0, 0, -10), _rng.randf_range(16.0, 22.0))
	if is_instance_valid(skipper):
		skipper.call("set_mode", &"stand")
		var spots: Array = info.get("crew_spots", [])
		for sp in spots:
			if (sp as Dictionary)["role"] == &"skipper":
				skipper.position = (sp as Dictionary)["pos"]
				skipper.rotation = Vector3(0, float((sp as Dictionary)["rot"]), 0)
	_set_phase(Phase.FLEEING)


func _set_phase(p: int) -> void:
	phase = p
	_phase_t = 0.0


func get_phase_name() -> StringName:
	return [&"fishing", &"panic", &"cranking", &"fleeing", &"calm"][phase]
