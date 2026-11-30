extends Node3D
## Patrol submarine (groups "submarine", "damageable").
##
## Kinematic patrol between waypoints at depth (keeps clear of the seabed, the surface
## and WorldInfo solids / caves). Two steerable searchlights (SpotLight3D managed by the
## subs light budget + fake volumetric beam cones). A shark caught inside a beam (cone +
## range + not occluded by terrain / solids) raises the alarm: sub_alarm loop, sonar pings,
## red flashing beacons, EventBus.submarine_alarm (throttled) and the beams track it.
## Bites (apply_damage) and rams (Area3D, mask = player) dent the hull, throw sparks,
## bubbles and dark smoke; at 0 HP the lights flicker out and it sinks to the seabed,
## where it stays as a wreck for `wreck_time` seconds.

signal destroyed(sub: Node3D)

const SB := preload("res://subs/sub_builder.gd")
const SubLights := preload("res://subs/sub_lights.gd")
const SubParticles := preload("res://subs/sub_particles.gd")

enum State { PATROL, ALARM, SINKING, WRECK }

@export var ai_enabled: bool = true
@export var max_hp: float = 700.0
@export var patrol_speed: float = 3.2
@export var score_value: int = 1200
@export var wreck_time: float = 80.0

const BEAM_RANGE := 26.0
const BEAM_HALF_ANGLE := 0.27
const SPOT_ANGLE := 17.0
const BEAM_VIS_ANGLE := 0.24
const TERRAIN_CLEAR := 5.5
const SURFACE_CLEAR := 6.0
const SOLID_CLEAR := 9.0
const TURN_RATE := 0.26
const RAM_MIN_SPEED := 4.5
const RAM_DAMAGE_PER_MS := 9.0
const ALARM_HOLD := 5.0
const ALARM_SIGNAL_INTERVAL := 2.5
const PING_INTERVAL := 2.2
const LAMP_YAW_LIMIT := 1.25
const SPOT_ENERGY := 7.0

var hp: float = 700.0
var state: int = State.PATROL
var velocity: Vector3 = Vector3.ZERO

var _rng := RandomNumberGenerator.new()
var _yaw: float = 0.0
var _yaw_rate: float = 0.0
var _pitch: float = 0.0
var _roll: float = 0.0
var _vy: float = 0.0
var _speed: float = 0.0
var _target: Vector3 = Vector3.ZERO
var _has_target: bool = false
var _target_age: float = 0.0
var _time: float = 0.0
var _player: Node3D
var _alarm_t: float = 0.0
var _seen: bool = false
var _seen_t: float = 0.0
var _alarm_signal_t: float = 0.0
var _ping_t: float = 0.0
var _detect_t: float = 0.0
var _beam_len_t: float = 0.0
var _alarm_snd: AudioStreamPlayer3D
var _engine_snd: AudioStreamPlayer3D
var _ram_cd: float = 0.0
var _player_in_zone: bool = false
var _jolt: Vector3 = Vector3.ZERO
var _jolt_rot: Vector3 = Vector3.ZERO
var _dents: Array[Vector4] = []
var _dent_next: int = 0
var _power: float = 1.0
var _flicker_t: float = 0.0
var _sink_v: float = 0.0
var _wreck_t: float = 0.0
var _settle_xf: Transform3D
var _bubble_t: float = 0.0
var _shark_pos: Vector3 = Vector3.ZERO
var _alarm_level: float = 0.0
var _last_alarm_param: float = -1.0
var _last_power_param: float = -1.0
var _beams_on: bool = true

var _hull_mi: MeshInstance3D
var _geoms: Array[GeometryInstance3D] = []
var _prop: MeshInstance3D
var _sail_planes: MeshInstance3D
var _stern_planes: MeshInstance3D
var _rudder: MeshInstance3D
var _heads: Array[MeshInstance3D] = []
var _lamps: Array[Node3D] = []
var _spots: Array[SpotLight3D] = []
var _beams: Array[MeshInstance3D] = []
var _lens_glows: Array[MeshInstance3D] = []
var _beacon_glows: Array[MeshInstance3D] = []
var _beam_len: Array[float] = [BEAM_RANGE, BEAM_RANGE]
var _lamp_yaw: Array[float] = [0.0, 0.0]
var _lamp_pitch: Array[float] = [-0.3, -0.3]
var _prop_bubbles: GPUParticles3D
var _sparks: GPUParticles3D
var _smokes: Array[GPUParticles3D] = []
var _body: AnimatableBody3D
var _zone: Area3D


func _ready() -> void:
	add_to_group(&"submarine")
	add_to_group(Edibles.GROUP_DAMAGEABLE)
	_rng.randomize()
	hp = max_hp
	_yaw = rotation.y
	_build()
	_apply_quality()
	EventBus.quality_changed.connect(_on_quality_changed)
	_engine_snd = Sfx.play_attached(&"engine", self, -14.0, 0.42)


func _exit_tree() -> void:
	for s in _spots:
		SubLights.unregister(s)
	_stop_alarm_sound()
	if _engine_snd:
		Sfx.stop_attached(_engine_snd)
		_engine_snd = null


# =================================================================== public API

func apply_damage(amount: float, source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void:
	if state >= State.SINKING or amount <= 0.0:
		return
	if hit_position == Vector3.ZERO:
		hit_position = global_position + Vector3.UP
	hp = maxf(hp - amount, 0.0)
	var ratio := hp / max_hp
	var surf := _closest_hull_point(hit_position)
	_add_dent(surf, amount)
	_spark_at(surf)
	FX.bubbles(surf, clampf(amount / 40.0, 0.6, 2.0))
	Sfx.play(&"metal_hit", surf, 0.0, _rng.randf_range(0.8, 1.05))
	if amount > 35.0 or _rng.randf() < 0.35:
		Sfx.play(&"metal_creak", global_position, -2.0, _rng.randf_range(0.85, 1.1))
	var away := (global_position - surf)
	away.y *= 0.3
	if away.length() > 0.01:
		_jolt += away.normalized() * minf(amount, 120.0) * 0.012
	_jolt_rot += Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * minf(amount, 120.0) * 0.0018
	_set_param_all(&"wear", clampf((1.0 - ratio) * 1.2, 0.0, 1.0))
	if source != null and source.is_in_group(&"player"):
		_shark_pos = (source as Node3D).global_position
		_raise_alarm(false)
	if hp <= 0.0:
		_destroy()
		return
	if ratio < 0.6 and _smokes.size() < 1:
		_add_smoke(0, 0.8)
	if ratio < 0.3 and _smokes.size() < 2:
		_add_smoke(1, 1.0)


## Sphere radius used by Edibles.find_damageables(). The hull is a long capsule, so the
## radius is fitted around the player's mouth: the sphere test then matches the real hull
## distance for the player's bite (other callers get a generous approximation).
func get_hit_radius() -> float:
	var pl := _get_player()
	if pl != null:
		var m := pl.global_position
		if pl.has_method("get_mouth_node"):
			var mn: Variant = pl.call("get_mouth_node")
			if mn is Node3D:
				m = (mn as Node3D).global_position
		var dc := m.distance_to(global_position)
		if dc < SB.LENGTH:
			var ds := 0.0 if _inside_hull(m) else m.distance_to(_closest_hull_point(m))
			return maxf(dc - ds + 0.3, 1.5)
	return SB.HALF


func is_dead() -> bool:
	return state >= State.SINKING


func is_alarmed() -> bool:
	return state == State.ALARM


func is_wreck() -> bool:
	return state == State.WRECK


func get_hp_ratio() -> float:
	return hp / max_hp


func get_state_name() -> String:
	return ["patrol", "alarm", "sinking", "wreck"][state]


func get_forward() -> Vector3:
	return Vector3(-sin(_yaw), 0.0, -cos(_yaw))


## Test / manager hook: force a patrol waypoint.
func set_waypoint(p: Vector3) -> void:
	_target = p
	_has_target = true
	_target_age = 0.0


## Searchlight world transforms (beam origin, -Z = beam direction).
func get_lamp_transforms() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for l in _lamps:
		out.append(l.global_transform)
	return out


# =================================================================== build

func _mi(mesh: Mesh, parent: Node3D, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.visibility_range_end = 300.0
	parent.add_child(m)
	return m


func _glow(parent: Node3D, pos: Vector3, size: float, color: Color) -> MeshInstance3D:
	var g := MeshInstance3D.new()
	g.mesh = SB.get_glow_mesh()
	g.position = pos
	g.scale = Vector3.ONE * size
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.visibility_range_end = 160.0
	parent.add_child(g)
	g.set_instance_shader_parameter(&"glow_color", color)
	return g


func _build() -> void:
	_hull_mi = _mi(SB.get_hull_mesh(), self)
	_geoms.append(_hull_mi)
	_prop = _mi(SB.get_prop_mesh(), self, SB.PROP_POS)
	_sail_planes = _mi(SB.get_sail_planes_mesh(), self, SB.SAIL_PLANE_POS)
	_stern_planes = _mi(SB.get_stern_planes_mesh(), self, SB.STERN_POS)
	_rudder = _mi(SB.get_rudder_mesh(), self, SB.STERN_POS)
	_geoms.append_array([_prop, _sail_planes, _stern_planes, _rudder])
	for hpos in SB.HEAD_POS:
		var h := _mi(SB.get_head_mesh(), self, hpos)
		h.visibility_range_end = 70.0
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_heads.append(h)
		_geoms.append(h)
	for i in SB.LAMP_POS.size():
		var pivot := Node3D.new()
		pivot.name = "Lamp%d" % i
		pivot.position = SB.LAMP_POS[i]
		add_child(pivot)
		_lamps.append(pivot)
		var housing := _mi(SB.get_lamp_mesh(), pivot)
		_geoms.append(housing)
		var spot := SpotLight3D.new()
		spot.position = Vector3(0, 0, -0.3)
		spot.spot_range = BEAM_RANGE + 6.0
		spot.spot_angle = SPOT_ANGLE
		spot.spot_angle_attenuation = 0.6
		spot.spot_attenuation = 0.7
		spot.light_energy = SPOT_ENERGY
		spot.light_color = Color(1.0, 0.94, 0.82)
		spot.light_specular = 0.35
		spot.light_volumetric_fog_energy = 0.0
		spot.shadow_bias = 0.08
		pivot.add_child(spot)
		_spots.append(spot)
		SubLights.register(spot, SubLights.KIND_SUB)
		var beam := MeshInstance3D.new()
		beam.mesh = SB.get_beam_mesh()
		beam.position = Vector3(0, 0, -0.26)
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.visibility_range_end = 140.0
		pivot.add_child(beam)
		_beams.append(beam)
		_lens_glows.append(_glow(pivot, Vector3(0, 0, -0.33), 1.3, Color(1.0, 0.92, 0.75)))
	for bp in SB.BEACON_POS:
		_beacon_glows.append(_glow(self, bp, 1.0, Color(1.0, 0.1, 0.05)))
	_update_beam_mesh_scale()

	_prop_bubbles = SubParticles.bubble_stream(26, 2.4)
	_prop_bubbles.position = SB.PROP_POS + Vector3(0, 0, 0.7)
	add_child(_prop_bubbles)
	_sparks = SubParticles.sparks()
	add_child(_sparks)

	# Solid hull so the shark bumps into it (layer 1 like other static obstacles).
	_body = AnimatableBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = SB.R
	cap.height = SB.LENGTH - 0.6
	cs.shape = cap
	cs.rotation.x = PI * 0.5
	cs.position = Vector3(0, 0, -0.1)
	_body.add_child(cs)
	var cs2 := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(0.85, SB.SAIL_H, 3.3)
	cs2.shape = bx
	cs2.position = Vector3(0, SB.SAIL_BASE + SB.SAIL_H * 0.5, SB.SAIL_Z)
	_body.add_child(cs2)

	# Ram detector.
	_zone = Area3D.new()
	_zone.collision_layer = 0
	_zone.collision_mask = 1 << 1
	_zone.monitorable = false
	add_child(_zone)
	var zs := CollisionShape3D.new()
	var zc := CapsuleShape3D.new()
	zc.radius = SB.R + 1.3
	zc.height = SB.LENGTH + 2.2
	zs.shape = zc
	zs.rotation.x = PI * 0.5
	_zone.add_child(zs)
	var zs2 := CollisionShape3D.new()
	var zb := BoxShape3D.new()
	zb.size = Vector3(2.6, SB.SAIL_H + 1.4, 4.6)
	zs2.shape = zb
	zs2.position = cs2.position
	_zone.add_child(zs2)
	_zone.body_entered.connect(_on_zone_body_entered)
	_zone.body_exited.connect(_on_zone_body_exited)


func _apply_quality() -> void:
	_beams_on = bool(GameSettings.get_q("light_beams", true))
	for b in _beams:
		b.visible = _beams_on and state < State.SINKING


func _on_quality_changed(_level: int) -> void:
	_apply_quality()


func _set_param_all(param: StringName, value: Variant) -> void:
	for g in _geoms:
		if is_instance_valid(g):
			g.set_instance_shader_parameter(param, value)


# =================================================================== frame update

func _physics_process(delta: float) -> void:
	_time += delta
	_ram_cd = maxf(_ram_cd - delta, 0.0)
	match state:
		State.PATROL, State.ALARM:
			if ai_enabled:
				_update_ai(delta)
			else:
				velocity = velocity.lerp(Vector3.ZERO, clampf(delta, 0.0, 1.0))
				_speed = 0.0
				_vy = 0.0
				_yaw_rate = 0.0
			_move(delta)
			if _player_in_zone:
				_check_ram()
		State.SINKING:
			_update_sinking(delta)
		State.WRECK:
			_update_wreck(delta)


func _process(delta: float) -> void:
	SubLights.tick(self)
	_update_power(delta)
	_update_alarm(delta)
	_update_lamps(delta)
	_update_parts(delta)


# =================================================================== AI / movement

func _get_player() -> Node3D:
	if _player == null or not is_instance_valid(_player):
		_player = Edibles.get_player(get_tree())
	return _player


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


func _update_ai(delta: float) -> void:
	_target_age += delta
	var desired_dir: Vector3
	var desired_speed: float
	var want_y: float
	if state == State.ALARM:
		var to := _shark_pos - global_position
		var d := to.length()
		desired_dir = to if d > 0.5 else get_forward()
		desired_speed = clampf((d - 15.0) * 0.25, -1.0, 2.0)
		want_y = _shark_pos.y + 2.0
	else:
		if not _has_target or _flat_dist(_target) < 14.0 or _target_age > 75.0:
			_pick_target()
		desired_dir = _target - global_position
		desired_speed = patrol_speed
		want_y = _target.y
	_steer(desired_dir, desired_speed, want_y, delta)


func _steer(desired_dir: Vector3, desired_speed: float, want_y: float, delta: float) -> void:
	var pos := global_position
	var fwd := get_forward()
	var want_yaw := atan2(-desired_dir.x, -desired_dir.z)
	# --- terrain / shallows ahead → turn towards open ocean (+Z)
	var a1 := pos + fwd * 10.0
	var a2 := pos + fwd * 22.0
	var h0 := WorldInfo.get_terrain_height(pos.x, pos.z)
	var h1 := WorldInfo.get_terrain_height(a1.x, a1.z)
	var h2 := WorldInfo.get_terrain_height(a2.x, a2.z)
	var floor_y := maxf(h0, maxf(h1, h2)) + TERRAIN_CLEAR
	var ceil_y := WorldInfo.WATER_LEVEL - SURFACE_CLEAR
	if h2 > ceil_y - TERRAIN_CLEAR - 1.0 or not WorldInfo.is_inside_world(a2, 20.0):
		var off_yaw := PI
		if not WorldInfo.is_inside_world(a2, 20.0):
			var c := Vector3((WorldInfo.WORLD_MIN.x + WorldInfo.WORLD_MAX.x) * 0.5, 0.0, 260.0) - pos
			off_yaw = atan2(-c.x, -c.z)
		want_yaw = lerp_angle(want_yaw, off_yaw, 0.85)
		_has_target = false if _target_age > 3.0 else _has_target
	# --- solids (caves): probe ahead and to both sides, steer to the clearer side
	var sd := WorldInfo.get_solid_distance(a1)
	if sd < SOLID_CLEAR:
		var left := pos + fwd.rotated(Vector3.UP, 0.7) * 10.0
		var right := pos + fwd.rotated(Vector3.UP, -0.7) * 10.0
		var sl := WorldInfo.get_solid_distance(left)
		var sr := WorldInfo.get_solid_distance(right)
		want_yaw = _yaw + (0.9 if sl > sr else -0.9)
		var up := WorldInfo.get_solid_distance(a1 + Vector3.UP * 5.0)
		var dn := WorldInfo.get_solid_distance(a1 + Vector3.DOWN * 5.0)
		want_y += 4.0 if up > dn else -4.0
		if _target_age > 2.0:
			_has_target = false
	var dyaw := wrapf(want_yaw - _yaw, -PI, PI)
	var rate := clampf(dyaw * 0.6, -TURN_RATE, TURN_RATE)
	_yaw_rate = lerpf(_yaw_rate, rate, clampf(delta * 1.2, 0.0, 1.0))
	_yaw = wrapf(_yaw + _yaw_rate * delta, -PI, PI)
	var turn_slow := 1.0 - minf(absf(dyaw) / PI, 1.0) * 0.55
	_speed = move_toward(_speed, desired_speed * turn_slow, delta * 0.7)
	var ty := want_y
	if floor_y < ceil_y:
		ty = clampf(want_y, floor_y, ceil_y)
	else:
		ty = ceil_y
	_vy = move_toward(_vy, clampf((ty - pos.y) * 0.35, -1.1, 1.1), delta * 0.8)


func _move(delta: float) -> void:
	velocity = get_forward() * _speed + Vector3(0, _vy, 0)
	var p := global_position + velocity * delta + _jolt * delta * 3.0
	var floor_now := WorldInfo.get_terrain_height(p.x, p.z) + SB.R + 0.6
	p.y = clampf(p.y, floor_now, WorldInfo.WATER_LEVEL - 2.5)
	p.x = clampf(p.x, WorldInfo.WORLD_MIN.x + 5.0, WorldInfo.WORLD_MAX.x - 5.0)
	p.z = clampf(p.z, WorldInfo.WORLD_MIN.y + 5.0, WorldInfo.WORLD_MAX.y - 5.0)
	_jolt = _jolt.lerp(Vector3.ZERO, clampf(delta * 2.5, 0.0, 1.0))
	_jolt_rot = _jolt_rot.lerp(Vector3.ZERO, clampf(delta * 1.6, 0.0, 1.0))
	var want_pitch := clampf(atan2(_vy, maxf(absf(_speed), 1.5)), -0.22, 0.22)
	_pitch = lerpf(_pitch, want_pitch, clampf(delta * 0.8, 0.0, 1.0))
	_roll = lerpf(_roll, clampf(-_yaw_rate * 1.3, -0.25, 0.25), clampf(delta * 1.5, 0.0, 1.0))
	var sway := sin(_time * 0.6) * 0.012
	global_transform = Transform3D(Basis.from_euler(Vector3(_pitch + _jolt_rot.x, _yaw, _roll + sway + _jolt_rot.z)), p)


func _pick_target() -> void:
	_target_age = 0.0
	var pl := _get_player()
	for i in 16:
		var a := _rng.randf() * TAU
		var dist := _rng.randf_range(45.0, 100.0)
		var base := global_position
		if pl != null and _flat_dist(pl.global_position) > 110.0 and i < 8:
			base = global_position.lerp(pl.global_position, 0.5)
		var p := base + Vector3(cos(a), 0.0, sin(a)) * dist
		p.x = clampf(p.x, WorldInfo.WORLD_MIN.x + 30.0, WorldInfo.WORLD_MAX.x - 30.0)
		p.z = clampf(p.z, WorldInfo.WORLD_MIN.y + 30.0, WorldInfo.WORLD_MAX.y - 30.0)
		var d := WorldInfo.get_shore_distance(p.x, p.z)
		if d < 110.0 or d > 340.0:
			continue
		var fl := WorldInfo.get_terrain_height(p.x, p.z)
		if fl > -(SURFACE_CLEAR + TERRAIN_CLEAR + 1.5):
			continue
		p.y = clampf(fl + _rng.randf_range(7.0, 12.0), fl + TERRAIN_CLEAR + 0.5, -SURFACE_CLEAR - 0.5)
		p.y = maxf(p.y, -40.0)
		if WorldInfo.get_solid_distance(p) < SOLID_CLEAR + 3.0:
			continue
		_target = p
		_has_target = true
		return
	_target = global_position + Vector3(_rng.randf_range(-30.0, 30.0), 0.0, 45.0)
	_target.y = global_position.y
	_has_target = true


# =================================================================== detection / alarm

func _shark_in_beam(sp: Vector3) -> bool:
	for lamp in _lamps:
		var o := lamp.global_position
		var to := sp - o
		var d := to.length()
		if d > BEAM_RANGE:
			continue
		if d < 1.0:
			return true
		var fwd := -lamp.global_transform.basis.z
		var ang := acos(clampf(fwd.dot(to / d), -1.0, 1.0))
		if ang > BEAM_HALF_ANGLE + atan(1.1 / d):
			continue
		if _occluded(o, sp):
			continue
		return true
	return false


func _occluded(a: Vector3, b: Vector3) -> bool:
	var steps := clampi(int(a.distance_to(b) / 2.5), 2, 12)
	for k in range(1, steps):
		var p := a.lerp(b, float(k) / float(steps))
		if p.y < WorldInfo.get_terrain_height(p.x, p.z) + 0.15:
			return true
		if WorldInfo.get_solid_distance(p) < 0.0:
			return true
	return false


func _player_valid(pl: Node3D) -> bool:
	if pl == null:
		return false
	if pl.has_method("is_dead") and bool(pl.call("is_dead")):
		return false
	var sp := pl.global_position
	return sp.y < WorldInfo.get_water_height(sp.x, sp.z) + 0.3


func _update_alarm(delta: float) -> void:
	if state >= State.SINKING:
		_alarm_level = 0.0
		return
	_detect_t -= delta
	_alarm_signal_t -= delta
	if _detect_t <= 0.0:
		_detect_t = 0.1
		var pl := _get_player()
		_seen = _player_valid(pl) and _shark_in_beam(pl.global_position)
		if _seen:
			_shark_pos = pl.global_position
			_seen_t = 0.0
			_raise_alarm(true)
		elif state == State.ALARM and _player_valid(pl):
			# Beams keep tracking the shark while it is close and not hidden by rock.
			var sp := pl.global_position
			if sp.distance_to(global_position) < BEAM_RANGE * 1.1 and not _occluded(_lamps[0].global_position, sp):
				_shark_pos = _shark_pos.lerp(sp, 0.5)
	_seen_t += delta
	if state == State.ALARM:
		_alarm_t -= delta
		_ping_t -= delta
		if _ping_t <= 0.0:
			_ping_t = PING_INTERVAL
			Sfx.play(&"sonar_ping", global_position)
		_alarm_level = pow(0.5 + 0.5 * sin(_time * 10.0), 2.0)
		if _alarm_t <= 0.0:
			state = State.PATROL
			_has_target = false
			_stop_alarm_sound()
	else:
		_alarm_level = 0.0


func _raise_alarm(spotted: bool) -> void:
	if state >= State.SINKING:
		return
	_alarm_t = ALARM_HOLD
	if state != State.ALARM:
		state = State.ALARM
		_ping_t = 0.0
		if _alarm_snd == null:
			_alarm_snd = Sfx.play_attached(&"sub_alarm", self)
	if spotted and _alarm_signal_t <= 0.0:
		_alarm_signal_t = ALARM_SIGNAL_INTERVAL
		EventBus.submarine_alarm.emit(self, _shark_pos)


func _stop_alarm_sound() -> void:
	if _alarm_snd:
		Sfx.stop_attached(_alarm_snd)
		_alarm_snd = null


# =================================================================== visuals

func _update_lamps(delta: float) -> void:
	var alive := state < State.SINKING
	for i in _lamps.size():
		var lamp := _lamps[i]
		var ty: float
		var tp: float
		if alive and state == State.ALARM:
			var ld := global_transform.basis.inverse() * (_shark_pos - lamp.global_position)
			ty = clampf(atan2(-ld.x, -ld.z), -LAMP_YAW_LIMIT, LAMP_YAW_LIMIT)
			tp = clampf(atan2(ld.y, Vector2(ld.x, ld.z).length()), -1.2, 0.7)
		elif alive:
			ty = sin(_time * 0.45 + float(i) * 2.1) * 0.55 + (-0.18 if i == 0 else 0.18)
			tp = -0.32 + sin(_time * 0.31 + float(i) * 1.3) * 0.18
		else:
			ty = _lamp_yaw[i]
			tp = lerpf(_lamp_pitch[i], -0.9, delta * 0.3)
		var rate := (1.7 if state == State.ALARM else 0.8) * delta
		_lamp_yaw[i] = move_toward(_lamp_yaw[i], ty, rate)
		_lamp_pitch[i] = move_toward(_lamp_pitch[i], tp, rate)
		lamp.basis = Basis.from_euler(Vector3(_lamp_pitch[i], _lamp_yaw[i], 0.0))
	# beam length: stop where the beam meets the seabed / rock (5 Hz)
	_beam_len_t -= delta
	if _beam_len_t <= 0.0 and _beams_on:
		_beam_len_t = 0.2
		for i in _lamps.size():
			var o := _lamps[i].global_position
			var dir := -_lamps[i].global_transform.basis.z
			var hit := BEAM_RANGE
			var k := 1
			while k <= 13:
				var p := o + dir * (2.0 * float(k))
				if p.y < WorldInfo.get_terrain_height(p.x, p.z) or WorldInfo.get_solid_distance(p) < 0.0:
					hit = 2.0 * float(k) + 0.5
					break
				k += 1
			_beam_len[i] = minf(hit, BEAM_RANGE)
		_update_beam_mesh_scale()
	var lamp_level := _power
	var inten := lamp_level * (1.25 if state == State.ALARM else 1.0)
	for i in _beams.size():
		_beams[i].set_instance_shader_parameter(&"intensity", inten)
		_spots[i].light_energy = SPOT_ENERGY * lamp_level
		_lens_glows[i].set_instance_shader_parameter(&"intensity", lamp_level * 1.2)
	for g in _beacon_glows:
		g.set_instance_shader_parameter(&"intensity", (_alarm_level * 1.7 + 0.06) * _power)


func _update_beam_mesh_scale() -> void:
	for i in _beams.size():
		var cur: Vector3 = _beams[i].scale
		var len_target := _beam_len[i]
		var l := lerpf(cur.z, len_target, 0.5) if cur.z > 0.01 else len_target
		var r := l * tan(BEAM_VIS_ANGLE)
		_beams[i].scale = Vector3(r, r, l)


func _update_parts(delta: float) -> void:
	var alive := state < State.SINKING
	if alive:
		_prop.rotation.z = wrapf(_prop.rotation.z + delta * (2.0 + absf(_speed) * 3.6), -PI, PI)
	elif state == State.SINKING:
		_prop.rotation.z = wrapf(_prop.rotation.z + delta * maxf(_speed, 0.0) * 2.0, -PI, PI)
	_sail_planes.rotation.x = lerpf(_sail_planes.rotation.x, clampf(_vy * 0.35, -0.35, 0.35), delta * 2.0)
	_stern_planes.rotation.x = lerpf(_stern_planes.rotation.x, clampf(-_vy * 0.3, -0.35, 0.35), delta * 2.0)
	_rudder.rotation.y = lerpf(_rudder.rotation.y, clampf(-_yaw_rate * 2.2, -0.45, 0.45), delta * 2.0)
	for i in _heads.size():
		var h := _heads[i]
		var hy := sin(_time * 0.35 + float(i) * 2.0) * 0.45
		var hx := sin(_time * 0.23 + float(i)) * 0.08
		if state == State.ALARM:
			var ld := global_transform.basis.inverse() * (_shark_pos - h.global_position)
			hy = clampf(atan2(-ld.x, -ld.z), -1.1, 1.1)
			hx = clampf(atan2(ld.y, Vector2(ld.x, ld.z).length()), -0.5, 0.4)
		elif not alive:
			hy = sin(_time * 7.0 + float(i)) * 0.6
		h.rotation.y = lerp_angle(h.rotation.y, hy, delta * 3.0)
		h.rotation.x = lerpf(h.rotation.x, hx, delta * 3.0)
	if _prop_bubbles:
		var on := alive and absf(_speed) > 0.3
		_prop_bubbles.emitting = on
		_prop_bubbles.amount_ratio = clampf(absf(_speed) / maxf(patrol_speed, 0.1), 0.25, 1.0)
	if absf(_alarm_level - _last_alarm_param) > 0.02:
		_last_alarm_param = _alarm_level
		_set_param_all(&"alarm", _alarm_level)


func _update_power(delta: float) -> void:
	var p := 1.0
	if state >= State.SINKING:
		if _flicker_t > 0.0:
			_flicker_t -= delta
			p = (_rng.randf_range(0.3, 1.0) if _rng.randf() < 0.55 else 0.0) * clampf(_flicker_t / 2.0, 0.0, 1.0)
			if _flicker_t <= 0.0:
				for s in _spots:
					SubLights.set_wanted(s, false)
				for b in _beams:
					b.visible = false
		else:
			p = 0.0
	elif hp / max_hp < 0.3:
		p = 0.35 if _rng.randf() < 0.06 else 1.0
	_power = p
	if absf(p - _last_power_param) > 0.01:
		_last_power_param = p
		_set_param_all(&"power", p)


# =================================================================== damage

func _closest_hull_point(world_p: Vector3) -> Vector3:
	var l := to_local(world_p)
	# sail box
	var sail_half := Vector3(0.42, SB.SAIL_H * 0.5, 1.6)
	var sail_c := Vector3(0, SB.SAIL_BASE + SB.SAIL_H * 0.5, SB.SAIL_Z)
	if l.y > SB.R * 0.9 and absf(l.z - sail_c.z) < sail_half.z + 0.3:
		var q := l - sail_c
		q = Vector3(clampf(q.x, -sail_half.x, sail_half.x), clampf(q.y, -sail_half.y, sail_half.y), clampf(q.z, -sail_half.z, sail_half.z))
		if absf(q.x) < sail_half.x and absf(q.y) < sail_half.y and absf(q.z) < sail_half.z:
			q.x = signf(l.x - sail_c.x + 0.0001) * sail_half.x
		return to_global(sail_c + q)
	var z := clampf(l.z, -SB.HALF + 1.2, SB.HALF - 0.6)
	if l.z < -SB.HALF + 1.2:
		var c := Vector3(0, 0, -SB.HALF + 1.2)
		var dv := l - c
		if dv.length() < 0.01:
			dv = Vector3.FORWARD
		return to_global(c + dv.normalized() * SB.hull_radius(SB.DOME_S))
	var r := SB.hull_radius(SB.HALF - z)
	var radial := Vector2(l.x, l.y)
	if radial.length() < 0.01:
		radial = Vector2(0, 1)
	radial = radial.normalized()
	return to_global(Vector3(radial.x * r, radial.y * r * SB.RY, z))


func _inside_hull(world_p: Vector3) -> bool:
	var l := to_local(world_p)
	if absf(l.z) > SB.HALF:
		return false
	var r := SB.hull_radius(SB.HALF - l.z)
	return Vector2(l.x, l.y / SB.RY).length() < r


func _add_dent(world_p: Vector3, amount: float) -> void:
	var l := _hull_mi.to_local(world_p)
	var radius := clampf(0.42 + amount / 140.0, 0.42, 1.0)
	for i in _dents.size():
		var d: Vector4 = _dents[i]
		if Vector3(d.x, d.y, d.z).distance_to(l) < 0.45:
			d.w = minf(d.w + 0.12, 1.1)
			_dents[i] = d
			_hull_mi.set_instance_shader_parameter(StringName("dent_%d" % i), d)
			return
	var v := Vector4(l.x, l.y, l.z, radius)
	var idx := _dent_next
	if _dents.size() < 6:
		_dents.append(v)
		idx = _dents.size() - 1
	else:
		_dents[idx] = v
		_dent_next = (_dent_next + 1) % 6
	_hull_mi.set_instance_shader_parameter(StringName("dent_%d" % idx), v)


func _spark_at(p: Vector3) -> void:
	if _sparks == null:
		return
	_sparks.global_position = p
	_sparks.restart()


func _add_smoke(slot: int, strength: float) -> void:
	var e := SubParticles.smoke(strength)
	e.position = SB.SMOKE_POS[clampi(slot, 0, SB.SMOKE_POS.size() - 1)]
	add_child(e)
	_smokes.append(e)


func _on_zone_body_entered(body: Node) -> void:
	if body.is_in_group(&"player"):
		_player_in_zone = true
		_player = body as Node3D
		_check_ram()


func _on_zone_body_exited(body: Node) -> void:
	if body.is_in_group(&"player"):
		_player_in_zone = false


func _check_ram() -> void:
	if _ram_cd > 0.0 or state >= State.SINKING:
		return
	var pl := _get_player()
	if pl == null or (pl.has_method("is_dead") and bool(pl.call("is_dead"))):
		return
	var pv: Vector3 = pl.get("velocity") if "velocity" in pl else Vector3.ZERO
	var rel := pv - velocity
	var contact := _closest_hull_point(pl.global_position)
	var to_sub := contact - pl.global_position
	var dist := to_sub.length()
	if dist > 2.6 and not _inside_hull(pl.global_position):
		return
	var n := to_sub / dist if dist > 0.05 else (global_position - pl.global_position).normalized()
	var closing := rel.dot(n)
	if closing < RAM_MIN_SPEED:
		return
	var dmg := (closing - 3.0) * RAM_DAMAGE_PER_MS
	if pl.has_method("is_frenzy") and bool(pl.call("is_frenzy")):
		dmg *= 1.5
	_ram_cd = 0.8
	if pl.has_method("apply_knockback"):
		pl.call("apply_knockback", -n * closing * 0.7 + Vector3.UP * 1.5)
	FX.shake(clampf(closing / 16.0, 0.25, 0.8), 0.45)
	FX.hit_stop(0.05)
	GameSettings.vibrate(80)
	apply_damage(dmg, pl, contact)


# =================================================================== destruction

func _destroy() -> void:
	if state >= State.SINKING:
		return
	state = State.SINKING
	hp = 0.0
	remove_from_group(Edibles.GROUP_DAMAGEABLE)
	_stop_alarm_sound()
	if _engine_snd:
		Sfx.stop_attached(_engine_snd)
		_engine_snd = null
	var pos := global_position
	_alarm_level = 0.0
	_flicker_t = 2.6
	_sink_v = 0.25
	FX.bubbles(pos, 3.0)
	FX.bubbles(pos + get_forward() * 4.0, 2.0)
	FX.shake(0.6, 0.7)
	Sfx.play(&"explosion", pos, -5.0, 0.7)
	Sfx.play(&"metal_creak", pos, 2.0, 0.8)
	while _smokes.size() < 2:
		_add_smoke(_smokes.size(), 1.0)
	GameState.add_score(score_value)
	EventBus.floating_text.emit(pos + Vector3.UP * 3.5, "+%d" % score_value, Color(1.0, 0.85, 0.3))
	EventBus.show_message.emit("ПОДЛОДКА УНИЧТОЖЕНА!", Color(1.0, 0.85, 0.3), 1.8)
	EventBus.submarine_destroyed.emit(self, pos)
	destroyed.emit(self)


func _update_sinking(delta: float) -> void:
	_sink_v = minf(_sink_v + delta * 0.45, 2.4)
	_speed = move_toward(_speed, 0.0, delta * 0.6)
	_vy = -_sink_v
	velocity = get_forward() * _speed + Vector3.DOWN * _sink_v
	var p := global_position + velocity * delta
	_pitch = lerpf(_pitch, -0.3, clampf(delta * 0.3, 0.0, 1.0))
	_roll = lerpf(_roll, 0.35, clampf(delta * 0.25, 0.0, 1.0))
	global_transform = Transform3D(Basis.from_euler(Vector3(_pitch, _yaw, _roll)), p)
	_bubble_t -= delta
	if _bubble_t <= 0.0:
		_bubble_t = 0.35
		var lp := Vector3(_rng.randf_range(-0.8, 0.8), SB.R * 0.8, _rng.randf_range(-SB.HALF, SB.HALF))
		FX.bubbles(to_global(lp), 1.3)
	for lp2 in [Vector3(0, -SB.R, -SB.HALF + 0.8), Vector3(0, -SB.R, 0), Vector3(0, -SB.R, SB.HALF - 1.0)]:
		var w := to_global(lp2)
		if w.y <= WorldInfo.get_terrain_height(w.x, w.z) + 0.1:
			_settle()
			return


func _settle() -> void:
	state = State.WRECK
	_wreck_t = 0.0
	_speed = 0.0
	velocity = Vector3.ZERO
	var pos := global_position
	var fwd := get_forward()
	var hn := WorldInfo.get_terrain_height(pos.x + fwd.x * 5.0, pos.z + fwd.z * 5.0)
	var ht := WorldInfo.get_terrain_height(pos.x - fwd.x * 5.0, pos.z - fwd.z * 5.0)
	var hc := WorldInfo.get_terrain_height(pos.x, pos.z)
	var pitch := atan2(hn - ht, 10.0)
	var final_pos := Vector3(pos.x, maxf(hc, (hn + ht) * 0.5) + SB.R * SB.RY - 0.3, pos.z)
	_settle_xf = Transform3D(Basis.from_euler(Vector3(pitch, _yaw, 0.32)), final_pos)
	FX.sand_puff(pos + Vector3.DOWN * SB.R, 2.0)
	FX.bubbles(pos, 2.5)
	Sfx.play(&"metal_creak", pos, 3.0, 0.7)
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(pos) < 40.0:
		FX.shake(0.35, 0.5)


func _update_wreck(delta: float) -> void:
	_wreck_t += delta
	var k := clampf(delta * 1.5, 0.0, 1.0)
	global_transform = global_transform.interpolate_with(_settle_xf, k)
	_bubble_t -= delta
	if _bubble_t <= 0.0 and _wreck_t < 40.0:
		_bubble_t = _rng.randf_range(1.5, 3.5)
		FX.bubbles(to_global(Vector3(_rng.randf_range(-0.5, 0.5), SB.R, _rng.randf_range(-4.0, 4.0))), 0.8)
	if _wreck_t > 25.0:
		for s in _smokes:
			s.emitting = false
	if _wreck_t > wreck_time:
		var cam := get_viewport().get_camera_3d()
		var far := cam == null or cam.global_position.distance_to(global_position) > 50.0
		if far or _wreck_t > wreck_time + 40.0:
			queue_free()
