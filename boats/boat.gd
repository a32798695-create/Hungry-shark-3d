extends RigidBody3D
## Procedural boat (module 4): buoyancy probes on the shared wave function, water
## drag, outboard thrust + waypoint AI, hull HP with visible damage, ramming,
## capsizing, sinking (nose-dive, bubbles, debris, oil) and passengers that fall
## overboard. Set `boat_type` before adding to the tree:
##   &"rowboat", &"speedboat", &"yacht" (civilians) or &"police".
## Groups: boat, damageable (+ police_boat).

signal destroyed(boat: RigidBody3D)

const Builder := preload("res://boats/scripts/boat_builder.gd")
const PoliceCrew := preload("res://boats/scripts/police_crew.gd")
const Placeholder := preload("res://boats/scripts/placeholder_person.gd")
const HUMAN_SCENE_PATH := "res://ecosystem/humans/human.tscn"

enum State { CRUISE, ANCHORED, FLEE, CHASE, LEAVE, SINKING }

const RAM_MIN_SPEED := 4.5
const RAM_DAMAGE_PER_MS := 5.5
const MIN_NAV_DEPTH := 3.2

@export var boat_type: StringName = &"speedboat"
@export var ai_enabled: bool = true
@export var anchored: bool = false
## -1 = random by type.
@export var passenger_count: int = -1

var spec: Dictionary = {}
var info: Dictionary = {}
var max_hp: float = 100.0
var hp: float = 100.0
var state: int = State.CRUISE
var throttle: float = 0.0
var steer: float = 0.0
var passengers: Array[Node3D] = []
var crew: Node = null

var _rng := RandomNumberGenerator.new()
var _probes: PackedVector3Array
var _probe_buoy: PackedFloat32Array
var _target: Vector3 = Vector3.ZERO
var _nav_throttle: float = 0.75
var _state_timer: float = 0.0
var _dead: bool = false
var _sink_t: float = 0.0
var _bow_sink_time: float = 4.5
var _stern_sink_time: float = 9.0
var _capsize_t: float = 0.0
var _ram_cooldown: float = 0.0
var _player_in_zone: bool = false
var _player: Node3D = null
var _engine_snd: AudioStreamPlayer3D = null
var _siren_snd: AudioStreamPlayer3D = null
var _wake_t: float = 0.0
var _bubble_t: float = 0.0
var _smoke: GPUParticles3D = null
var _fire: GPUParticles3D = null
var _submerged: float = 1.0
var _inertia := Vector3.ONE
var _flash_t: float = 0.0
var _panic_said: bool = false
var _avoid_t: float = 0.0


func _ready() -> void:
	_rng.randomize()
	if not Builder.SPECS.has(boat_type):
		boat_type = &"speedboat"
	info = Builder.build(self, boat_type, _rng)
	spec = info["spec"]
	max_hp = float(spec["hp"])
	hp = max_hp
	mass = float(spec["mass"])
	collision_layer = 1 << 3
	collision_mask = (1 << 0) | (1 << 3) | (1 << 4)
	can_sleep = false
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.05
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.15
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = info["com"]
	var L: float = spec["length"]
	var B: float = spec["beam"]
	var H: float = float(spec["draft"]) + float(spec["freeboard"])
	_inertia = Vector3(mass * (L * L + H * H) / 12.0, mass * (L * L + B * B) / 12.0, mass * (B * B + H * H) / 12.0)

	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = info["convex_points"]
	cs.shape = shape
	add_child(cs)

	var zone := Area3D.new()
	zone.name = "RamZone"
	zone.collision_layer = 0
	zone.collision_mask = 1 << 1
	zone.monitorable = false
	var zs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(B + 1.8, H + 2.4, L + 1.8)
	zs.shape = box
	zs.position = Vector3(0, (float(spec["freeboard"]) - float(spec["draft"])) * 0.5, 0)
	zone.add_child(zs)
	add_child(zone)
	zone.body_entered.connect(_on_zone_body_entered)
	zone.body_exited.connect(_on_zone_body_exited)

	_probes = info["probes"]
	_probe_buoy = PackedFloat32Array()
	_probe_buoy.resize(_probes.size())
	_probe_buoy.fill(1.0)

	add_to_group(&"boat")
	add_to_group(&"damageable")
	if is_police():
		add_to_group(&"police_boat")
		crew = PoliceCrew.new()
		crew.name = "PoliceCrew"
		add_child(crew)
		crew.call("setup", self)
		_siren_snd = Sfx.play_attached(&"siren", self, -2.0)
		state = State.CHASE
	else:
		_spawn_passengers()
		if anchored:
			state = State.ANCHORED
			_state_timer = _rng.randf_range(25.0, 60.0)
	_engine_snd = Sfx.play_attached(&"engine", self, -4.0 if boat_type != &"rowboat" else -9.0)
	_pick_new_target()


# =================================================================== public API

func apply_damage(amount: float, source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void:
	if _dead or amount <= 0.0:
		return
	if hit_position == Vector3.ZERO:
		hit_position = global_position + Vector3.UP * 0.5
	hp = maxf(hp - amount, 0.0)
	var ratio := hp / max_hp
	_set_damage_visual(1.0 - ratio)
	# The hit side loses some buoyancy → the boat lists towards the damage.
	var local := to_local(hit_position)
	var drop := amount / max_hp * 0.35
	for i in _probes.size():
		if signf(_probes[i].x) == signf(local.x) or absf(local.x) < 0.2:
			_probe_buoy[i] = maxf(0.7, _probe_buoy[i] - drop)
	var jolt := Vector3(_rng.randf_range(-0.3, 0.3), -1.0, _rng.randf_range(-0.3, 0.3)) * minf(amount, 60.0) * mass * 0.006
	apply_impulse(jolt, hit_position - global_position)
	FX.debris(hit_position, clampf(amount / 30.0, 0.3, 1.5), info["debris_color"])
	Sfx.play(info["hit_sound"], hit_position)
	EventBus.boat_damaged.emit(self, ratio)
	if source != null and source.is_in_group(&"player"):
		_on_attacked(source as Node3D)
	if hp <= 0.0:
		_destroy(false)
		return
	if ratio < 0.55 and _smoke == null:
		_smoke = FX.create_smoke_emitter(0.8 + float(spec["length"]) * 0.05)
		_smoke.position = info["smoke_local"]
		add_child(_smoke)
	if ratio < 0.28 and _fire == null and boat_type != &"rowboat":
		_fire = FX.create_fire_emitter(0.9)
		_fire.position = (info["smoke_local"] as Vector3) - Vector3(0, 0.35, 0)
		add_child(_fire)


func get_hit_radius() -> float:
	return float(spec.get("length", 6.0)) * 0.42


func is_dead() -> bool:
	return _dead


func is_police() -> bool:
	return boat_type == &"police"


func get_hp_ratio() -> float:
	return hp / max_hp


## Used by the police crew to steer the boat.
func set_nav_target(target: Vector3, throttle_amount: float = 1.0) -> void:
	_target = target
	_nav_throttle = clampf(throttle_amount, 0.0, 1.0)


func set_leaving(v: bool) -> void:
	if _dead:
		return
	if v:
		state = State.LEAVE
		_target = Vector3(global_position.x, 0.0, WorldInfo.WORLD_MAX.y - 20.0)
		if _siren_snd:
			Sfx.stop_attached(_siren_snd)
			_siren_snd = null
	elif is_police():
		state = State.CHASE


func is_leaving() -> bool:
	return state == State.LEAVE


func get_player_node() -> Node3D:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player") as Node3D
	return _player


## Spawns a person (ecosystem human, or a placeholder) as a child of this boat.
func spawn_person(outfit: StringName, mode: StringName, local_pos: Vector3, rot_y: float = 0.0) -> Node3D:
	var h: Node3D = null
	if ResourceLoader.exists(HUMAN_SCENE_PATH):
		var ps := load(HUMAN_SCENE_PATH) as PackedScene
		if ps:
			h = ps.instantiate() as Node3D
	if h == null:
		h = Placeholder.new()
	if "outfit" in h:
		h.set("outfit", outfit)
	if "initial_mode" in h:
		h.set("initial_mode", mode)
	h.position = local_pos
	h.rotation = Vector3(0, rot_y, 0)
	add_child(h)
	if h.has_method("set_mode"):
		h.call("set_mode", mode)
	if h.has_method("set_edible"):
		h.call("set_edible", false)
	passengers.append(h)
	return h


# =================================================================== physics

func _physics_process(delta: float) -> void:
	_ram_cooldown = maxf(_ram_cooldown - delta, 0.0)
	get_player_node()
	_apply_buoyancy()
	if _dead:
		_update_sinking(delta)
		return
	_update_ai(delta)
	_apply_engine()
	_check_capsize(delta)
	_check_ram()
	_update_wake(delta)


func _apply_buoyancy() -> void:
	var n := _probes.size()
	if n == 0:
		return
	var draft: float = spec["draft"]
	var col_h: float = draft + float(spec["freeboard"])
	var w := mass * 9.8 / float(n)
	var xf := global_transform
	var sub := 0.0
	for i in n:
		var p: Vector3 = xf * _probes[i]
		var depth := clampf(WorldInfo.get_water_height(p.x, p.z) - p.y, 0.0, col_h)
		if depth <= 0.0:
			continue
		sub += depth
		var r := p - xf.origin
		var pv := linear_velocity + angular_velocity.cross(r)
		var f := w * (depth / draft) * _probe_buoy[i]
		f -= pv.y * (mass / float(n)) * 2.4 * minf(depth / draft, 1.0)
		apply_force(Vector3.UP * f, r)
	_submerged = clampf(sub / (float(n) * draft), 0.0, 1.5)
	if _submerged <= 0.01:
		return
	var sub_k := minf(_submerged, 1.0)
	var b := xf.basis.orthonormalized()
	var lv := b.inverse() * linear_velocity
	var vert := 1.8 if _dead else 0.9
	var drag := Vector3(-lv.x * 2.6, -lv.y * vert, -lv.z * float(spec["fwd_drag"])) * mass * sub_k
	apply_central_force(b * drag)
	var la := b.inverse() * angular_velocity
	var tq := Vector3(-la.x * _inertia.x * 1.4, -la.y * _inertia.y * 1.6, -la.z * _inertia.z * 0.9) * sub_k
	apply_torque(b * tq)


func _apply_engine() -> void:
	if throttle <= 0.001 and absf(steer) < 0.01:
		return
	var stern: Vector3 = global_transform * (info["stern_local"] as Vector3)
	if stern.y > WorldInfo.get_water_height(stern.x, stern.z) + 0.15:
		return
	var b := global_transform.basis.orthonormalized()
	var fwd := -b.z
	fwd.y = 0.0
	if fwd.length() < 0.1:
		return
	fwd = fwd.normalized()
	var max_speed: float = spec["max_speed"]
	var thrust := throttle * mass * float(spec["fwd_drag"]) * max_speed * 1.05
	apply_central_force(fwd * thrust)
	var speed := linear_velocity.dot(fwd)
	var speed_f := clampf(absf(speed) / 3.0, 0.3, 1.6)
	var yaw := -steer * 0.55 * _inertia.y * 1.6 * float(spec["turn"]) * speed_f
	apply_torque(b.y * yaw)
	if boat_type == &"speedboat" or boat_type == &"police":
		var plane := clampf(speed / max_speed, 0.0, 1.0)
		apply_torque(b.x * _inertia.x * 0.5 * plane * plane)


# =================================================================== AI

func _update_ai(delta: float) -> void:
	if not ai_enabled:
		throttle = move_toward(throttle, 0.0, delta)
		steer = move_toward(steer, 0.0, delta)
		return
	_state_timer -= delta
	var desired := 0.0
	match state:
		State.CRUISE:
			desired = 0.7
			if _flat_dist(_target) < 14.0 or _state_timer < -60.0:
				if (boat_type == &"rowboat" or boat_type == &"yacht") and _rng.randf() < 0.35:
					state = State.ANCHORED
					_state_timer = _rng.randf_range(20.0, 45.0)
				else:
					_pick_new_target()
		State.ANCHORED:
			desired = 0.0
			if _state_timer <= 0.0:
				state = State.CRUISE
				_pick_new_target()
		State.FLEE:
			desired = 1.0
			if _state_timer <= 0.0:
				state = State.CRUISE
				_pick_new_target()
			elif _flat_dist(_target) < 15.0:
				_pick_flee_target()
		State.CHASE:
			desired = _nav_throttle
		State.LEAVE:
			desired = 1.0
	if state == State.ANCHORED:
		throttle = move_toward(throttle, 0.0, delta * 0.5)
		steer = move_toward(steer, 0.0, delta)
		return
	_avoid_t -= delta
	var pos := global_position
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var speed := maxf(linear_velocity.dot(fwd), 0.0)
	var look := pos + fwd * (9.0 + speed * 1.6)
	var steer_target := 0.0
	if _avoid_t <= 0.0 and (WorldInfo.get_depth(look.x, look.z) < MIN_NAV_DEPTH or not WorldInfo.is_inside_world(look, 18.0)):
		_avoid_t = 2.5
		if state == State.CRUISE or state == State.FLEE:
			_pick_new_target()
	var to := _target - pos
	to.y = 0.0
	if _avoid_t > 0.0 and state != State.CHASE:
		# Turn towards open water.
		var away := Vector3(0, 0, 1)
		if not WorldInfo.is_inside_world(look, 18.0):
			away = (Vector3((WorldInfo.WORLD_MIN.x + WorldInfo.WORLD_MAX.x) * 0.5, 0, 200.0) - pos)
			away.y = 0.0
		to = away
	elif state == State.CHASE and WorldInfo.get_depth(look.x, look.z) < MIN_NAV_DEPTH:
		to += Vector3(0, 0, 25.0)
	if to.length() > 0.5:
		var ang := fwd.signed_angle_to(to.normalized(), Vector3.UP)
		steer_target = clampf(-ang * 1.8, -1.0, 1.0)
		desired *= clampf(1.0 - absf(ang) / PI * 0.6, 0.35, 1.0)
	steer = move_toward(steer, steer_target, delta * 2.2)
	throttle = move_toward(throttle, desired, delta * 0.6)


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


func _pick_new_target() -> void:
	var pos := global_position
	var center := pos
	var pl := get_player_node()
	if pl:
		center = pos.lerp(pl.global_position, 0.35)
	for attempt in 24:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(50.0, 150.0)
		var p := center + Vector3(cos(a), 0, sin(a)) * r
		if _good_water(p):
			_target = Vector3(p.x, 0.0, p.z)
			_state_timer = 0.0
			return
	_target = Vector3(pos.x, 0.0, maxf(pos.z + 60.0, WorldInfo.get_shore_z(pos.x) + 80.0))


func _pick_flee_target() -> void:
	var pos := global_position
	var pl := get_player_node()
	var away := Vector3(0, 0, 1)
	if pl:
		away = pos - pl.global_position
		away.y = 0.0
		away = away.normalized() if away.length() > 0.1 else Vector3(0, 0, 1)
	for attempt in 12:
		var dir := away.rotated(Vector3.UP, _rng.randf_range(-0.9, 0.9))
		var p := pos + dir * _rng.randf_range(50.0, 90.0)
		if _good_water(p):
			_target = Vector3(p.x, 0.0, p.z)
			return
	_target = Vector3(pos.x, 0.0, pos.z + 80.0)


func _good_water(p: Vector3) -> bool:
	return WorldInfo.is_inside_world(p, 25.0) and WorldInfo.get_depth(p.x, p.z) > MIN_NAV_DEPTH + 1.0 \
		and WorldInfo.get_shore_distance(p.x, p.z) > 22.0


func _on_attacked(by: Node3D) -> void:
	if is_police():
		return
	if not _panic_said and passengers.size() > 0:
		_panic_said = true
		Sfx.play(&"scream", global_position + Vector3.UP)
		EventBus.human_panicked.emit(global_position)
	if state != State.FLEE:
		state = State.FLEE
		_state_timer = _rng.randf_range(8.0, 14.0)
		_pick_flee_target()


# =================================================================== ramming / capsizing

func _on_zone_body_entered(body: Node) -> void:
	if body.is_in_group(&"player"):
		_player_in_zone = true
		_player = body as Node3D
		_check_ram()


func _on_zone_body_exited(body: Node) -> void:
	if body.is_in_group(&"player"):
		_player_in_zone = false


func _check_ram() -> void:
	if not _player_in_zone or _ram_cooldown > 0.0 or _dead:
		return
	var pl := get_player_node()
	if pl == null or (pl.has_method("is_dead") and pl.call("is_dead")):
		return
	var pv: Vector3 = pl.get("velocity") if "velocity" in pl else Vector3.ZERO
	var rel := pv - linear_velocity
	var to_boat := global_position - pl.global_position
	var speed := rel.length()
	if speed < RAM_MIN_SPEED or to_boat.length() < 0.01:
		return
	var closing := rel.dot(to_boat.normalized())
	if closing < 2.5:
		return
	var airborne: bool = bool(pl.call("is_airborne")) if pl.has_method("is_airborne") else false
	var from_above := airborne and pv.y < -1.5 and pl.global_position.y > global_position.y + 0.3
	var dmg := (speed - 3.0) * RAM_DAMAGE_PER_MS
	if airborne:
		dmg *= 1.5
	if from_above:
		dmg *= 1.4
	if pl.has_method("is_frenzy") and pl.call("is_frenzy"):
		dmg *= 1.5
	var contact := pl.global_position.lerp(global_position, 0.35)
	var dir := rel.normalized()
	var push := dir * minf(speed, 20.0) * mass * 0.09
	if from_above:
		push += Vector3.DOWN * speed * mass * 0.12
	else:
		push += Vector3.UP * speed * mass * 0.035
	apply_impulse(push, contact - global_position)
	_ram_cooldown = 0.7
	if pl.has_method("apply_knockback"):
		pl.call("apply_knockback", -dir * speed * 0.35 + Vector3.UP * 2.0)
	var wy := WorldInfo.get_water_height(contact.x, contact.z)
	FX.splash(Vector3(contact.x, wy, contact.z), 1.0 + speed / 10.0)
	FX.shake(clampf(speed / 18.0, 0.25, 0.85), 0.5)
	FX.hit_stop(0.05)
	Sfx.play(&"splash_big", contact)
	apply_damage(dmg, pl, contact)


func _check_capsize(delta: float) -> void:
	var up_dot := global_transform.basis.y.normalized().dot(Vector3.UP)
	if up_dot < 0.25:
		_capsize_t += delta
	else:
		_capsize_t = maxf(_capsize_t - delta * 2.0, 0.0)
	if _capsize_t > 1.1:
		_destroy(true)


# =================================================================== destruction

func _destroy(capsized: bool) -> void:
	if _dead:
		return
	_dead = true
	state = State.SINKING
	throttle = 0.0
	steer = 0.0
	hp = 0.0
	remove_from_group(&"damageable")
	_set_damage_visual(1.0)
	var pos := global_position
	if crew and crew.has_method("on_boat_destroyed"):
		crew.call("on_boat_destroyed")
	_eject_passengers()
	FX.debris(pos + Vector3.UP * 0.5, 1.6 + float(spec["length"]) * 0.12, info["debris_color"])
	FX.splash(pos, 1.4 + float(spec["length"]) * 0.12)
	FX.shake(0.55, 0.6)
	var motorized := boat_type != &"rowboat"
	if motorized and not capsized and (is_police() or _rng.randf() < 0.5):
		var ep: Vector3 = global_transform * (info["smoke_local"] as Vector3)
		FX.explosion(ep, 1.0 + float(spec["length"]) * 0.08)
		Sfx.play(&"explosion", ep)
	Sfx.play(&"wood_crack", pos)
	FX.surface_patch(pos, float(spec["length"]) * 0.6, 16.0, FX.Patch.OIL, 0.9)
	if _engine_snd:
		Sfx.stop_attached(_engine_snd)
		_engine_snd = null
	if _siren_snd:
		Sfx.stop_attached(_siren_snd)
		_siren_snd = null
	_set_lights(false, false)
	_bow_sink_time = _rng.randf_range(9.0, 12.0) if capsized else _rng.randf_range(3.5, 5.5)
	_stern_sink_time = _rng.randf_range(10.0, 13.0) if capsized else _rng.randf_range(7.0, 10.0)
	var pts := int(spec["score"])
	GameState.add_score(pts)
	EventBus.floating_text.emit(pos + Vector3.UP * 2.5, "+%d" % pts, Color(1.0, 0.85, 0.3))
	if is_police():
		EventBus.show_message.emit("КАТЕР ПОТОПЛЕН!", Color(1.0, 0.85, 0.3), 1.6)
	EventBus.boat_sunk.emit(self, pos, is_police())
	destroyed.emit(self)


func _eject_passengers() -> void:
	var world_parent := get_parent()
	if world_parent == null:
		return
	var B: float = spec["beam"]
	var screamed := false
	for h in passengers:
		if not is_instance_valid(h):
			continue
		var side := 1.0 if h.position.x >= 0.0 else -1.0
		if absf(h.position.x) < 0.1:
			side = 1.0 if _rng.randf() < 0.5 else -1.0
		var local_target := Vector3(side * (B * 0.5 + _rng.randf_range(0.8, 1.8)), 0.0, h.position.z + _rng.randf_range(-0.6, 0.6))
		var gp := global_transform * local_target
		h.reparent(world_parent, true)
		gp.y = WorldInfo.get_water_height(gp.x, gp.z) + 0.2
		h.global_position = gp
		h.global_rotation = Vector3(0, _rng.randf() * TAU, 0)
		if h.has_method("set_mode"):
			h.call("set_mode", &"overboard")
		if h.has_method("set_edible"):
			h.call("set_edible", true)
		FX.splash(gp, 0.6)
		if not screamed:
			screamed = true
			Sfx.play(&"scream", gp)
	passengers.clear()


func _update_sinking(delta: float) -> void:
	_sink_t += delta
	for i in _probes.size():
		var tt := _bow_sink_time if _probes[i].z < 0.0 else _stern_sink_time
		_probe_buoy[i] = minf(_probe_buoy[i], clampf(1.0 - _sink_t / tt, 0.0, 1.0))
	_bubble_t -= delta
	if _bubble_t <= 0.0:
		_bubble_t = 0.25
		var lp := Vector3(_rng.randf_range(-0.4, 0.4) * float(spec["beam"]), 0.0, _rng.randf_range(-0.45, 0.45) * float(spec["length"]))
		var gp := global_transform * lp
		var wy := WorldInfo.get_water_height(gp.x, gp.z)
		if gp.y < wy - 0.3:
			FX.bubbles(gp, 1.2)
		elif gp.y < wy + 0.5 and _rng.randf() < 0.5:
			FX.surface_patch(Vector3(gp.x, wy, gp.z), 1.0 + _rng.randf() * 1.5, 3.0, FX.Patch.FOAM, 0.8)
	if _sink_t > 24.0 or global_position.y < -16.0:
		queue_free()


# =================================================================== visuals

func _process(delta: float) -> void:
	var spin := (8.0 + throttle * 45.0) if not _dead else 0.0
	for m in info.get("motors", []):
		var prop: Node3D = m["prop"]
		if is_instance_valid(prop):
			prop.rotate_object_local(Vector3(0, 0, 1), spin * delta)
		var pivot: Node3D = m["pivot"]
		if is_instance_valid(pivot) and pivot.name == "Outboard":
			pivot.rotation.y = lerpf(pivot.rotation.y, steer * 0.45, minf(delta * 5.0, 1.0))
	if _engine_snd and is_instance_valid(_engine_snd):
		var sp := linear_velocity.length() / maxf(float(spec["max_speed"]), 1.0)
		_engine_snd.pitch_scale = 0.75 + 0.55 * clampf(maxf(sp, throttle), 0.0, 1.3)
	if is_police() and not _dead:
		_flash_t += delta
		var ph := fmod(_flash_t, 0.6)
		var red := ph < 0.08 or (ph > 0.12 and ph < 0.2)
		var blue := (ph > 0.3 and ph < 0.38) or (ph > 0.42 and ph < 0.5)
		_set_lights(red, blue)


func _set_lights(red: bool, blue: bool) -> void:
	var lb: Dictionary = info.get("light_bar", {})
	if lb.is_empty():
		return
	for key in ["red", "blue"]:
		var on := red if key == "red" else blue
		var d: Dictionary = lb[key]
		(d["mat"] as StandardMaterial3D).emission_energy_multiplier = 7.0 if on else 0.35
		(d["light"] as OmniLight3D).light_energy = 3.5 if on else 0.0


func _set_damage_visual(amount: float) -> void:
	for m in info.get("hull_materials", []):
		(m as ShaderMaterial).set_shader_parameter(&"damage", clampf(amount, 0.0, 1.0))


func _update_wake(delta: float) -> void:
	var speed := linear_velocity.length()
	if speed < 1.2:
		return
	_wake_t -= delta
	if _wake_t > 0.0:
		return
	_wake_t = 0.1
	var stern: Vector3 = global_transform * Vector3(0, 0, float(spec["length"]) * 0.5)
	var wy := WorldInfo.get_water_height(stern.x, stern.z)
	if absf(stern.y - wy) > 1.5:
		return
	var fwd := -global_transform.basis.z
	FX.wake(Vector3(stern.x, wy, stern.z), -fwd, clampf(speed / 5.0, 0.2, 2.2))
	if speed > 7.0 and _rng.randf() < 0.25:
		var bow: Vector3 = global_transform * Vector3((1.0 if _rng.randf() < 0.5 else -1.0) * float(spec["beam"]) * 0.4, 0, -float(spec["length"]) * 0.3)
		FX.splash(bow, 0.3)


# =================================================================== passengers

func _spawn_passengers() -> void:
	var seats: Array = info.get("seats", [])
	if seats.is_empty():
		return
	var count := passenger_count
	if count < 0:
		match boat_type:
			&"rowboat":
				count = _rng.randi_range(1, 2)
			&"yacht":
				count = _rng.randi_range(2, 4)
			_:
				count = _rng.randi_range(1, 3)
	var order := range(seats.size())
	order.shuffle()
	# Prefer regular seats first, then sunbathing / standing spots.
	order.sort_custom(func(a: int, b: int) -> bool:
		return int((seats[a] as Dictionary)["mode"] != &"sit") < int((seats[b] as Dictionary)["mode"] != &"sit"))
	for i in mini(count, seats.size()):
		var seat: Dictionary = seats[order[i]]
		var outfit := &"sailor" if (boat_type == &"rowboat" and _rng.randf() < 0.6) else &"beach"
		spawn_person(outfit, seat["mode"], seat["pos"], float(seat["rot"]))
