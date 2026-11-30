extends Node3D
## Hostile solitary shark with duel AI.
## Groups: "enemy_shark", "damageable" (alive) / "edible" (as a carcass, kind &"shark").
## States: patrol → notice → circle → charge (bite) → retreat; dodge when the player
## lunges at it; flee at low HP; dead → floats belly-up and can be eaten.

const SHARK_VISUAL := "res://player/shark_visual.tscn"
const FishSpecies := preload("res://ecosystem/fish/fish_species.gd")
const HP_SHADER := preload("res://ecosystem/sharks/hp_bar.gdshader")
const SolidAvoid := preload("res://ecosystem/common/solid_avoid.gd")

const SPECIES := {
	&"tiger": {"name": "Тигровая акула", "tint": Color(0.78, 0.72, 0.58), "speed": 1.0, "agility": 0.55, "aggro": 1.0},
	&"hammerhead": {"name": "Акула-молот", "tint": Color(0.7, 0.75, 0.8), "speed": 1.05, "agility": 0.7, "aggro": 0.85},
	&"mako": {"name": "Акула-мако", "tint": Color(0.55, 0.65, 0.95), "speed": 1.3, "agility": 0.8, "aggro": 0.9},
	&"great_white": {"name": "Белая акула", "tint": Color(0.85, 0.85, 0.88), "speed": 0.95, "agility": 0.45, "aggro": 1.2},
}

enum State { PATROL, NOTICE, CIRCLE, CHARGE, RETREAT, DODGE, FLEE, DEAD }

@export var species: StringName = &"tiger"
@export var body_length: float = 4.0

var state: int = State.PATROL
var max_hp: float = 200.0
var hp: float = 200.0
var velocity := Vector3.ZERO
var home := Vector3.ZERO
var far_mode: bool = false

var _rng := RandomNumberGenerator.new()
var _visual: Node3D
var _bar: MeshInstance3D
var _bar_mat: ShaderMaterial
var _label: Label3D
var _bar_timer: float = 0.0
var _player: Node3D
var _player_timer: float = 0.0
var _state_time: float = 0.0
var _target := Vector3.ZERO
var _circle_dir: float = 1.0
var _circle_radius: float = 9.0
var _dodge_cd: float = 0.0
var _bite_cd: float = 0.0
var _dodge_vel := Vector3.ZERO
var _turn: float = 0.0
var _mouth: float = 0.0
var _dead_time: float = 0.0
var _roll: float = 0.0
var _cruise: float = 3.2
var _sprint: float = 11.0
var _agility: float = 0.6
var _aggro: float = 1.0
var _notified_aggro: bool = false
var _frame: int = 0


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"enemy_shark")
	add_to_group(Edibles.GROUP_DAMAGEABLE)
	if home == Vector3.ZERO:
		home = global_position
	var sp: Dictionary = SPECIES.get(species, SPECIES[&"tiger"])
	max_hp = round(55.0 * body_length)
	hp = max_hp
	_cruise = (2.6 + body_length * 0.15) * float(sp["speed"])
	_sprint = (9.0 + body_length * 0.6) * float(sp["speed"])
	_agility = float(sp["agility"])
	_aggro = float(sp["aggro"])
	_circle_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_build_visual(sp)
	_build_bar(String(sp["name"]))
	_pick_patrol_target()


func _build_visual(sp: Dictionary) -> void:
	if ResourceLoader.exists(SHARK_VISUAL):
		var ps := load(SHARK_VISUAL) as PackedScene
		if ps:
			_visual = ps.instantiate() as Node3D
	if _visual:
		_visual.set(&"species", species)
		_visual.set(&"body_length", body_length)
		add_child(_visual)
		if _visual.has_method("set_tint"):
			_visual.call("set_tint", sp["tint"])
	else:
		_visual = _make_placeholder(sp["tint"])
		add_child(_visual)


func _make_placeholder(tint: Color) -> Node3D:
	var spec := {
		"height": 0.095, "width": 0.085, "peak": 0.33, "blunt": 0.35, "tail": 0.3, "fork": 0.75, "dorsal": 0.17,
	}
	var mi := MeshInstance3D.new()
	mi.mesh = FishSpecies._build_fish(spec, body_length)
	var mat := ShaderMaterial.new()
	mat.shader = FishSpecies.FISH_SHADER
	mat.set_shader_parameter("body_length", body_length)
	mat.set_shader_parameter("color_top", Color(0.32, 0.36, 0.42) * tint)
	mat.set_shader_parameter("color_side", Color(0.5, 0.55, 0.6) * tint)
	mat.set_shader_parameter("color_belly", Color(0.92, 0.92, 0.9))
	mat.set_shader_parameter("color_fin", Color(0.3, 0.34, 0.4) * tint)
	mat.set_shader_parameter("color_stripe", Color(0.2, 0.22, 0.25))
	mat.set_shader_parameter("stripe_mode", 1 if species == &"tiger" else 0)
	mat.set_shader_parameter("stripe_count", 6.0)
	mat.set_shader_parameter("stripe_width", 0.12)
	mat.set_shader_parameter("scale_density", 0.0)
	mat.set_shader_parameter("wiggle_speed", 4.0)
	mat.set_shader_parameter("wiggle_amp", 0.06)
	mat.set_shader_parameter("roughness_amount", 0.5)
	mat.set_shader_parameter("metallic_amount", 0.0)
	mi.material_override = mat
	var holder := Node3D.new()
	holder.add_child(mi)
	return holder


func _build_bar(display_name: String) -> void:
	_bar = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.6 + body_length * 0.15, 0.2)
	_bar.mesh = q
	_bar_mat = ShaderMaterial.new()
	_bar_mat.shader = HP_SHADER
	_bar_mat.render_priority = 10
	_bar.material_override = _bar_mat
	_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bar.top_level = true
	_bar.visible = false
	add_child(_bar)
	_label = Label3D.new()
	_label.text = display_name
	_label.font_size = 40
	_label.outline_size = 10
	_label.pixel_size = 0.006
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.render_priority = 11
	_label.outline_render_priority = 10
	_label.modulate = Color(1.0, 0.92, 0.85)
	_label.top_level = true
	_label.visible = false
	add_child(_label)
	_update_bar()


# ------------------------------------------------------------------ damageable contract

func get_hit_radius() -> float:
	return body_length * 0.35


func is_dead() -> bool:
	return state == State.DEAD


func apply_damage(amount: float, source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void:
	if state == State.DEAD:
		return
	hp = maxf(hp - amount, 0.0)
	var hp_pos := hit_position if hit_position != Vector3.ZERO else global_position
	FX.blood(hp_pos, 0.8 + amount / 40.0)
	FX.bubbles(hp_pos, 0.6)
	if _visual and _visual.has_method("flash_damage"):
		_visual.call("flash_damage")
	_bar_timer = 8.0
	_update_bar()
	EventBus.enemy_shark_health_changed.emit(self, hp, max_hp)
	if source is Node3D and source.is_in_group(&"player"):
		_player = source as Node3D
		_announce_aggro()
	if hp <= 0.0:
		_die()
		return
	# knocked back a little, then decide: flee when weak, otherwise retreat and re-engage
	if is_instance_valid(_player):
		var away := global_position - _player.global_position
		velocity += away.normalized() * 4.0
	if hp < max_hp * 0.25:
		_set_state(State.FLEE)
	else:
		_set_state(State.RETREAT)


func _announce_aggro() -> void:
	if not _notified_aggro:
		_notified_aggro = true
		EventBus.enemy_shark_aggro.emit(self)
	_bar_timer = 8.0


func _die() -> void:
	_set_state(State.DEAD)
	remove_from_group(Edibles.GROUP_DAMAGEABLE)
	add_to_group(Edibles.GROUP_EDIBLE)
	EventBus.enemy_shark_killed.emit(self, global_position)
	FX.blood(global_position, 2.5)
	FX.bubbles(global_position, 1.5)
	_bar_timer = 0.0
	_update_bar()


# ------------------------------------------------------------------ edible contract (carcass)

func edible_query(center: Vector3, radius: float) -> Array:
	if state != State.DEAD:
		return []
	if global_position.distance_to(center) <= radius + get_hit_radius():
		return [{"provider": self, "id": 0, "position": global_position,
			"size": float(Edibles.nutrition(&"shark")["size"]), "kind": &"shark"}]
	return []


func edible_consume(_id: int, _eater: Node3D) -> Dictionary:
	if state != State.DEAD or not is_in_group(Edibles.GROUP_EDIBLE):
		return {}
	remove_from_group(Edibles.GROUP_EDIBLE)
	var p := global_position
	FX.blood(p, 3.0)
	FX.bubbles(p, 2.0)
	var res := Edibles.make_result(&"shark", p)
	var k := body_length / 4.0
	res["hp"] = float(res["hp"]) * k
	res["hunger"] = float(res["hunger"]) * k
	res["score"] = int(round(float(res["score"]) * k))
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE * 0.05, 0.25)
	tw.tween_callback(queue_free)
	return res


# ------------------------------------------------------------------ AI

func _set_state(s: int) -> void:
	state = s
	_state_time = 0.0
	match s:
		State.CIRCLE:
			_circle_radius = _rng.randf_range(7.0, 11.0) + body_length * 0.5
			if _rng.randf() < 0.35:
				_circle_dir = -_circle_dir
		State.DODGE:
			_dodge_cd = 3.0 / _agility
		State.PATROL:
			_notified_aggro = false
			_pick_patrol_target()


func _pick_patrol_target() -> void:
	for i in 5:
		_target = WorldInfo.random_water_point_near(home, 40.0, _rng, 3.0, 3.0)
		if SolidAvoid.is_free(_target, 4.0 + body_length * 0.5):
			break


func _process(delta: float) -> void:
	_frame += 1
	if far_mode and _frame % 3 != 0 and state != State.DEAD:
		return
	var dt := minf(delta * (3.0 if far_mode else 1.0), 0.1)
	_state_time += dt
	_dodge_cd -= dt
	_bite_cd -= dt
	_player_timer -= dt
	if _player_timer <= 0.0:
		_player_timer = 0.5
		var p := Edibles.get_player(get_tree())
		if p:
			_player = p
	if state == State.DEAD:
		_process_dead(dt)
		_update_visual(dt)
		_update_bar_transform(dt)
		return
	var desired := _think(dt)
	_move(desired, dt)
	_update_visual(dt)
	_update_bar_transform(dt)


func _player_ok() -> bool:
	if not is_instance_valid(_player):
		return false
	if _player.has_method("is_dead") and _player.is_dead():
		return false
	return true


func _player_in_water() -> bool:
	if _player.has_method("is_underwater"):
		return _player.is_underwater()
	return _player.global_position.y < WorldInfo.WATER_LEVEL


func _think(dt: float) -> Vector3:
	var pos := global_position
	var have_player := _player_ok()
	var pp := _player.global_position if have_player else Vector3.ZERO
	var dist := pos.distance_to(pp) if have_player else INF
	var notice_r := 26.0 * _aggro
	var player_frenzy: bool = have_player and _player.has_method("is_frenzy") and _player.is_frenzy()

	# dodge check: player lunging at us
	if have_player and state != State.DODGE and _dodge_cd <= 0.0 and dist < 8.0:
		var pv: Variant = _player.get(&"velocity")
		if pv is Vector3:
			var pvel := pv as Vector3
			if pvel.length() > 8.0 and pvel.normalized().dot((pos - pp).normalized()) > 0.85:
				if _rng.randf() < _agility:
					var right := global_transform.basis.x
					_dodge_vel = right * (1.0 if _rng.randf() < 0.5 else -1.0) * (_sprint * 1.1) + Vector3(0, _rng.randf_range(-2.0, 2.0), 0)
					_set_state(State.DODGE)
				else:
					_dodge_cd = 1.5

	match state:
		State.PATROL:
			if pos.distance_to(_target) < 4.0 or _state_time > 20.0:
				_pick_patrol_target()
				_state_time = 0.0
			if have_player and dist < notice_r and _player_in_water():
				_set_state(State.NOTICE)
			return (_target - pos).normalized() * _cruise
		State.NOTICE:
			_announce_aggro()
			if _state_time > 1.2:
				_set_state(State.CIRCLE)
			return (pp - pos).normalized() * _cruise * 0.6 if have_player else Vector3.ZERO
		State.CIRCLE:
			if not have_player or dist > notice_r * 2.2:
				_set_state(State.PATROL)
				return velocity
			if player_frenzy:
				_set_state(State.RETREAT)
			var to := pos - pp
			to.y *= 0.3
			var radial := to.normalized()
			var tangent := Vector3.UP.cross(radial) * _circle_dir
			var radius_err := (_circle_radius - to.length())
			var want := tangent * _cruise * 1.6 + radial * radius_err * 1.2
			want.y += (pp.y - pos.y) * 0.4
			if _state_time > _rng.randf_range(2.5, 4.5) and _bite_cd <= 0.0 and _player_in_water():
				_set_state(State.CHARGE)
			return want
		State.CHARGE:
			if not have_player or _state_time > 2.8 or not _player_in_water():
				_set_state(State.CIRCLE)
				return velocity
			var pvv: Variant = _player.get(&"velocity")
			var lead := (pvv as Vector3) * 0.25 if pvv is Vector3 else Vector3.ZERO
			var aim := pp + lead
			var mouth := _mouth_position()
			_mouth = minf(_mouth + dt * 3.0, 1.0) if dist < 9.0 else maxf(_mouth - dt * 2.0, 0.0)
			if mouth.distance_to(pp) < 1.2 + body_length * 0.12 + 0.9 and _bite_cd <= 0.0:
				_bite(mouth)
			return (aim - pos).normalized() * _sprint
		State.RETREAT:
			_mouth = maxf(_mouth - dt * 2.0, 0.0)
			if _state_time > _rng.randf_range(1.6, 2.6):
				_set_state(State.CIRCLE if have_player and not player_frenzy else State.PATROL)
			if not have_player:
				return velocity
			var away := (pos - pp)
			away.y *= 0.3
			return away.normalized() * _sprint * 0.75
		State.DODGE:
			if _state_time > 0.55:
				_set_state(State.CIRCLE)
			return _dodge_vel
		State.FLEE:
			_mouth = 0.0
			if not have_player or dist > 70.0 or _state_time > 12.0:
				home = pos
				_set_state(State.PATROL)
				return velocity
			var away2 := (pos - pp)
			away2.y *= 0.2
			return away2.normalized() * _sprint * 0.8
	return velocity


func _bite(mouth: Vector3) -> void:
	_bite_cd = 1.6
	var dmg := 10.0 + body_length * 4.5
	if _player.has_method("apply_damage"):
		_player.apply_damage(dmg, self, mouth)
	if _player.has_method("apply_knockback"):
		_player.apply_knockback(-global_transform.basis.z * 6.0 + Vector3(0, 1.0, 0))
	if _visual and _visual.has_method("play_bite"):
		_visual.call("play_bite")
	FX.blood(mouth, 1.0)
	FX.bite_burst(mouth, 0.8)
	Sfx.play(&"bite", mouth, 0.0, 0.85)
	_set_state(State.RETREAT)


func _mouth_position() -> Vector3:
	return global_position - global_transform.basis.z * body_length * 0.48


func _move(desired: Vector3, dt: float) -> void:
	var pos := global_position
	# environment avoidance: shore, seabed, surface, world bounds
	var shore_d := WorldInfo.get_shore_distance(pos.x, pos.z)
	if shore_d < 40.0:
		desired.z += (40.0 - shore_d) * 0.4
	var floor_y := WorldInfo.get_terrain_height(pos.x, pos.z)
	if pos.y < floor_y + 1.5:
		desired.y += (floor_y + 1.5 - pos.y) * 3.0
	if pos.y > WorldInfo.WATER_LEVEL - 1.3:
		desired.y -= (pos.y - (WorldInfo.WATER_LEVEL - 1.3)) * 3.0
	if not WorldInfo.is_inside_world(pos, 15.0):
		desired += (home - pos).normalized() * 6.0
	# v1.1: steer around cave rock (look ahead along the velocity)
	var clear := 2.5 + body_length * 0.45
	var sd := WorldInfo.get_solid_distance(pos)
	if sd < clear + 8.0:
		var ahead := pos + velocity * 0.7
		var sa := WorldInfo.get_solid_distance(ahead)
		var probe := pos if sd <= sa else ahead
		var pd := minf(sd, sa)
		if pd < clear:
			var g := SolidAvoid.gradient(probe, pd)
			var dn := desired.dot(g)
			if dn < 0.0:
				desired -= g * dn
			desired += g * (clear - pd) * 3.5
			if state == State.PATROL and not SolidAvoid.is_free(_target, clear):
				_pick_patrol_target()
	var accel := 4.0 if state == State.DODGE else (2.6 if state == State.CHARGE else 1.6)
	var prev_dir := velocity.normalized() if velocity.length_squared() > 0.01 else -global_transform.basis.z
	velocity = velocity.lerp(desired, clampf(dt * accel, 0.0, 1.0))
	velocity.y = clampf(velocity.y, -velocity.length() * 0.5, velocity.length() * 0.5)
	pos += velocity * dt
	pos.y = clampf(pos.y, floor_y + 0.8, WorldInfo.WATER_LEVEL - 0.8)
	var sd2 := WorldInfo.get_solid_distance(pos)
	var hard := 0.6 + body_length * 0.18
	if sd2 < hard:
		var g2 := SolidAvoid.gradient(pos, sd2)
		pos += g2 * (hard - sd2)
		var vn := velocity.dot(g2)
		if vn < 0.0:
			velocity -= g2 * vn
	global_position = WorldInfo.clamp_to_world(pos)
	# orientation: face along velocity except while dodging (side-step)
	var face := velocity if state != State.DODGE else -global_transform.basis.z
	if face.length_squared() > 0.04:
		var dir := face.normalized()
		var new_dir := dir
		var turn_amount := prev_dir.cross(new_dir).y
		_turn = lerpf(_turn, clampf(turn_amount * 25.0, -1.0, 1.0), clampf(dt * 5.0, 0.0, 1.0))
		var want := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.FORWARD, -_turn * 0.4)
		global_transform.basis = global_transform.basis.orthonormalized().slerp(want, clampf(dt * 4.0, 0.0, 1.0))


func _process_dead(dt: float) -> void:
	_dead_time += dt
	_mouth = lerpf(_mouth, 0.35, dt)
	var pos := global_position
	var surface := WorldInfo.get_water_height(pos.x, pos.z) - 0.35
	if _dead_time < 80.0:
		pos.y = lerpf(pos.y, surface, clampf(dt * 0.25, 0.0, 1.0))
	else:
		pos.y -= dt * 1.5
		if _dead_time > 95.0:
			queue_free()
			return
	velocity = velocity.lerp(Vector3.ZERO, clampf(dt, 0.0, 1.0))
	pos += velocity * dt
	global_position = pos
	_roll = lerpf(_roll, PI, clampf(dt * 0.8, 0.0, 1.0))
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.01:
		fwd = Vector3.FORWARD
	global_transform.basis = Basis.looking_at(fwd.normalized(), Vector3.UP) * Basis(Vector3.FORWARD, _roll)


func _update_visual(dt: float) -> void:
	if _visual == null:
		return
	var speed_ratio := velocity.length() / maxf(_cruise, 0.1)
	if state == State.DEAD:
		speed_ratio = 0.0
	if _visual.has_method("set_swim"):
		_visual.call("set_swim", clampf(speed_ratio, 0.0, 2.0))
	if _visual.has_method("set_turn"):
		_visual.call("set_turn", _turn)
	if _visual.has_method("set_mouth_open"):
		_visual.call("set_mouth_open", _mouth)


func _update_bar() -> void:
	if _bar_mat == null:
		return
	var r := hp / maxf(max_hp, 1.0)
	_bar_mat.set_shader_parameter("fill", r)
	var c := Color(0.95, 0.2, 0.15).lerp(Color(1.0, 0.85, 0.2), clampf(r * 2.0, 0.0, 1.0))
	if r > 0.5:
		c = Color(1.0, 0.85, 0.2).lerp(Color(0.3, 0.95, 0.35), (r - 0.5) * 2.0)
	_bar_mat.set_shader_parameter("fill_color", c)


func _update_bar_transform(dt: float) -> void:
	_bar_timer -= dt
	var show := _bar_timer > 0.0 and state != State.DEAD
	_bar.visible = show
	_label.visible = show
	if show:
		var top := global_position + Vector3(0, 1.0 + body_length * 0.22, 0)
		_bar.global_position = top
		_label.global_position = top + Vector3(0, 0.32, 0)
		_bar_mat.set_shader_parameter("alpha", clampf(_bar_timer, 0.0, 1.0))
