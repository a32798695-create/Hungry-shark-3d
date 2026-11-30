extends CharacterBody3D
## Player shark controller: 3D swimming, boost, bite/lunge, breaching, beach flopping,
## HP / hunger / stamina, eating, combo and FRENZY.
##
## The CharacterBody3D itself never rotates (sphere collider, robust against terrain);
## the visual pivot carries yaw / pitch / roll. Use get_forward() for the heading.
## Touch controls (HUD) drive it through set_touch_vector(), set_boost_held(), request_bite();
## keyboard / gamepad actions from GameSettings work at the same time.

const SharkVisualScene = preload("res://player/shark_visual.tscn")

enum State { SWIM, AIR, LAND, DEAD }

@export var species: StringName = &"great_white"
@export var body_length: float = 4.5
@export var max_hp: float = 300.0
@export var max_hunger: float = 100.0
@export var max_stamina: float = 100.0
@export var idle_speed: float = 2.4
@export var cruise_speed: float = 7.5
@export var boost_speed: float = 15.0
@export var lunge_speed: float = 17.0
@export var turn_rate: float = 2.1
@export var pitch_max_deg: float = 68.0
@export var bite_cooldown: float = 0.5
@export var bite_damage: float = 45.0
@export var gravity: float = 12.0

const BREACH_MIN_VY := 3.8
const SURFACE_OFFSET := 0.35        # centre stays this far below the surface while swimming
const BODY_RADIUS := 0.5
const FRENZY_DURATION := 10.0
const COMBO_WINDOW := 3.0
const LAND_GRACE := 1.5
const LAND_DRAIN := 9.0              # HP / s without oxygen
const STARVE_DRAIN := 6.0            # HP / s when hunger is empty
const HUNGRY_DRAIN := 1.5            # HP / s when hunger < 20 %

var hp: float = 300.0
var hunger: float = 100.0
var stamina: float = 100.0

var visual: Node3D
var _pivot: Node3D
var _state: int = State.SWIM
var _yaw := PI
var _pitch := 0.0
var _roll := 0.0
var _speed := 3.0
var _turn_smooth := 0.0
var _touch_vec := Vector2.ZERO
var _touch_boost := false
var _bite_requested := false
var _bite_cd := 0.0
var _lunge_t := 0.0
var _bite_resolve_t := -1.0
var _auto_cd := 0.0
var _mouth_scan_t := 0.0
var _boosting := false
var _exhausted := false
var _stamina_delay := 0.0
var _knock := Vector3.ZERO
var _combo := 0
var _combo_timer := 0.0
var _frenzy_meter := 0.0
var _frenzy_time := 0.0
var _land_time := 0.0
var _hop_cd := 0.0
var _flop_t := 0.0
var _underwater := true
var _on_land := false
var _stats_t := 0.0
var _wake_t := 0.0
var _bubble_t := 0.0
var _dead := false
var _death_t := 0.0
var _time := 0.0
var _last_damage_source := ""
var _air_time := 0.0
var _hurt_cd := 0.0
var _stun_t := 0.0
var _stun_total := 0.0


func _ready() -> void:
	add_to_group(&"player")
	collision_layer = 1 << 1
	collision_mask = 1
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	wall_min_slide_angle = 0.0
	safe_margin = 0.04
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = BODY_RADIUS
	shape.shape = sphere
	add_child(shape)

	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	visual = SharkVisualScene.instantiate()
	visual.set("species", species)
	visual.set("body_length", body_length)
	# Shift the model so the collider sits around the chest, not the tail.
	visual.position = Vector3(0.0, 0.0, body_length * 0.06)
	_pivot.add_child(visual)

	hp = max_hp
	hunger = max_hunger
	stamina = max_stamina
	_apply_orientation()
	EventBus.sonic_pulse.connect(_on_sonic_pulse)


# ------------------------------------------------------------------ public API (contract)

func apply_damage(amount: float, source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void:
	if _dead or amount <= 0.0 or GameState.is_game_over:
		return
	if is_frenzy():
		if _hurt_cd <= 0.0:
			_hurt_cd = 0.6
			EventBus.floating_text.emit(global_position + Vector3.UP * 1.5, "НЕУЯЗВИМ", Color(1.0, 0.85, 0.3))
		return
	hp = maxf(0.0, hp - amount)
	if visual:
		visual.call("flash_damage")
	_last_damage_source = _cause_from(source)
	EventBus.player_damaged.emit(amount, source, hp, max_hp)
	FX.shake(clampf(amount / 60.0, 0.15, 0.7), 0.35)
	GameSettings.vibrate(int(clampf(amount * 1.5, 30.0, 120.0)))
	if _hurt_cd <= 0.0:
		_hurt_cd = 0.25
		Sfx.play(&"hurt")
	_emit_stats()
	if hp <= 0.0:
		_die(_last_damage_source)


func heal(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	var before := hp
	hp = minf(max_hp, hp + amount)
	if hp > before:
		EventBus.player_healed.emit(hp - before, hp, max_hp)


func apply_knockback(impulse: Vector3) -> void:
	if _dead:
		return
	_knock += impulse
	if _state == State.LAND or _state == State.AIR:
		velocity += impulse


func is_dead() -> bool:
	return _dead


## v1.1: start FRENZY right now (duration <= 0 → default FRENZY_DURATION). Extends a running one.
func trigger_frenzy(duration: float = -1.0) -> void:
	if _dead:
		return
	var d := FRENZY_DURATION if duration <= 0.0 else duration
	if is_frenzy():
		_frenzy_time = maxf(_frenzy_time, d)
		return
	_start_frenzy(d)


## v1.1: restore HP, hunger and stamina to full.
func heal_full() -> void:
	if _dead:
		return
	var before := hp
	hp = max_hp
	hunger = max_hunger
	stamina = max_stamina
	_exhausted = false
	if hp > before:
		EventBus.player_healed.emit(hp - before, hp, max_hp)
	_emit_stats()


## v1.1: brief loss of control (input ignored, no boost / bite) + optional push impulse.
func apply_stun(duration: float, push: Vector3 = Vector3.ZERO) -> void:
	if _dead:
		return
	if duration > 0.0:
		_stun_t = maxf(_stun_t, duration)
		_stun_total = maxf(_stun_t, 0.01)
	if push.length_squared() > 0.0001:
		apply_knockback(push)


func is_stunned() -> bool:
	return _stun_t > 0.0


## 1 right after a stun → 0 when control returns.
func get_stun_ratio() -> float:
	return clampf(_stun_t / maxf(_stun_total, 0.01), 0.0, 1.0)


func is_underwater() -> bool:
	return _underwater


func is_airborne() -> bool:
	return _state == State.AIR


func is_on_land() -> bool:
	return _state == State.LAND


func is_frenzy() -> bool:
	return _frenzy_time > 0.0


func is_boosting() -> bool:
	return _boosting


func get_bite_size() -> float:
	return body_length * 0.49 * (1.15 if is_frenzy() else 1.0)


func get_bite_damage() -> float:
	return bite_damage * (1.6 if is_frenzy() else 1.0) * (1.25 if _lunge_t > 0.0 else 1.0)


func get_body_length() -> float:
	return body_length


func get_mouth_node() -> Node3D:
	if visual and visual.has_method("get_mouth_marker"):
		return visual.call("get_mouth_marker")
	return self


func get_forward() -> Vector3:
	return -_pivot.global_transform.basis.z.normalized() if _pivot else Vector3.FORWARD


# ------------------------------------------------------------------ extra API (HUD / camera)

func set_touch_vector(v: Vector2) -> void:
	_touch_vec = v.limit_length(1.0)


func set_boost_held(held: bool) -> void:
	_touch_boost = held


func request_bite() -> void:
	_bite_requested = true


func get_speed() -> float:
	return velocity.length()


func get_speed_ratio() -> float:
	return clampf(velocity.length() / cruise_speed, 0.0, 2.5)


func get_stamina_ratio() -> float:
	return stamina / max_stamina


func is_exhausted() -> bool:
	return _exhausted


func get_bite_cooldown_ratio() -> float:
	return clampf(_bite_cd / bite_cooldown, 0.0, 1.0)


func get_combo() -> int:
	return _combo


func get_frenzy_ratio() -> float:
	return _frenzy_meter


## 1 = full oxygen; drops while lying on the beach.
func get_oxygen_ratio() -> float:
	if _state != State.LAND:
		return 1.0
	return clampf(1.0 - maxf(_land_time - LAND_GRACE, 0.0) / 30.0, 0.0, 1.0)


func get_land_time() -> float:
	return _land_time if _state == State.LAND else 0.0


func get_depth() -> float:
	var p := global_position
	return maxf(0.0, WorldInfo.get_water_height(p.x, p.z) - p.y)


func get_state_name() -> String:
	return ["swim", "air", "land", "dead"][_state]


# ------------------------------------------------------------------ main loop

func _physics_process(delta: float) -> void:
	_time += delta
	_hurt_cd = maxf(0.0, _hurt_cd - delta)
	if _dead:
		_process_dead(delta)
		return
	var input := _read_input()
	if _stun_t > 0.0:
		# Stunned: disoriented twitching instead of the player's input.
		_stun_t = maxf(0.0, _stun_t - delta)
		input = Vector2(sin(_time * 17.0) * 0.35, sin(_time * 11.0) * 0.15)
		_bite_requested = false
	_update_timers(delta)
	_update_boost(input, delta)

	match _state:
		State.SWIM:
			_process_swim(input, delta)
		State.AIR:
			_process_air(input, delta)
		State.LAND:
			_process_land(input, delta)

	_knock = _knock.lerp(Vector3.ZERO, clampf(delta * 3.0, 0.0, 1.0))
	move_and_slide()
	_post_move_constraints()
	_update_flags()
	_update_bite(delta)
	_update_needs(delta)
	_update_visual(input, delta)
	_update_fx(delta)

	_stats_t -= delta
	if _stats_t <= 0.0:
		_stats_t = 0.1
		_emit_stats()


func _read_input() -> Vector2:
	var v := _touch_vec
	if v.length() < 0.02:
		v = Input.get_vector(&"move_left", &"move_right", &"move_down", &"move_up", 0.15)
	v *= GameSettings.joystick_sensitivity
	if GameSettings.invert_y:
		v.y = -v.y
	if Input.is_action_just_pressed(&"bite"):
		_bite_requested = true
	return v.limit_length(1.0)


func _update_timers(delta: float) -> void:
	_bite_cd = maxf(0.0, _bite_cd - delta)
	_auto_cd = maxf(0.0, _auto_cd - delta)
	_hop_cd = maxf(0.0, _hop_cd - delta)
	_lunge_t = maxf(0.0, _lunge_t - delta)
	if _combo_timer > 0.0:
		_combo_timer -= delta
		if _combo_timer <= 0.0 and _combo > 0:
			_combo = 0
			EventBus.combo_changed.emit(0, 1.0)
	if _frenzy_time > 0.0:
		_frenzy_time -= delta
		_frenzy_meter = clampf(_frenzy_time / FRENZY_DURATION, 0.0, 1.0)
		if _frenzy_time <= 0.0:
			_end_frenzy()
	elif _combo_timer <= 0.0:
		_frenzy_meter = maxf(0.0, _frenzy_meter - 0.025 * delta)


func _update_boost(input: Vector2, delta: float) -> void:
	var want := (_touch_boost or Input.is_action_pressed(&"boost")) and _state == State.SWIM and _stun_t <= 0.0
	var can := not _exhausted and stamina > 0.5
	var now := want and can
	if now != _boosting:
		_boosting = now
		EventBus.player_boost_changed.emit(_boosting)
		if _boosting:
			Sfx.play(&"whoosh", global_position)
	if _boosting:
		if not is_frenzy():
			stamina = maxf(0.0, stamina - 26.0 * delta)
		_stamina_delay = 0.7
		if stamina <= 0.0:
			_exhausted = true
	else:
		if _stamina_delay > 0.0:
			_stamina_delay -= delta
		else:
			stamina = minf(max_stamina, stamina + (19.0 if _state == State.SWIM else 8.0) * delta)
		if _exhausted and stamina >= max_stamina * 0.3:
			_exhausted = false


# ------------------------------------------------------------------ states

func _process_swim(input: Vector2, delta: float) -> void:
	var boost_k := 1.15 if _boosting else 1.0
	_yaw -= input.x * turn_rate * boost_k * delta
	_turn_smooth = lerpf(_turn_smooth, input.x, clampf(delta * 5.0, 0.0, 1.0))
	var pitch_max := deg_to_rad(pitch_max_deg)
	var target_pitch := input.y * pitch_max
	var p := global_position
	var floor_y := WorldInfo.get_terrain_height(p.x, p.z)
	# Pull up near the sea floor, level out near the surface.
	if p.y - floor_y < 2.2 and target_pitch < 0.0:
		target_pitch = lerpf(0.0, target_pitch, clampf((p.y - floor_y - 0.8) / 1.4, 0.0, 1.0))
	_pitch = lerp_angle(_pitch, target_pitch, clampf(delta * 3.2, 0.0, 1.0))
	_roll = lerp_angle(_roll, -_turn_smooth * 0.5, clampf(delta * 4.0, 0.0, 1.0))

	var mag := input.length()
	var target := lerpf(idle_speed, cruise_speed, clampf(mag * 1.25, 0.0, 1.0))
	if _boosting:
		target = boost_speed
	if _lunge_t > 0.0:
		target = maxf(target, lunge_speed)
	if is_frenzy():
		target *= 1.4
	var accel := 22.0 if (_lunge_t > 0.0 or _boosting) else 7.0
	if _speed > target:
		accel = 5.0
	_speed = move_toward(_speed, target, accel * delta)
	_apply_orientation()
	velocity = get_forward() * _speed + _knock

	# Surface: breach (handled after the move) or glide along it with the fin out.
	var water_y := WorldInfo.get_water_height(p.x, p.z)
	if p.y > water_y - SURFACE_OFFSET - 0.05 and velocity.y > 0.0 and velocity.y < BREACH_MIN_VY:
		velocity.y = 0.0
	# Beached: the water column is too shallow for the body.
	if floor_y + BODY_RADIUS > water_y - SURFACE_OFFSET + 0.15 and WorldInfo.is_land(p.x, p.z):
		_enter_land()


func _enter_air() -> void:
	_state = State.AIR
	_air_time = 0.0
	velocity *= 1.08
	var p := global_position
	var water_y := WorldInfo.get_water_height(p.x, p.z)
	var splash_pos := Vector3(p.x, water_y, p.z)
	EventBus.player_breached.emit(splash_pos, velocity.length())
	FX.splash(splash_pos, clampf(velocity.length() / 8.0, 0.7, 2.5))
	Sfx.play(&"splash_big", splash_pos)


func _process_air(input: Vector2, delta: float) -> void:
	_air_time += delta
	velocity.y -= gravity * delta
	var h := Vector2(velocity.x, velocity.z)
	# Limited mid-air steering.
	h = h.rotated(input.x * turn_rate * 0.35 * delta)
	h *= 1.0 - 0.05 * delta
	velocity.x = h.x
	velocity.z = h.y
	_yaw = atan2(-velocity.x, -velocity.z) if h.length() > 0.5 else _yaw
	_pitch = lerp_angle(_pitch, atan2(velocity.y, maxf(h.length(), 0.01)), clampf(delta * 6.0, 0.0, 1.0))
	_roll = lerp_angle(_roll, -input.x * 0.6, clampf(delta * 3.0, 0.0, 1.0))
	_turn_smooth = lerpf(_turn_smooth, sin(_time * 7.0) * 0.6, clampf(delta * 4.0, 0.0, 1.0))
	_apply_orientation()
	var p := global_position
	var water_y := WorldInfo.get_water_height(p.x, p.z)
	var ground_y := WorldInfo.get_terrain_height(p.x, p.z)
	if WorldInfo.is_land(p.x, p.z) and p.y - BODY_RADIUS <= ground_y + 0.05 and velocity.y <= 0.0:
		_enter_land()
		FX.sand_puff(Vector3(p.x, ground_y, p.z), 1.5)
		FX.shake(0.35, 0.3)
		Sfx.play(&"tail_slap", p)
		return
	if p.y < water_y and velocity.y < 0.0 and _air_time > 0.1:
		_splashdown(water_y)


func _splashdown(water_y: float) -> void:
	_state = State.SWIM
	var p := global_position
	var spd := velocity.length()
	var splash_pos := Vector3(p.x, water_y, p.z)
	EventBus.player_splashdown.emit(splash_pos, spd)
	FX.splash(splash_pos, clampf(spd / 7.0, 0.8, 2.8))
	FX.bubbles(p, 1.5)
	if spd > 10.0:
		FX.shake(0.25, 0.3)
	Sfx.play(&"splash_big", splash_pos)
	_speed = clampf(spd * 0.75, idle_speed, boost_speed)


func _enter_land() -> void:
	if _state == State.LAND:
		return
	_state = State.LAND
	_land_time = 0.0
	_speed = 0.0
	_boosting = false
	# Sand bites: kill most of the horizontal momentum on impact.
	var h := Vector2(velocity.x, velocity.z)
	h = h.limit_length(5.5)
	velocity.x = h.x
	velocity.z = h.y
	EventBus.show_message.emit("НА СУШЕ! ВЕРНИСЬ В ВОДУ", Color(1.0, 0.55, 0.3), 1.6)


func _process_land(input: Vector2, delta: float) -> void:
	_land_time += delta
	_flop_t += delta
	var p := global_position
	var n := WorldInfo.get_terrain_normal(p.x, p.z)
	# Gravity + slide down the beach slope towards the water.
	velocity.y -= gravity * delta
	var slide := Vector3(n.x, 0.0, n.z) * 9.8 * 0.45
	velocity.x += slide.x * delta
	velocity.z += slide.z * delta
	var ground_y := WorldInfo.get_terrain_height(p.x, p.z)
	var grounded := p.y - BODY_RADIUS <= ground_y + 0.3
	if grounded:
		var fr := clampf(1.0 - 4.0 * delta, 0.0, 1.0)
		velocity.x *= fr
		velocity.z *= fr
	_yaw -= input.x * turn_rate * 0.7 * delta
	# Tail-slap hops.
	if grounded and _hop_cd <= 0.0 and input.length() > 0.3:
		var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
		var dir := fwd if input.y >= -0.35 else -fwd
		velocity += dir * 5.2 + Vector3.UP * 3.4
		_hop_cd = 0.55
		_flop_t = 0.0
		FX.sand_puff(Vector3(p.x, ground_y, p.z), 1.0)
		Sfx.play(&"tail_slap", p)
	# Lie on the slope, flop around.
	var fwd2 := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var hf := WorldInfo.get_terrain_height(p.x + fwd2.x * 1.5, p.z + fwd2.z * 1.5)
	var hb := WorldInfo.get_terrain_height(p.x - fwd2.x * 1.5, p.z - fwd2.z * 1.5)
	_pitch = lerp_angle(_pitch, atan2(hf - hb, 3.0), clampf(delta * 5.0, 0.0, 1.0))
	var flop := exp(-_flop_t * 2.5)
	_roll = lerp_angle(_roll, 0.42 + sin(_time * 13.0) * 0.35 * flop, clampf(delta * 6.0, 0.0, 1.0))
	_turn_smooth = sin(_time * 11.0) * (0.25 + 0.75 * flop)
	_apply_orientation()
	# Back in deep enough water?
	var water_y := WorldInfo.get_water_height(p.x, p.z)
	if not WorldInfo.is_land(p.x, p.z) and ground_y + BODY_RADIUS < water_y - SURFACE_OFFSET - 0.1:
		_state = State.SWIM
		_land_time = 0.0
		_speed = maxf(Vector2(velocity.x, velocity.z).length(), idle_speed)
		_pitch = 0.0
		FX.splash(Vector3(p.x, water_y, p.z), 0.8)
		Sfx.play(&"splash_small", p)
	elif _land_time > LAND_GRACE:
		var before := hp
		hp = maxf(0.0, hp - LAND_DRAIN * delta)
		if hp <= 0.0 and before > 0.0:
			_die("Задохнулась на суше")


func _process_dead(delta: float) -> void:
	_death_t += delta
	var p := global_position
	_roll = lerp_angle(_roll, PI, clampf(delta * 1.2, 0.0, 1.0))
	_pitch = lerp_angle(_pitch, -0.15, clampf(delta, 0.0, 1.0))
	_apply_orientation()
	var ground_y := WorldInfo.get_terrain_height(p.x, p.z)
	if WorldInfo.is_land(p.x, p.z):
		velocity = Vector3(0.0, -gravity * 0.5, 0.0) if p.y - BODY_RADIUS > ground_y else Vector3.ZERO
	else:
		velocity = velocity.lerp(Vector3(0.0, -1.1, 0.0), clampf(delta * 1.5, 0.0, 1.0))
	move_and_slide()
	_post_move_constraints()
	if visual:
		visual.call("set_swim", maxf(0.0, 0.6 - _death_t * 0.4))
		visual.call("set_mouth_open", 0.35)
		visual.call("set_glow", 0.0)
	_bubble_t -= delta
	if _bubble_t <= 0.0 and _underwater and _death_t < 4.0:
		_bubble_t = 0.4
		FX.bubbles(p, 0.6)


func _die(cause: String) -> void:
	if _dead:
		return
	_dead = true
	_state = State.DEAD
	_boosting = false
	hp = 0.0
	_frenzy_time = 0.0
	if visual:
		visual.call("set_glow", 0.0)
	FX.blood(global_position, 2.0)
	FX.shake(0.6, 0.6)
	Sfx.play(&"hurt")
	_emit_stats()
	EventBus.player_died.emit(cause if cause != "" else "Погибла")


func _cause_from(source: Node) -> String:
	if source == null:
		return "Погибла"
	if source.is_in_group(&"boss"):
		return "Растерзана мегалодоном"
	if source.is_in_group(&"enemy_shark"):
		return "Побеждена акулой"
	if source.is_in_group(&"police_boat") or source.is_in_group(&"boat"):
		return "Подстрелена полицией"
	if source.is_in_group(&"human"):
		return "Подстрелена полицией"
	return "Погибла"


# ------------------------------------------------------------------ constraints / flags

func _post_move_constraints() -> void:
	var p := global_position
	var changed := false
	# World bounds: clamp and steer back inside.
	var margin := 2.0
	if p.x < WorldInfo.WORLD_MIN.x + margin or p.x > WorldInfo.WORLD_MAX.x - margin \
			or p.z < WorldInfo.WORLD_MIN.y + margin or p.z > WorldInfo.WORLD_MAX.y - margin:
		p.x = clampf(p.x, WorldInfo.WORLD_MIN.x + margin, WorldInfo.WORLD_MAX.x - margin)
		p.z = clampf(p.z, WorldInfo.WORLD_MIN.y + margin, WorldInfo.WORLD_MAX.y - margin)
		changed = true
		if _state == State.SWIM:
			var to_center := Vector3(0.0, 0.0, 150.0) - p
			var want_yaw := atan2(-to_center.x, -to_center.z)
			_yaw = lerp_angle(_yaw, want_yaw, 0.05)
	# Terrain.
	var ground_y := WorldInfo.get_terrain_height(p.x, p.z) + BODY_RADIUS
	if p.y < ground_y:
		p.y = ground_y
		changed = true
		if velocity.y < 0.0:
			velocity.y = 0.0
	# Keep head and tail out of the seabed too.
	if _state == State.SWIM:
		var f := get_forward() * body_length * 0.42
		var head_floor := WorldInfo.get_terrain_height(p.x + f.x, p.z + f.z) + 0.25
		var head_y := p.y + f.y
		if head_y < head_floor:
			p.y += head_floor - head_y
			changed = true
			_pitch = lerp_angle(_pitch, 0.15, 0.2)
		var water_y := WorldInfo.get_water_height(p.x, p.z)
		if p.y > water_y - SURFACE_OFFSET:
			if velocity.y >= BREACH_MIN_VY:
				if changed:
					global_position = p
				_enter_air()
				return
			p.y = water_y - SURFACE_OFFSET
			changed = true
			_pitch = lerp_angle(_pitch, minf(_pitch, 0.1), 0.35)
	if changed:
		global_position = p


func _update_flags() -> void:
	var p := global_position
	var under := p.y < WorldInfo.get_water_height(p.x, p.z) - 0.05
	if under != _underwater:
		_underwater = under
		EventBus.player_underwater_changed.emit(under)
	var land := _state == State.LAND
	if land != _on_land:
		_on_land = land
		EventBus.player_land_changed.emit(land)


func _apply_orientation() -> void:
	if _pivot:
		_pivot.basis = Basis.from_euler(Vector3(_pitch, _yaw, _roll))


# ------------------------------------------------------------------ biting / eating

func _mouth_world() -> Vector3:
	var m := get_mouth_node()
	if m and m != self:
		return m.global_position
	return global_position + get_forward() * body_length * 0.45


func _update_bite(delta: float) -> void:
	if _bite_requested:
		_bite_requested = false
		if _bite_cd <= 0.0:
			_bite_cd = bite_cooldown
			_lunge_t = 0.24 if _state == State.SWIM else 0.0
			_bite_resolve_t = 0.09
			if visual:
				visual.call("play_bite")
			Sfx.play(&"whoosh", global_position, -6.0, 1.3)
			if _state == State.LAND:
				# Lunge forward on the sand.
				velocity += get_forward() * 4.0 + Vector3.UP * 2.0
	if _bite_resolve_t >= 0.0:
		_bite_resolve_t -= delta
		if _bite_resolve_t < 0.0:
			_resolve_bite(true)
	# Automatic chomp on contact with small prey.
	if _auto_cd <= 0.0:
		var mouth := _mouth_world()
		var near := Edibles.query(get_tree(), mouth, 0.85 + body_length * 0.05, get_bite_size())
		if not near.is_empty():
			_auto_cd = 0.3
			if visual:
				visual.call("play_bite")
			_eat_entries(near, 2)
	# Mouth anticipation: open when prey is ahead.
	_mouth_scan_t -= delta
	if _mouth_scan_t <= 0.0:
		_mouth_scan_t = 0.1
		var open := 0.0
		var mouth := _mouth_world()
		var ahead := Edibles.query(get_tree(), mouth, 4.5, get_bite_size())
		var fwd := get_forward()
		for e in ahead:
			var to: Vector3 = (e["position"] as Vector3) - mouth
			var d := to.length()
			if d < 0.01 or to.normalized().dot(fwd) > 0.55:
				open = maxf(open, clampf(1.0 - d / 4.5, 0.0, 1.0) * 0.85 + 0.15)
				break
		if _boosting:
			open = maxf(open, 0.15)
		if _state == State.LAND:
			open = maxf(open, 0.25 + 0.25 * sin(_time * 5.0))
		if visual:
			visual.call("set_mouth_open", open)


func _resolve_bite(lunge: bool) -> void:
	var mouth := _mouth_world()
	var reach := 1.5 if lunge else 0.9
	reach += body_length * 0.05
	var hit := false
	var entries := Edibles.query(get_tree(), mouth, reach, get_bite_size())
	if not entries.is_empty():
		hit = _eat_entries(entries, 3) > 0
	if not hit:
		var targets := Edibles.find_damageables(get_tree(), mouth, reach + 0.4, self)
		if not targets.is_empty():
			var t: Node = targets[0]
			t.call("apply_damage", get_bite_damage(), self, mouth)
			hit = true
			FX.bite_burst(mouth, 1.2)
			FX.blood(mouth, 0.8)
			FX.shake(0.4, 0.3)
			FX.hit_stop(0.06)
			Sfx.play(&"crunch", mouth)
			GameSettings.vibrate(60)
	if not hit:
		Sfx.play(&"bite", mouth, -4.0)
	EventBus.player_bite.emit(mouth, hit)


## Eats up to `max_count` entries (only one if the first is large). Returns how many were eaten.
func _eat_entries(entries: Array, max_count: int) -> int:
	var eaten := 0
	for e in entries:
		if eaten >= max_count:
			break
		if eaten > 0 and float(e.get("size", 0.0)) > 0.6:
			continue
		var result := Edibles.consume(e, self)
		if result.is_empty():
			continue
		_on_eaten(result)
		eaten += 1
		if float(e.get("size", 0.0)) > 0.9:
			break
	return eaten


func _on_eaten(result: Dictionary) -> void:
	var kind: StringName = result.get("kind", &"fish")
	var pos: Vector3 = result.get("position", _mouth_world())
	heal(float(result.get("hp", 10.0)))
	hunger = minf(max_hunger, hunger + float(result.get("hunger", 8.0)))
	# Combo.
	_combo = _combo + 1 if _combo_timer > 0.0 else 1
	_combo_timer = COMBO_WINDOW
	var mult := _combo_multiplier()
	EventBus.combo_changed.emit(_combo, mult)
	if _combo > 1 and _combo % 5 == 0:
		Sfx.play(&"combo")
	var total_mult := mult * (2.0 if is_frenzy() else 1.0)
	var pts := int(round(float(result.get("score", 10)) * total_mult))
	GameState.register_kill(kind, pos, pts)
	var col := Color(1.0, 0.95, 0.55)
	if kind == &"human" or kind == &"police":
		col = Color(1.0, 0.45, 0.35)
	elif kind == &"shark":
		col = Color(1.0, 0.3, 0.9)
	if is_frenzy():
		col = Color(1.0, 0.75, 0.15)
	EventBus.floating_text.emit(pos + Vector3.UP * 0.6, "+%d" % pts, col)
	var big := kind in [&"human", &"police", &"shark", &"turtle", &"ray", &"big_fish"]
	FX.blood(pos, 1.6 if big else 0.7)
	FX.bite_burst(pos, 1.0 if big else 0.6)
	Sfx.play(&"chomp" if big else &"gulp", pos)
	if big:
		FX.shake(0.3, 0.25)
		GameSettings.vibrate(45)
	# Frenzy meter.
	var gain := 0.055 + 0.01 * minf(_combo, 10.0)
	if kind == &"human" or kind == &"police":
		gain += 0.09
	elif kind == &"shark":
		gain += 0.3
	if is_frenzy():
		_frenzy_time = minf(_frenzy_time + 0.6, FRENZY_DURATION * 1.5)
	else:
		_frenzy_meter = clampf(_frenzy_meter + gain, 0.0, 1.0)
		if _frenzy_meter >= 1.0:
			_start_frenzy()


func _combo_multiplier() -> float:
	return 1.0 + minf(maxf(_combo - 1, 0), 15) * 0.1


func _start_frenzy(duration: float = FRENZY_DURATION) -> void:
	_frenzy_time = duration
	_frenzy_meter = 1.0
	stamina = max_stamina
	_exhausted = false
	if visual:
		visual.call("set_glow", 1.0, Color(1.0, 0.6, 0.12))
	EventBus.frenzy_started.emit(duration)
	EventBus.show_message.emit("БЕЗУМИЕ!", Color(1.0, 0.72, 0.12), 2.2)
	Sfx.play(&"frenzy")
	FX.shake(0.5, 0.5)
	GameSettings.vibrate(120)


func _end_frenzy() -> void:
	_frenzy_time = 0.0
	_frenzy_meter = 0.0
	if visual:
		visual.call("set_glow", 0.0)
	EventBus.frenzy_ended.emit()


# ------------------------------------------------------------------ needs / visuals / fx

func _update_needs(delta: float) -> void:
	if GameState.is_game_over:
		return
	if not is_frenzy():
		var drain := 1.05 + (1.6 if _boosting else 0.0)
		hunger = maxf(0.0, hunger - drain * delta)
	var before := hp
	if hunger <= 0.0:
		hp -= STARVE_DRAIN * delta
	elif hunger < max_hunger * 0.2:
		hp -= HUNGRY_DRAIN * delta
	elif hunger > max_hunger * 0.75 and _state == State.SWIM:
		hp = minf(max_hp, hp + 1.5 * delta)
	if hp <= 0.0 and before > 0.0 and not _dead:
		_die("Умерла от голода" if hunger <= 0.0 else "Погибла")


func _update_visual(input: Vector2, delta: float) -> void:
	if visual == null:
		return
	var ratio := velocity.length() / cruise_speed
	if _state == State.LAND:
		ratio = 1.6
	elif _state == State.AIR:
		ratio = 0.8
	visual.call("set_swim", ratio)
	visual.call("set_turn", _turn_smooth)
	if is_frenzy():
		var pulse := 0.75 + 0.25 * sin(_time * 9.0)
		visual.call("set_glow", pulse, Color(1.0, 0.6, 0.12))


func _update_fx(delta: float) -> void:
	var p := global_position
	var water_y := WorldInfo.get_water_height(p.x, p.z)
	var fwd := get_forward()
	if _state == State.SWIM and p.y > water_y - 1.0 and velocity.length() > 2.0:
		_wake_t -= delta
		if _wake_t <= 0.0:
			_wake_t = 0.1
			FX.wake(Vector3(p.x, water_y, p.z), Vector3(fwd.x, 0.0, fwd.z).normalized(), velocity.length() / cruise_speed)
	if _state == State.SWIM and _underwater and (_boosting or _lunge_t > 0.0):
		_bubble_t -= delta
		if _bubble_t <= 0.0:
			_bubble_t = 0.16
			FX.bubbles(p - fwd * body_length * 0.3, 0.5)


## v1.1: research-vessel ultrasonic repeller. Inside `radius` → stun (~1 s × strength,
## stronger near the origin) and a push away from the origin.
func _on_sonic_pulse(origin: Vector3, radius: float, strength: float) -> void:
	if _dead or radius <= 0.0 or strength <= 0.0:
		return
	var off := global_position - origin
	var d := off.length()
	if d > radius:
		return
	var k := 1.0 - 0.5 * clampf(d / radius, 0.0, 1.0)
	var dir := off / d if d > 0.05 else -get_forward()
	apply_stun(clampf(1.0 * strength * k, 0.2, 3.0), dir * (9.0 * strength * k) + Vector3.UP * (1.5 * strength * k))
	FX.shake(clampf(0.25 + 0.25 * strength * k, 0.2, 0.6), 0.5)
	GameSettings.vibrate(int(clampf(60.0 * strength, 30.0, 150.0)))
	EventBus.floating_text.emit(global_position + Vector3.UP * 1.6, "ОГЛУШЕНА!", Color(0.55, 0.9, 1.0))


func _emit_stats() -> void:
	EventBus.player_stats_changed.emit(hp, max_hp, hunger, max_hunger, stamina, max_stamina)
	EventBus.frenzy_progress.emit(_frenzy_meter)
