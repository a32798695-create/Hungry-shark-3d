extends Node3D
## MEGALODON — v1.1 boss (module A, original design). Groups: "boss", "damageable".
##
## Kinematic swimmer (no physics body) steered with WorldInfo: keeps clear of the shore /
## shallow reef, the seabed and registered solids (caves, WorldInfo.get_solid_distance).
## Body length = exactly 3 × player.get_body_length() (fallback 13.5 m).
##
## States: PATROL (cruises the open-ocean band at the surface, the huge dorsal fin cutting the
## water) → HUNT (fin approaching the player) → CIRCLE ⇄ WINDUP (roar) → CHARGE (high-speed
## lunge: bite 60–80 HP or ram + knockback) → RETREAT → CIRCLE …; RETURN to the band when the
## player escapes; DEAD (sinks belly-up; rewards paid once).
##
## EventBus: boss_engaged, boss_disengaged, boss_health_changed, boss_defeated
## (boss_spawned is emitted by res://boss/boss_manager.gd).
## Public: apply_damage(), get_hit_radius(), is_dead(), setup(), despawn(), is_engaged(),
##         get_state_name(), get_hp_ratio(), get_body_length(), get_mouth_position().

const MegalodonVisual = preload("res://boss/megalodon_visual.gd")
const Hitbox = preload("res://boss/megalodon_hitbox.gd")

enum State { PATROL, HUNT, CIRCLE, WINDUP, CHARGE, RETREAT, RETURN, DEAD }
const STATE_NAMES: PackedStringArray = ["patrol", "hunt", "circle", "windup", "charge", "retreat", "return", "dead"]
## Hit spheres along the body: [z offset, radius] in body lengths (+Z = towards the tail).
const HITBOXES := [[-0.31, 0.115], [0.16, 0.085], [0.35, 0.055]]

@export var max_hp: float = 1000.0
@export var defeat_score: int = 5000
@export var bite_damage_min: float = 60.0
@export var bite_damage_max: float = 80.0
@export var ram_damage: float = 22.0
@export var bite_cooldown: float = 3.4
@export var notice_radius: float = 130.0
@export var engage_radius: float = 42.0
@export var lose_radius: float = 125.0
@export var patrol_speed: float = 4.8
@export var hunt_speed: float = 8.0
@export var circle_speed: float = 8.8
@export var charge_speed: float = 21.0
## Body centre depth below the surface while cruising (the dorsal fin sticks out ~2 m).
@export var fin_depth: float = 2.0
## Keeps the body away from the shallow reef / beach (shore distance, metres).
@export var min_shore_distance: float = 95.0
@export var fallback_length: float = 13.5

var hp: float = 1000.0
var state: int = State.PATROL
var body_length: float = 13.5
var patrol_d: float = 190.0
var engaged: bool = false
var player: Node3D
var velocity := Vector3.ZERO
var visual: Node3D

var _rng := RandomNumberGenerator.new()
var _yaw := 0.0
var _pitch := 0.0
var _roll := 0.0
var _speed := 4.0
var _yaw_rate := 0.0
var _want_dir := Vector3.FORWARD
var _want_speed := 4.0
var _want_y := -2.0
var _turn_max := 0.4
var _state_t := 0.0
var _state_len := 4.0
var _circle_dir := 1.0
var _circle_radius := 18.0
var _bite_cd := 0.0
var _ram_cd := 0.0
var _contact_cd := 0.0
var _mouth := 0.1
var _mouth_target := 0.1
var _lose_t := 0.0
var _patrol_dir := 1.0
var _wake_t := 0.0
var _bubble_t := 0.0
var _roar_t := 10.0
var _recent_dmg := 0.0
var _enraged := false
var _dead_t := 0.0
var _rewarded := false
var _hitboxes: Array[Node3D] = []
var _last_hit_frame := -1
var _last_hit_source: Object = null


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"boss")
	add_to_group(Edibles.GROUP_DAMAGEABLE)
	hp = max_hp
	if player == null:
		player = Edibles.get_player(get_tree())
	body_length = _resolve_length()
	visual = MegalodonVisual.new()
	visual.name = "Visual"
	visual.set("body_length", body_length)
	add_child(visual)
	for spec in HITBOXES:
		var hb := Hitbox.new()
		hb.name = "Hitbox%d" % _hitboxes.size()
		hb.boss = self
		add_child(hb)
		_hitboxes.append(hb)
	_place_hitboxes()
	var f := -global_transform.basis.z
	_yaw = atan2(-f.x, -f.z)
	_speed = patrol_speed
	_want_y = WorldInfo.WATER_LEVEL - fin_depth
	_circle_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_apply_transform()


## Called by the boss manager right after spawning.
func setup(p_player: Node3D, p_patrol_d: float = -1.0, face_dir: Vector3 = Vector3.ZERO) -> void:
	if p_player:
		player = p_player
	if p_patrol_d > 0.0:
		patrol_d = p_patrol_d
	var length := _resolve_length()
	if not is_equal_approx(length, body_length):
		body_length = length
		if visual:
			visual.call("set_body_length", body_length)
		_place_hitboxes()
	var flat := Vector3(face_dir.x, 0.0, face_dir.z)
	if flat.length() > 0.01:
		_yaw = atan2(-flat.x, -flat.z)
		_patrol_dir = 1.0 if flat.x >= 0.0 else -1.0
	_apply_transform()


func _resolve_length() -> float:
	if player and is_instance_valid(player) and player.has_method("get_body_length"):
		return 3.0 * float(player.call("get_body_length"))
	return fallback_length


func _place_hitboxes() -> void:
	for i in _hitboxes.size():
		var spec: Array = HITBOXES[i]
		_hitboxes[i].position = Vector3(0.0, 0.0, float(spec[0]) * body_length)
		_hitboxes[i].set("radius", float(spec[1]) * body_length)


# ------------------------------------------------------------------ damageable contract

func get_hit_radius() -> float:
	return body_length * 0.125


func is_dead() -> bool:
	return state == State.DEAD


func apply_damage(amount: float, source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void:
	if state == State.DEAD or amount <= 0.0:
		return
	# Several hit spheres may forward the same blast in one frame: count it once.
	var frame := Engine.get_physics_frames()
	if frame == _last_hit_frame and source == _last_hit_source:
		return
	_last_hit_frame = frame
	_last_hit_source = source
	hp = maxf(0.0, hp - amount)
	var hit := hit_position if hit_position != Vector3.ZERO else global_position
	FX.blood(hit, 1.4 + amount / 35.0)
	FX.bubbles(hit, 0.8)
	if visual:
		visual.call("flash_damage")
		visual.call("set_wounds", 1.0 - hp / max_hp)
	EventBus.boss_health_changed.emit(self, hp, max_hp)
	if hp <= 0.0:
		_die()
		return
	if source is Node3D and (source as Node3D).is_in_group(&"player"):
		player = source as Node3D
		if not engaged:
			_engage()
		if state == State.PATROL or state == State.HUNT or state == State.RETURN:
			_set_state(State.CIRCLE)
	_recent_dmg += amount
	if not _enraged and hp < max_hp * 0.4:
		_enrage()
	if _recent_dmg > 130.0 and (state == State.CIRCLE or state == State.WINDUP):
		_recent_dmg = 0.0
		if visual:
			visual.call("play_thrash")
		_set_state(State.RETREAT)


# ------------------------------------------------------------------ public helpers

func is_engaged() -> bool:
	return engaged


func get_state_name() -> String:
	return STATE_NAMES[state]


func get_hp_ratio() -> float:
	return hp / maxf(max_hp, 1.0)


func get_body_length() -> float:
	return body_length


func get_forward() -> Vector3:
	return Vector3(-sin(_yaw) * cos(_pitch), sin(_pitch), -cos(_yaw) * cos(_pitch))


func get_mouth_position() -> Vector3:
	if visual and visual.has_method("get_mouth_center"):
		return visual.call("get_mouth_center")
	return global_position + get_forward() * body_length * 0.46


## Removes the boss without a defeat (player left the area).
func despawn() -> void:
	if state != State.DEAD:
		engaged = false
		EventBus.boss_disengaged.emit(self)
	queue_free()


## Debug / tests: start the fight right away.
func force_engage() -> void:
	if state == State.DEAD:
		return
	if player == null:
		player = Edibles.get_player(get_tree())
	_engage()
	_set_state(State.CIRCLE)


# ------------------------------------------------------------------ main loop

func _physics_process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	_state_t += dt
	_bite_cd -= dt
	_ram_cd -= dt
	_contact_cd -= dt
	_recent_dmg = maxf(0.0, _recent_dmg - 45.0 * dt)
	if player == null or not is_instance_valid(player):
		player = Edibles.get_player(get_tree())
	if state == State.DEAD:
		_process_dead(dt)
		_update_visual(dt)
		return
	_think(dt)
	_move(dt)
	_player_contact()
	_update_visual(dt)
	_update_fx(dt)


func _player_ok() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return false
	return true


func _player_in_water() -> bool:
	if player.has_method("is_on_land") and bool(player.call("is_on_land")):
		return false
	if player.has_method("is_airborne") and bool(player.call("is_airborne")):
		return true
	return player.global_position.y < WorldInfo.WATER_LEVEL + 0.5


func _player_velocity() -> Vector3:
	var v: Variant = player.get(&"velocity")
	return v if v is Vector3 else Vector3.ZERO


func _predict(t: float) -> Vector3:
	return player.global_position + _player_velocity() * t


func _set_state(s: int) -> void:
	state = s
	_state_t = 0.0
	match s:
		State.CIRCLE:
			_state_len = _rng.randf_range(3.5, 6.0) * (0.7 if _enraged else 1.0)
			_circle_radius = _rng.randf_range(15.0, 21.0) + body_length * 0.3
			if _rng.randf() < 0.35:
				_circle_dir = -_circle_dir
		State.WINDUP:
			_roar()
		State.CHARGE:
			Sfx.play(&"whoosh", global_position, 6.0, 0.5)
			FX.bubbles(global_position, 1.5)
		State.RETREAT:
			_state_len = _rng.randf_range(1.6, 2.6)
		State.RETURN, State.HUNT:
			_lose_t = 0.0


func _engage() -> void:
	if engaged:
		return
	engaged = true
	_lose_t = 0.0
	EventBus.boss_engaged.emit(self)
	_roar()


func _disengage() -> void:
	if engaged:
		engaged = false
		EventBus.boss_disengaged.emit(self)
	_set_state(State.RETURN)


func _roar(pitch: float = 1.0) -> void:
	_roar_t = _rng.randf_range(9.0, 15.0)
	Sfx.play(&"boss_roar", global_position, 2.0, pitch * _rng.randf_range(0.92, 1.05))
	if _player_ok():
		var d := player.global_position.distance_to(global_position)
		if d < 70.0:
			FX.shake(clampf(0.55 - d / 140.0, 0.1, 0.5), 0.8)


func _enrage() -> void:
	_enraged = true
	_roar(0.85)
	EventBus.show_message.emit("МЕГАЛОДОН В ЯРОСТИ!", Color(1.0, 0.32, 0.18), 2.0)
	if visual:
		visual.call("set_eye_glow", 1.7)
		visual.call("play_thrash")


# ------------------------------------------------------------------ AI

func _think(dt: float) -> void:
	var pos := global_position
	var have := _player_ok()
	var pp := player.global_position if have else pos + get_forward() * 50.0
	var to_p := pp - pos
	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist := to_p.length()
	var player_d := WorldInfo.get_shore_distance(pp.x, pp.z)
	var reachable := have and _player_in_water() and player_d > min_shore_distance - 15.0
	_turn_max = 0.4
	_want_y = WorldInfo.WATER_LEVEL - fin_depth
	_roar_t -= dt
	match state:
		State.PATROL:
			_mouth_target = 0.08 + 0.06 * sin(_state_t * 0.7)
			_patrol_step(pos)
			if reachable and dist < notice_radius:
				_set_state(State.HUNT)
		State.HUNT:
			_mouth_target = 0.15
			_want_dir = flat.normalized() if flat.length() > 0.1 else get_forward()
			_want_speed = hunt_speed
			_turn_max = 0.6
			if reachable and dist < engage_radius:
				_engage()
				_set_state(State.CIRCLE)
			elif not reachable or dist > lose_radius + 20.0:
				_lose_t += dt
				if _lose_t > 6.0:
					_set_state(State.RETURN)
			else:
				_lose_t = 0.0
		State.CIRCLE:
			if not _combat_check(dt, reachable, dist):
				return
			var radial := (-flat).normalized() if flat.length() > 0.1 else -get_forward()
			var tangent := Vector3.UP.cross(radial) * _circle_dir
			var err := _circle_radius - flat.length()
			_want_dir = (tangent + radial * clampf(err * 0.08, -0.9, 0.9)).normalized()
			_want_speed = circle_speed * (1.15 if _enraged else 1.0)
			_turn_max = 0.75
			_want_y = pp.y + 1.0
			_mouth_target = 0.22
			if _roar_t <= 0.0:
				_roar()
			if dist > lose_radius * 0.7:
				_want_dir = flat.normalized()
				_want_speed = hunt_speed * 1.2
			if _try_bite():
				return
			if _state_t > _state_len and _bite_cd < 1.0 and reachable:
				_set_state(State.WINDUP)
		State.WINDUP:
			if not _combat_check(dt, reachable, dist):
				return
			var aim := _predict(0.6) - pos
			_want_dir = Vector3(aim.x, 0.0, aim.z).normalized()
			_want_speed = 3.0
			_turn_max = 1.1
			_want_y = pp.y
			_mouth_target = clampf(_state_t / 0.7, 0.2, 0.75)
			var ff := get_forward()
			var facing := Vector2(ff.x, ff.z).normalized().dot(Vector2(aim.x, aim.z).normalized())
			if (_state_t > (0.55 if _enraged else 0.75) and facing > 0.9) or _state_t > 2.2:
				_set_state(State.CHARGE)
		State.CHARGE:
			if not have:
				_set_state(State.RETREAT)
				return
			var aim2 := _predict(0.35)
			var d2 := aim2 - pos
			_want_dir = Vector3(d2.x, 0.0, d2.z).normalized()
			_want_y = aim2.y
			_want_speed = charge_speed * (1.12 if _enraged else 1.0)
			_turn_max = 0.55
			_mouth_target = 1.0
			if _try_bite():
				return
			if _check_ram():
				return
			var ahead := get_forward().dot(to_p)
			if _state_t > 2.2 or (ahead < -body_length * 0.25 and _state_t > 0.5):
				_set_state(State.RETREAT)
		State.RETREAT:
			if not _combat_check(dt, reachable, dist):
				return
			var away := (-flat).normalized() if flat.length() > 0.1 else get_forward()
			var side := Vector3.UP.cross(away) * _circle_dir
			_want_dir = (away * 0.8 + side * 0.6).normalized()
			_want_speed = 10.5
			_turn_max = 0.7
			_mouth_target = 0.1
			_want_y = pp.y + 2.0
			if _state_t > _state_len:
				_set_state(State.CIRCLE)
		State.RETURN:
			_mouth_target = 0.08
			var tx := pos.x + _patrol_dir * 20.0
			var target := Vector3(tx, 0.0, WorldInfo.get_shore_z(tx) + patrol_d)
			var to_t := target - pos
			to_t.y = 0.0
			_want_dir = to_t.normalized() if to_t.length() > 0.1 else get_forward()
			_want_speed = patrol_speed * 1.3
			_turn_max = 0.45
			var band_err := absf(WorldInfo.get_shore_distance(pos.x, pos.z) - patrol_d)
			if band_err < 10.0 and pos.y > WorldInfo.WATER_LEVEL - fin_depth - 2.5:
				_set_state(State.PATROL)
			if reachable and dist < engage_radius * 0.8:
				_engage()
				_set_state(State.CIRCLE)


## Disengage rules while fighting. Returns false when the fight is over.
func _combat_check(dt: float, reachable: bool, dist: float) -> bool:
	if not _player_ok():
		_disengage()
		return false
	if not reachable or dist > lose_radius:
		_lose_t += dt
		if _lose_t > (8.0 if reachable else 7.0):
			_disengage()
			return false
	else:
		_lose_t = 0.0
	return true


func _patrol_step(pos: Vector3) -> void:
	if pos.x > WorldInfo.WORLD_MAX.x - 45.0:
		_patrol_dir = -1.0
	elif pos.x < WorldInfo.WORLD_MIN.x + 45.0:
		_patrol_dir = 1.0
	var ax := pos.x + _patrol_dir * 30.0
	var target := Vector3(ax, 0.0, WorldInfo.get_shore_z(ax) + patrol_d)
	var to := target - pos
	to.y = 0.0
	_want_dir = to.normalized() if to.length() > 0.1 else get_forward()
	_want_speed = patrol_speed
	_turn_max = 0.35


## Closest point of the player's body axis to `p`.
func _player_closest(p: Vector3) -> Vector3:
	var pp := player.global_position
	var f := Vector3.FORWARD
	if player.has_method("get_forward"):
		f = player.call("get_forward")
	var half := 1.8
	if player.has_method("get_body_length"):
		half = float(player.call("get_body_length")) * 0.4
	return Geometry3D.get_closest_point_to_segment(p, pp - f * half, pp + f * half)


func _try_bite() -> bool:
	if _bite_cd > 0.0 or not _player_ok():
		return false
	var mouth := get_mouth_position()
	var pc := _player_closest(mouth)
	if mouth.distance_to(pc) > body_length * 0.12 + 1.2:
		return false
	if get_forward().dot((pc - global_position).normalized()) < 0.35:
		return false
	_bite(mouth)
	return true


func _bite(mouth: Vector3) -> void:
	_bite_cd = bite_cooldown * (0.8 if _enraged else 1.0)
	var dmg := _rng.randf_range(bite_damage_min, bite_damage_max)
	if player.has_method("apply_damage"):
		player.call("apply_damage", dmg, self, mouth)
	if player.has_method("apply_knockback"):
		player.call("apply_knockback", get_forward() * 13.0 + Vector3.UP * 3.0)
	if visual:
		visual.call("play_bite")
		visual.call("play_thrash")
	FX.blood(mouth, 2.6)
	FX.bite_burst(mouth, 2.2)
	FX.bubbles(mouth, 1.5)
	FX.shake(0.75, 0.6)
	FX.hit_stop(0.07)
	Sfx.play(&"crunch", mouth, 4.0, 0.62)
	Sfx.play(&"bite", mouth, 3.0, 0.55)
	_set_state(State.RETREAT)


func _check_ram() -> bool:
	if _ram_cd > 0.0 or not _player_ok():
		return false
	var fwd := get_forward()
	var head := global_position + fwd * body_length * 0.45
	var pp := player.global_position
	var c := Geometry3D.get_closest_point_to_segment(pp, global_position, head)
	if pp.distance_to(c) > body_length * 0.12 + 1.2:
		return false
	_ram_cd = 1.2
	var side := pp - global_position
	side -= fwd * side.dot(fwd)
	side = side.normalized() if side.length() > 0.01 else Vector3.UP
	if player.has_method("apply_damage"):
		player.call("apply_damage", ram_damage, self, c)
	if player.has_method("apply_knockback"):
		player.call("apply_knockback", fwd * 20.0 + side * 8.0 + Vector3.UP * 4.0)
	FX.shake(0.85, 0.7)
	FX.bubbles(c, 2.0)
	FX.hit_stop(0.06)
	Sfx.play(&"tail_slap", c, 4.0, 0.5)
	Sfx.play(&"crunch", c, 0.0, 0.5)
	_set_state(State.RETREAT)
	return true


## Keeps the player from swimming through the giant body.
func _player_contact() -> void:
	if _contact_cd > 0.0 or not _player_ok():
		return
	var pp := player.global_position
	var fwd := get_forward()
	var a := global_position + fwd * body_length * 0.42
	var b := global_position - fwd * body_length * 0.38
	var c := Geometry3D.get_closest_point_to_segment(pp, a, b)
	var r := body_length * 0.1 + 0.6
	var d := pp.distance_to(c)
	if d < r:
		var n := (pp - c) / d if d > 0.01 else Vector3.UP
		if player.has_method("apply_knockback"):
			player.call("apply_knockback", n * ((r - d) * 5.0 + 3.0) + velocity * 0.3)
		_contact_cd = 0.15


# ------------------------------------------------------------------ movement

func _move(dt: float) -> void:
	var pos := global_position
	var fwd := get_forward()
	var dir := Vector3(_want_dir.x, 0.0, _want_dir.z)
	if dir.length() < 0.01:
		dir = Vector3(fwd.x, 0.0, fwd.z)
	dir = _avoid(pos, fwd, dir.normalized())
	var want_y := _avoid_vertical(pos, fwd, _want_y)

	var want_yaw := atan2(-dir.x, -dir.z)
	var dyaw := wrapf(want_yaw - _yaw, -PI, PI)
	var target_rate := clampf(dyaw * 1.6, -_turn_max, _turn_max)
	var yaw_accel := 3.5 if state == State.WINDUP else 1.6
	_yaw_rate = move_toward(_yaw_rate, target_rate, yaw_accel * dt)
	_yaw = wrapf(_yaw + _yaw_rate * dt, -PI, PI)
	var dy := want_y - pos.y
	var want_pitch := clampf(atan2(dy, 8.0 + _speed), -0.5, 0.5)
	_pitch = move_toward(_pitch, want_pitch, 0.5 * dt)
	var accel := 14.0 if state == State.CHARGE else 3.5
	if _speed > _want_speed:
		accel = 5.0
	_speed = move_toward(_speed, _want_speed, accel * dt)
	velocity = get_forward() * _speed
	pos += velocity * dt

	# Hard limits: seabed (centre, head, tail), surface, world.
	fwd = get_forward()
	var c0 := body_length * 0.13 + 0.6
	var half := body_length * 0.42
	var hp_ := pos + fwd * half
	var tp := pos - fwd * half
	var lo := WorldInfo.get_terrain_height(pos.x, pos.z) + c0
	lo = maxf(lo, WorldInfo.get_terrain_height(hp_.x, hp_.z) + c0 * 0.75 - fwd.y * half)
	lo = maxf(lo, WorldInfo.get_terrain_height(tp.x, tp.z) + c0 * 0.6 + fwd.y * half)
	var hi := WorldInfo.get_water_height(pos.x, pos.z) - fin_depth * 0.6
	pos.y = minf(pos.y, hi)
	if pos.y < lo:
		pos.y = lo
		if _pitch < 0.0:
			_pitch = move_toward(_pitch, 0.1, 1.5 * dt)
	pos.x = clampf(pos.x, WorldInfo.WORLD_MIN.x + 6.0, WorldInfo.WORLD_MAX.x - 6.0)
	pos.z = clampf(pos.z, WorldInfo.WORLD_MIN.y + 6.0, WorldInfo.WORLD_MAX.y - 6.0)
	global_position = pos
	_roll = lerp_angle(_roll, clampf(_yaw_rate * 0.55, -0.4, 0.4), clampf(dt * 2.0, 0.0, 1.0))
	_apply_transform()


func _apply_transform() -> void:
	global_transform.basis = Basis.from_euler(Vector3(_pitch, _yaw, _roll))


## Horizontal avoidance: shallow reef / beach, caves and other solids, world edges.
func _avoid(pos: Vector3, fwd: Vector3, dir: Vector3) -> Vector3:
	var flat_f := Vector3(fwd.x, 0.0, fwd.z)
	flat_f = flat_f.normalized() if flat_f.length() > 0.01 else dir
	var probe := pos + flat_f * body_length * 1.1
	var push := Vector3.ZERO
	var dmin := minf(WorldInfo.get_shore_distance(probe.x, probe.z), WorldInfo.get_shore_distance(pos.x, pos.z))
	var soft := min_shore_distance + 20.0
	if dmin < soft:
		push.z += clampf((soft - dmin) / 20.0, 0.0, 2.5)
	if WorldInfo.get_depth(probe.x, probe.z) < body_length * 0.6:
		push.z += 0.8
	# Registered solids (caves): steer along the SDF gradient.
	var mid := pos + fwd * body_length * 0.5
	var sd := minf(WorldInfo.get_solid_distance(probe), WorldInfo.get_solid_distance(mid))
	var clearance := body_length * 0.45 + 3.0
	if sd < clearance:
		var q := probe if WorldInfo.get_solid_distance(probe) < WorldInfo.get_solid_distance(mid) else mid
		var g := _solid_gradient(q)
		var gh := Vector3(g.x, 0.0, g.z)
		if gh.length() < 0.05:
			gh = -flat_f
		push += gh.normalized() * clampf(2.0 * (1.0 - sd / clearance), 0.2, 2.5)
	if not WorldInfo.is_inside_world(probe, 30.0):
		var centre := Vector3(clampf(pos.x, -200.0, 200.0), pos.y, clampf(pos.z, 240.0, 420.0)) - pos
		centre.y = 0.0
		if centre.length() > 0.1:
			push += centre.normalized() * 1.2
	var out := dir + push
	out.y = 0.0
	return out.normalized() if out.length() > 0.01 else dir


func _solid_gradient(q: Vector3) -> Vector3:
	var e := 1.5
	var gx := WorldInfo.get_solid_distance(q + Vector3(e, 0, 0)) - WorldInfo.get_solid_distance(q - Vector3(e, 0, 0))
	var gy := WorldInfo.get_solid_distance(q + Vector3(0, e, 0)) - WorldInfo.get_solid_distance(q - Vector3(0, e, 0))
	var gz := WorldInfo.get_solid_distance(q + Vector3(0, 0, e)) - WorldInfo.get_solid_distance(q - Vector3(0, 0, e))
	var g := Vector3(gx, gy, gz)
	if not g.is_finite():
		return Vector3.ZERO
	return g.normalized() if g.length() > 0.0001 else Vector3.ZERO


## Target depth limited by the seabed ahead, caves and the surface.
func _avoid_vertical(pos: Vector3, fwd: Vector3, want_y: float) -> float:
	var c0 := body_length * 0.13 + 1.6
	var ahead := pos + fwd * body_length * 0.9
	var lo := maxf(WorldInfo.get_terrain_height(pos.x, pos.z), WorldInfo.get_terrain_height(ahead.x, ahead.z)) + c0
	var hi := WorldInfo.WATER_LEVEL - fin_depth * 0.7
	var sd := WorldInfo.get_solid_distance(ahead)
	if sd < body_length * 0.4:
		var g := _solid_gradient(ahead)
		want_y += signf(g.y) * body_length * 0.3 if absf(g.y) > 0.2 else body_length * 0.2
	return clampf(want_y, minf(lo, hi), hi)


# ------------------------------------------------------------------ death

func _die() -> void:
	if state == State.DEAD:
		return
	state = State.DEAD
	_state_t = 0.0
	_dead_t = 0.0
	engaged = false
	remove_from_group(Edibles.GROUP_DAMAGEABLE)
	for hb in _hitboxes:
		if is_instance_valid(hb):
			hb.queue_free()
	_hitboxes.clear()
	var pos := global_position
	if not _rewarded:
		_rewarded = true
		GameState.register_kill(&"megalodon", pos, defeat_score)
		EventBus.floating_text.emit(pos + Vector3.UP * body_length * 0.2, "+%d" % defeat_score, Color(1.0, 0.82, 0.25))
		var p := player if _player_ok() else Edibles.get_player(get_tree())
		if p and is_instance_valid(p) and not (p.has_method("is_dead") and bool(p.call("is_dead"))):
			if p.has_method("heal_full"):
				p.call("heal_full")
			if p.has_method("trigger_frenzy"):
				p.call("trigger_frenzy")
		EventBus.boss_defeated.emit(self, pos)
	FX.blood(pos, 4.0)
	FX.blood(get_mouth_position(), 3.0)
	FX.bubbles(pos, 3.0)
	FX.shake(0.9, 1.4)
	Sfx.play(&"boss_roar", pos, 3.0, 0.62)
	if visual:
		visual.call("set_dead", true)
		visual.call("play_thrash")


func _process_dead(dt: float) -> void:
	_dead_t += dt
	var pos := global_position
	var rest_y := WorldInfo.get_terrain_height(pos.x, pos.z) + body_length * 0.1
	_speed = move_toward(_speed, 0.0, 3.0 * dt)
	var f := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	pos += f * _speed * dt
	if pos.y > rest_y:
		pos.y = maxf(rest_y, pos.y - minf(1.6, 0.25 + _dead_t * 0.2) * dt)
	if _dead_t > 70.0:
		pos.y -= 0.5 * dt
		if _dead_t > 82.0:
			queue_free()
			return
	global_position = pos
	_yaw_rate = move_toward(_yaw_rate, 0.0, dt)
	_roll = lerp_angle(_roll, PI, clampf(dt * 0.55, 0.0, 1.0))
	_pitch = lerp_angle(_pitch, -0.08, clampf(dt * 0.5, 0.0, 1.0))
	_apply_transform()
	_mouth_target = 0.45
	_bubble_t -= dt
	if _bubble_t <= 0.0 and _dead_t < 12.0:
		_bubble_t = 0.6
		FX.bubbles(pos + Vector3.UP * 1.5, 1.2)
		if _dead_t < 6.0:
			FX.blood(pos, 1.5)


# ------------------------------------------------------------------ visuals / fx

func _update_visual(dt: float) -> void:
	_mouth = lerpf(_mouth, _mouth_target, clampf(dt * 3.0, 0.0, 1.0))
	if visual == null:
		return
	visual.call("set_mouth_open", _mouth)
	if state == State.DEAD:
		visual.call("set_swim", maxf(0.0, 0.5 - _dead_t * 0.15))
		visual.call("set_turn", 0.0)
	else:
		visual.call("set_swim", clampf(_speed / 8.0, 0.25, 2.4))
		visual.call("set_turn", clampf(-_yaw_rate / 0.6, -1.0, 1.0))


func _update_fx(dt: float) -> void:
	_wake_t -= dt
	if _wake_t > 0.0 or visual == null:
		return
	_wake_t = 0.1
	var fwd := get_forward()
	var tip: Vector3 = visual.call("get_dorsal_tip")
	var root: Vector3 = visual.call("get_dorsal_root")
	var wy := WorldInfo.get_water_height(tip.x, tip.z)
	if tip.y > wy + 0.1 and root.y < wy + 0.4 and _speed > 1.0:
		var k := clampf((wy - root.y) / maxf(tip.y - root.y, 0.01), 0.0, 1.0)
		var cut := root.lerp(tip, k)
		cut.y = wy
		FX.wake(cut, fwd, 1.0 + _speed / 7.0)
	var head := global_position + fwd * body_length * 0.45
	var hwy := WorldInfo.get_water_height(head.x, head.z)
	if head.y > hwy - body_length * 0.12 - 0.4 and _speed > 3.0:
		FX.wake(Vector3(head.x, hwy, head.z), fwd, 1.5 + _speed / 6.0)
	if state == State.CHARGE or state == State.RETREAT:
		_bubble_t -= 0.1
		if _bubble_t <= 0.0:
			_bubble_t = 0.35
			FX.bubbles(global_position + fwd * body_length * 0.2, 0.9)
