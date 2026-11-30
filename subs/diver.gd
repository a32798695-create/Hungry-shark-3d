extends Node3D
## Scuba diver (groups "diver", "edible"; edible kind &"diver").
##
## Explores the seabed with its group (flutter kick, torch pointed at the bottom, regular
## breath bubbles). Notices the shark by sight (distance + view cone, not hidden by rock)
## or by sound (player.is_boosting() within HEAR_RANGE) → rapid ascent with flailing arms
## and lots of bubbles (EventBus.diver_alerted, alerts its group). At the surface it bobs
## and later despawns. When eaten it attaches to the eater's mouth node for ~1.2 s,
## struggles, bleeds (FX.blood) and disappears.

const DB := preload("res://subs/diver_builder.gd")
const SB := preload("res://subs/sub_builder.gd")
const SubLights := preload("res://subs/sub_lights.gd")
const SubParticles := preload("res://subs/sub_particles.gd")

enum State { EXPLORE, ASCEND, SURFACE, GRABBED }

const SIGHT_RANGE := 22.0
const SIGHT_DOT := 0.25
const SENSE_RANGE := 6.0
const HEAR_RANGE := 25.0
const EXPLORE_SPEED := 1.0
const ASCENT_SPEED := 1.9
const GRAB_TIME := 1.2
const TORCH_RANGE := 11.0
const TORCH_BEAM_LEN := 6.0

var state: int = State.EXPLORE
var velocity: Vector3 = Vector3.ZERO
## Set by the owning group before add_child (or left null for a standalone diver).
var group: Node = null
var slot: int = 0
var home: Vector3 = Vector3.ZERO
var stripe_color: Color = Color(0.1, 0.75, 0.95)
var fin_color: Color = Color(1.0, 0.85, 0.1)
var tank_color: Color = Color(0.85, 0.86, 0.88)
var ai_enabled: bool = true

var _rng := RandomNumberGenerator.new()
var _body: Node3D
var _skel: Skeleton3D
var _mesh: MeshInstance3D
var _head_att: BoneAttachment3D
var _hand_att: BoneAttachment3D
var _torch: SpotLight3D
var _beam: MeshInstance3D
var _lens_glow: MeshInstance3D
var _bubbles: GPUParticles3D
var _cur_rot: Array[Vector3] = []
var _yaw: float = 0.0
var _body_pitch: float = -PI * 0.5
var _t: float = 0.0
var _kick: float = 0.0
var _breath_t: float = 0.0
var _breath_period: float = 4.2
var _check_t: float = 0.0
var _alert_delay: float = -1.0
var _alert_from: Vector3 = Vector3.ZERO
var _flee: Vector3 = Vector3.FORWARD
var _surface_t: float = 0.0
var _surface_life: float = 12.0
var _grab_node: Node3D
var _grab_time: float = 0.0
var _anim_skip: int = 0
var _player: Node3D
var _beams_on: bool = true
var _gone: bool = false


func _ready() -> void:
	add_to_group(&"diver")
	add_to_group(Edibles.GROUP_EDIBLE)
	_rng.randomize()
	if home == Vector3.ZERO:
		home = global_position
	_yaw = rotation.y
	rotation = Vector3.ZERO
	_breath_t = _rng.randf() * 4.0
	_breath_period = _rng.randf_range(3.6, 4.8)
	_check_t = _rng.randf() * 0.2
	_kick = _rng.randf() * TAU
	_surface_life = _rng.randf_range(10.0, 14.0)
	_build()
	_apply_quality()
	EventBus.quality_changed.connect(_on_quality_changed)


func _exit_tree() -> void:
	if _torch:
		SubLights.unregister(_torch)


# =================================================================== public API

func get_kind() -> StringName:
	return &"diver"


func is_alerted() -> bool:
	return state != State.EXPLORE


func is_dead() -> bool:
	return state == State.GRABBED or _gone


func get_state_name() -> String:
	return ["explore", "ascend", "surface", "grabbed"][state]


func get_body_center() -> Vector3:
	return global_position


## Make the diver flee (delay in seconds, e.g. when the group passes the alarm on).
func alert(from: Vector3, delay: float = 0.0) -> void:
	if state != State.EXPLORE:
		return
	if delay > 0.0:
		if _alert_delay < 0.0 or delay < _alert_delay:
			_alert_delay = delay
			_alert_from = from
		return
	_start_ascent(from)


# =================================================================== edible contract

func edible_query(center: Vector3, radius: float) -> Array:
	if state == State.GRABBED or _gone:
		return []
	var c := global_position
	if c.distance_to(center) <= radius + 0.45:
		return [{"provider": self, "id": 0, "position": c, "size": float(Edibles.nutrition(&"diver")["size"]), "kind": &"diver"}]
	return []


func edible_consume(_id: int, eater: Node3D) -> Dictionary:
	if state == State.GRABBED or _gone:
		return {}
	var c := global_position
	var res := Edibles.make_result(&"diver", c)
	state = State.GRABBED
	remove_from_group(Edibles.GROUP_EDIBLE)
	remove_from_group(&"diver")
	FX.blood(c, 1.2)
	FX.bubbles(c, 2.0)
	if WorldInfo.is_underwater(c + Vector3.UP * 0.5):
		Sfx.play(&"bubbles", c, 3.0, 0.8)
	else:
		Sfx.play(&"scream", c, 2.0, _rng.randf_range(1.0, 1.25))
	if group != null and is_instance_valid(group) and group.has_method("on_member_eaten"):
		group.call("on_member_eaten", self, eater.global_position if is_instance_valid(eater) else c)
	if _torch:
		SubLights.set_wanted(_torch, false)
	var mouth: Node3D = null
	if is_instance_valid(eater) and eater.has_method("get_mouth_node"):
		mouth = eater.call("get_mouth_node") as Node3D
	if mouth != null:
		_grab_node = mouth
		_grab_time = 0.0
		_bubbles.emitting = true
		_bubbles.amount_ratio = 1.0
	else:
		_gone = true
		queue_free()
	return res


# =================================================================== build

func _build() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	_skel = DB.create_skeleton()
	_skel.position = Vector3(0, -DB.CENTER_Y, 0)
	_body.add_child(_skel)
	_mesh = MeshInstance3D.new()
	_mesh.mesh = DB.get_mesh()
	_mesh.visibility_range_end = 120.0
	_mesh.visibility_range_end_margin = 10.0
	_skel.add_child(_mesh)
	_mesh.skin = DB.get_skin(_skel)
	_mesh.set_instance_shader_parameter(&"stripe_color", stripe_color)
	_mesh.set_instance_shader_parameter(&"fin_color", fin_color)
	_mesh.set_instance_shader_parameter(&"tank_color", tank_color)
	_mesh.set_instance_shader_parameter(&"lamp", 1.0)
	for i in DB.BONE_NAMES.size():
		_cur_rot.append(Vector3.ZERO)

	_head_att = BoneAttachment3D.new()
	_head_att.bone_name = "head"
	_skel.add_child(_head_att)
	_hand_att = BoneAttachment3D.new()
	_hand_att.bone_name = "forearm_r"
	_skel.add_child(_hand_att)

	var torch_root := Node3D.new()
	torch_root.position = DB.LENS_FROM_FOREARM
	torch_root.rotation.x = -PI * 0.5
	_hand_att.add_child(torch_root)
	_torch = SpotLight3D.new()
	_torch.spot_range = TORCH_RANGE
	_torch.spot_angle = 24.0
	_torch.spot_angle_attenuation = 0.8
	_torch.light_energy = 2.4
	_torch.light_color = Color(1.0, 0.96, 0.88)
	_torch.light_specular = 0.3
	_torch.light_volumetric_fog_energy = 0.0
	torch_root.add_child(_torch)
	SubLights.register(_torch, SubLights.KIND_DIVER)
	_beam = MeshInstance3D.new()
	_beam.mesh = SB.get_beam_mesh()
	var r := TORCH_BEAM_LEN * tan(deg_to_rad(17.0))
	_beam.scale = Vector3(r, r, TORCH_BEAM_LEN)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visibility_range_end = 70.0
	torch_root.add_child(_beam)
	_beam.set_instance_shader_parameter(&"intensity", 0.55)
	_lens_glow = MeshInstance3D.new()
	_lens_glow.mesh = SB.get_glow_mesh()
	_lens_glow.position = Vector3(0, 0, -0.03)
	_lens_glow.scale = Vector3.ONE * 0.45
	_lens_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lens_glow.visibility_range_end = 90.0
	torch_root.add_child(_lens_glow)
	_lens_glow.set_instance_shader_parameter(&"glow_color", Color(1.0, 0.93, 0.75))
	_lens_glow.set_instance_shader_parameter(&"intensity", 1.0)

	_bubbles = SubParticles.bubble_stream(16, 2.6)
	_bubbles.position = DB.MOUTH_FROM_HEAD
	_bubbles.emitting = false
	_head_att.add_child(_bubbles)
	_update_body_transform()


func _apply_quality() -> void:
	_beams_on = bool(GameSettings.get_q("light_beams", true))
	if _beam:
		_beam.visible = _beams_on and state != State.SURFACE


func _on_quality_changed(_level: int) -> void:
	_apply_quality()


# =================================================================== frame

func _process(delta: float) -> void:
	SubLights.tick(self)
	if _gone:
		return
	_t += delta
	if state == State.GRABBED:
		_update_grabbed(delta)
		return
	if _alert_delay >= 0.0:
		_alert_delay -= delta
		if _alert_delay < 0.0:
			_start_ascent(_alert_from)
	if ai_enabled:
		match state:
			State.EXPLORE:
				_check_t -= delta
				if _check_t <= 0.0:
					_check_t = 0.2
					_check_shark()
				_do_explore(delta)
			State.ASCEND:
				_do_ascend(delta)
			State.SURFACE:
				_do_surface(delta)
	_update_breath(delta)
	_update_body_transform()
	_animate(delta)


func _get_player() -> Node3D:
	if _player == null or not is_instance_valid(_player):
		_player = Edibles.get_player(get_tree())
	return _player


func _check_shark() -> void:
	var pl := _get_player()
	if pl == null or (pl.has_method("is_dead") and bool(pl.call("is_dead"))):
		return
	var sp := pl.global_position
	var to := sp - global_position
	var d := to.length()
	if d > HEAR_RANGE + 2.0:
		return
	var heard := d < HEAR_RANGE and pl.has_method("is_boosting") and bool(pl.call("is_boosting"))
	var sensed := d < SENSE_RANGE
	var seen := false
	if not heard and not sensed and d < SIGHT_RANGE and d > 0.01:
		var look := _look_dir()
		if look.dot(to / d) > SIGHT_DOT and not _occluded(global_position, sp):
			seen = true
	if heard or sensed or seen:
		_start_ascent(sp)


func _look_dir() -> Vector3:
	var p := 0.3
	return Vector3(-sin(_yaw) * cos(p), -sin(p), -cos(_yaw) * cos(p))


func _occluded(a: Vector3, b: Vector3) -> bool:
	var steps := clampi(int(a.distance_to(b) / 3.0), 2, 8)
	for k in range(1, steps):
		var p := a.lerp(b, float(k) / float(steps))
		if p.y < WorldInfo.get_terrain_height(p.x, p.z) + 0.1 or WorldInfo.get_solid_distance(p) < 0.0:
			return true
	return false


func _start_ascent(from: Vector3) -> void:
	if state != State.EXPLORE:
		return
	state = State.ASCEND
	_alert_delay = -1.0
	var away := global_position - from
	away.y = 0.0
	if away.length() < 0.1:
		away = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
	_flee = away.normalized()
	_bubbles.emitting = true
	_bubbles.amount_ratio = 1.0
	FX.bubbles(global_position + Vector3.UP * 0.4, 1.2)
	Sfx.play(&"bubbles", global_position, 2.0, _rng.randf_range(1.1, 1.3))
	EventBus.diver_alerted.emit(global_position)
	if group != null and is_instance_valid(group) and group.has_method("alert_all"):
		group.call("alert_all", from)


# =================================================================== behaviours

func _slot_target() -> Vector3:
	if group != null and is_instance_valid(group) and group.has_method("get_slot_target"):
		return group.call("get_slot_target", slot)
	var a := _t * 0.08 + float(slot) * 2.1
	var p := home + Vector3(cos(a) * 5.0, sin(_t * 0.3) * 0.5, sin(a) * 5.0)
	return p


func _avoid_solids(pos: Vector3) -> Vector3:
	var sd := WorldInfo.get_solid_distance(pos)
	if sd > 2.5:
		return Vector3.ZERO
	var e := 0.6
	var g := Vector3(
		WorldInfo.get_solid_distance(pos + Vector3(e, 0, 0)) - WorldInfo.get_solid_distance(pos - Vector3(e, 0, 0)),
		WorldInfo.get_solid_distance(pos + Vector3(0, e, 0)) - WorldInfo.get_solid_distance(pos - Vector3(0, e, 0)),
		WorldInfo.get_solid_distance(pos + Vector3(0, 0, e)) - WorldInfo.get_solid_distance(pos - Vector3(0, 0, e)))
	if g.length() < 0.0001:
		return Vector3.UP * (2.5 - sd)
	return g.normalized() * (2.5 - sd) * 1.2


func _do_explore(delta: float) -> void:
	var pos := global_position
	var to := _slot_target() - pos
	var want := to * 0.45
	if want.length() > EXPLORE_SPEED:
		want = want.normalized() * EXPLORE_SPEED
	var floor_y := WorldInfo.get_terrain_height(pos.x, pos.z) + 1.3
	if pos.y < floor_y + 0.4:
		want.y += 0.7
	want += _avoid_solids(pos)
	velocity = velocity.lerp(want, clampf(delta * 0.9, 0.0, 1.0))
	pos += velocity * delta
	pos.y = clampf(pos.y, floor_y, WorldInfo.get_water_height(pos.x, pos.z) - 1.2)
	global_position = pos
	var flat := Vector2(velocity.x, velocity.z)
	if flat.length() > 0.12:
		_yaw = lerp_angle(_yaw, atan2(-velocity.x, -velocity.z), clampf(delta * 1.4, 0.0, 1.0))
	_body_pitch = lerpf(_body_pitch, -PI * 0.5 - 0.14 + clampf(velocity.y * 0.3, -0.25, 0.25), clampf(delta * 1.5, 0.0, 1.0))


func _do_ascend(delta: float) -> void:
	var pos := global_position
	var want := _flee * 1.1 + Vector3.UP * ASCENT_SPEED
	want += _avoid_solids(pos)
	velocity = velocity.lerp(want, clampf(delta * 1.8, 0.0, 1.0))
	pos += velocity * delta
	var floor_y := WorldInfo.get_terrain_height(pos.x, pos.z) + 1.0
	pos.y = maxf(pos.y, floor_y)
	global_position = pos
	_yaw = lerp_angle(_yaw, atan2(-_flee.x, -_flee.z), clampf(delta * 2.0, 0.0, 1.0))
	_body_pitch = lerpf(_body_pitch, -0.5, clampf(delta * 1.6, 0.0, 1.0))
	var wy := WorldInfo.get_water_height(pos.x, pos.z)
	if pos.y > wy - 0.75:
		state = State.SURFACE
		_surface_t = 0.0
		_bubbles.emitting = false
		FX.splash(Vector3(pos.x, wy, pos.z), 0.5)
		Sfx.play(&"splash_small", pos)
		if _beam:
			_beam.visible = false


func _do_surface(delta: float) -> void:
	_surface_t += delta
	var pos := global_position
	var wy := WorldInfo.get_water_height(pos.x, pos.z)
	velocity = velocity.lerp(_flee * 0.35, clampf(delta, 0.0, 1.0))
	velocity.y = 0.0
	pos += velocity * delta
	pos.y = lerpf(pos.y, wy - 0.5 + sin(_t * 1.7) * 0.05, clampf(delta * 4.0, 0.0, 1.0))
	if WorldInfo.is_land(pos.x, pos.z):
		pos -= velocity * delta
	global_position = pos
	_body_pitch = lerpf(_body_pitch, -0.12, clampf(delta * 1.5, 0.0, 1.0))
	if _surface_t > _surface_life:
		var cam := get_viewport().get_camera_3d()
		var far := cam == null or cam.global_position.distance_to(pos) > 25.0
		if far or _surface_t > _surface_life + 12.0:
			_gone = true
			queue_free()


func _update_breath(delta: float) -> void:
	if state == State.EXPLORE:
		_breath_t += delta
		if _breath_t > _breath_period:
			_breath_t = 0.0
		var exhale := _breath_t > _breath_period - 1.2
		var cam := get_viewport().get_camera_3d()
		var near := cam == null or cam.global_position.distance_to(global_position) < 70.0
		_bubbles.emitting = exhale and near
		_bubbles.amount_ratio = 0.45


func _update_grabbed(delta: float) -> void:
	_grab_time += delta
	if not is_instance_valid(_grab_node) or _grab_time > GRAB_TIME:
		FX.blood(global_position, 1.4)
		FX.bubbles(global_position, 1.5)
		_grab_node = null
		_gone = true
		queue_free()
		return
	var b := _grab_node.global_transform.basis.orthonormalized() * Basis(Vector3.UP, PI * 0.5)
	global_transform = Transform3D(b, _grab_node.global_position)
	_body_pitch = -PI * 0.5
	_update_body_transform()
	if fmod(_grab_time, 0.3) < delta:
		FX.blood(global_position, 0.5)
	_animate(delta)


func _update_body_transform() -> void:
	if state != State.GRABBED:
		basis = Basis(Vector3.UP, _yaw)
	_body.rotation = Vector3(_body_pitch, 0.0, 0.0)


# =================================================================== animation

func _animate(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var dist := cam.global_position.distance_to(global_position) if cam else 0.0
	if dist > 120.0:
		return
	var step := delta
	if dist > 55.0:
		_anim_skip = (_anim_skip + 1) % 3
		if _anim_skip != 0:
			return
		step = delta * 3.0
	var tgt: Array[Vector3] = []
	tgt.resize(DB.BONE_NAMES.size())
	for i in tgt.size():
		tgt[i] = Vector3.ZERO
	match state:
		State.EXPLORE:
			_kick += step * (4.5 + velocity.length() * 2.5)
			_pose_swim(tgt, 0.3, 0.0)
			var aim := sin(_t * 0.7 + float(slot)) * 0.1
			tgt[DB.B_UARM_R] = Vector3(PI - 0.6 + aim, 0.0, -0.14)
			tgt[DB.B_FARM_R] = Vector3(0.12, 0.0, 0.0)
			tgt[DB.B_UARM_L] = Vector3(0.35, 0.0, 0.12)
			tgt[DB.B_FARM_L] = Vector3(1.1, 0.0, 0.0)
			tgt[DB.B_HEAD] = Vector3(0.65, sin(_t * 0.4 + float(slot)) * 0.25, 0.0)
		State.ASCEND:
			_kick += step * 11.0
			_pose_swim(tgt, 0.5, 0.0)
			var f := _t * 7.0
			tgt[DB.B_UARM_R] = Vector3(1.5 + sin(f) * 1.1, 0.0, 0.7 + 0.5 * sin(f * 0.76))
			tgt[DB.B_UARM_L] = Vector3(1.5 + sin(f + 2.0) * 1.1, 0.0, -0.7 - 0.5 * sin(f * 0.67))
			tgt[DB.B_FARM_R] = Vector3(0.6 + 0.5 * sin(f * 0.9), 0.0, 0.0)
			tgt[DB.B_FARM_L] = Vector3(0.6 + 0.5 * sin(f * 0.8 + 1.0), 0.0, 0.0)
			tgt[DB.B_HEAD] = Vector3(0.3 + sin(_t * 3.0) * 0.2, sin(_t * 2.3) * 0.6, 0.0)
		State.SURFACE:
			_kick += step * 4.0
			var s := sin(_t * 3.0)
			tgt[DB.B_THIGH_L] = Vector3(0.6 + 0.35 * sin(_kick), 0.0, -0.1)
			tgt[DB.B_THIGH_R] = Vector3(0.6 + 0.35 * sin(_kick + PI), 0.0, 0.1)
			tgt[DB.B_SHIN_L] = Vector3(-0.9 - 0.3 * sin(_kick + 1.0), 0.0, 0.0)
			tgt[DB.B_SHIN_R] = Vector3(-0.9 - 0.3 * sin(_kick + PI + 1.0), 0.0, 0.0)
			tgt[DB.B_FOOT_L] = Vector3(0.5, 0.0, 0.0)
			tgt[DB.B_FOOT_R] = Vector3(0.5, 0.0, 0.0)
			tgt[DB.B_UARM_R] = Vector3(0.4, 0.0, 1.0 + 0.25 * s)
			tgt[DB.B_UARM_L] = Vector3(0.4, 0.0, -1.0 - 0.25 * s)
			tgt[DB.B_FARM_R] = Vector3(0.8 + 0.3 * s, 0.0, 0.0)
			tgt[DB.B_FARM_L] = Vector3(0.8 + 0.3 * s, 0.0, 0.0)
			tgt[DB.B_HEAD] = Vector3(0.0, sin(_t * 0.8) * 0.5, 0.0)
		State.GRABBED:
			_kick += step * 14.0
			_pose_swim(tgt, 0.7, 0.0)
			var g := _t * 13.0
			tgt[DB.B_UARM_R] = Vector3(1.4 + sin(g) * 1.3, 0.0, 0.8 + 0.6 * sin(g * 0.7))
			tgt[DB.B_UARM_L] = Vector3(1.4 + sin(g + 2.5) * 1.3, 0.0, -0.8 - 0.6 * sin(g * 0.8))
			tgt[DB.B_FARM_R] = Vector3(0.8 + 0.6 * sin(g * 1.3), 0.0, 0.0)
			tgt[DB.B_FARM_L] = Vector3(0.8 + 0.6 * sin(g * 1.1), 0.0, 0.0)
			tgt[DB.B_HEAD] = Vector3(0.4 * sin(g * 0.9), 0.6 * sin(g * 0.6), 0.0)
			tgt[DB.B_CHEST] = Vector3(0.3 * sin(g * 0.5), 0.0, 0.25 * sin(g * 0.7))
	_apply_pose(tgt, step)


func _pose_swim(tgt: Array[Vector3], amp: float, bias: float) -> void:
	var k := _kick
	tgt[DB.B_HIPS] = Vector3(0.0, sin(k) * 0.04, 0.0)
	tgt[DB.B_CHEST] = Vector3(0.1, -sin(k) * 0.03, 0.0)
	tgt[DB.B_THIGH_L] = Vector3(0.12 + bias + amp * sin(k), 0.0, -0.04)
	tgt[DB.B_THIGH_R] = Vector3(0.12 + bias + amp * sin(k + PI), 0.0, 0.04)
	tgt[DB.B_SHIN_L] = Vector3(-(0.3 + 0.25 * sin(k - 0.9)), 0.0, 0.0)
	tgt[DB.B_SHIN_R] = Vector3(-(0.3 + 0.25 * sin(k + PI - 0.9)), 0.0, 0.0)
	tgt[DB.B_FOOT_L] = Vector3(0.28 * sin(k - 1.8) - 0.1, 0.0, 0.0)
	tgt[DB.B_FOOT_R] = Vector3(0.28 * sin(k + PI - 1.8) - 0.1, 0.0, 0.0)


func _apply_pose(tgt: Array[Vector3], delta: float) -> void:
	var k := clampf(delta * 9.0, 0.0, 1.0)
	for i in tgt.size():
		var cur: Vector3 = _cur_rot[i]
		var want: Vector3 = tgt[i]
		var blended := cur + (want - cur) * k
		_cur_rot[i] = blended
		_skel.set_bone_pose_rotation(i, Quaternion.from_euler(blended))
