extends Node3D
## Base class for solitary edible sea creatures (turtle, ray, jellyfish, crab).
## Subclasses override _build() (create meshes), _think(delta) (movement) and
## _animate(delta). Group: "edible". Faces -Z.

var kind: StringName = &"fish"
var nutrition_scale: float = 1.0
var hit_radius: float = 0.6
var cruise_speed: float = 1.4
var flee_speed: float = 3.5
var flee_radius: float = 7.0
var turn_rate: float = 2.0
var home: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var dead: bool = false
## Set by the manager when far from the player (cheaper updates).
var far_mode: bool = false

var _rng := RandomNumberGenerator.new()
var _target: Vector3 = Vector3.ZERO
var _retarget: float = 0.0
var _player: Node3D
var _player_timer: float = 0.0
var _threat: float = 0.0
var _time: float = 0.0
var _frame: int = 0
var _accum: float = 0.0


func _ready() -> void:
	_rng.randomize()
	add_to_group(Edibles.GROUP_EDIBLE)
	if home == Vector3.ZERO:
		home = global_position
	_time = _rng.randf() * 10.0
	_build()
	_pick_target()


func _process(delta: float) -> void:
	if dead:
		return
	_frame += 1
	_accum += delta
	if far_mode and _frame % 4 != 0:
		return
	var dt := minf(_accum, 0.15)
	_accum = 0.0
	_time += dt
	_player_timer -= dt
	if _player_timer <= 0.0:
		_player_timer = 0.5 + _rng.randf() * 0.2
		_player = Edibles.get_player(get_tree())
	_threat = 0.0
	if is_instance_valid(_player):
		var d := _player.global_position.distance_to(global_position)
		if d < flee_radius:
			_threat = 1.0 - d / flee_radius
	_think(dt)
	_animate(dt)


# ------------------------------------------------------------------ overridables

func _build() -> void:
	pass


func _think(_delta: float) -> void:
	pass


func _animate(_delta: float) -> void:
	pass


func _pick_target() -> void:
	_target = WorldInfo.random_water_point_near(home, 18.0, _rng, 1.5, 1.0)
	_retarget = _rng.randf_range(6.0, 12.0)


# ------------------------------------------------------------------ helpers

## Steers velocity toward `desired` (a velocity) and orients the node along it.
func steer(desired: Vector3, delta: float, keep_level: bool = true) -> void:
	velocity = velocity.lerp(desired, clampf(delta * turn_rate, 0.0, 1.0))
	global_position += velocity * delta
	var flat := velocity
	if keep_level:
		flat.y *= 0.35
	if flat.length_squared() > 0.0004:
		var want := Basis.looking_at(flat.normalized(), Vector3.UP)
		var cur := global_transform.basis.orthonormalized()
		global_transform.basis = cur.slerp(want, clampf(delta * turn_rate * 1.5, 0.0, 1.0))


## Keeps a water creature between the seabed (+floor_gap) and the surface (-surface_gap).
func clamp_in_water(floor_gap: float = 0.6, surface_gap: float = 0.4) -> void:
	var p := global_position
	var floor_y := WorldInfo.get_terrain_height(p.x, p.z) + floor_gap
	var top := WorldInfo.WATER_LEVEL - surface_gap
	if floor_y > top:
		# stranded in too-shallow water → push out to sea
		p.z += 0.05
		p.y = top
	else:
		p.y = clampf(p.y, floor_y, top)
	global_position = WorldInfo.clamp_to_world(p)


func away_from_player() -> Vector3:
	if not is_instance_valid(_player):
		return Vector3.ZERO
	var a := global_position - _player.global_position
	a.y *= 0.4
	return a.normalized() if a.length_squared() > 0.0001 else Vector3.BACK


static func make_vc_material(roughness: float = 0.6, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = roughness
	m.metallic = metallic
	return m


# ------------------------------------------------------------------ edible contract

func edible_query(center: Vector3, radius: float) -> Array:
	if dead:
		return []
	if global_position.distance_to(center) <= radius + hit_radius * 0.5:
		return [{"provider": self, "id": 0, "position": global_position,
			"size": float(Edibles.nutrition(kind)["size"]), "kind": kind}]
	return []


func edible_consume(_id: int, eater: Node3D) -> Dictionary:
	if dead:
		return {}
	dead = true
	remove_from_group(Edibles.GROUP_EDIBLE)
	var p := global_position
	FX.blood(p, clampf(hit_radius * 1.5, 0.5, 1.6))
	FX.bubbles(p, 0.8)
	var res := Edibles.make_result(kind, p)
	res["hp"] = float(res["hp"]) * nutrition_scale
	res["hunger"] = float(res["hunger"]) * nutrition_scale
	res["score"] = int(round(float(res["score"]) * nutrition_scale))
	_on_eaten(eater)
	return res


func _on_eaten(_eater: Node3D) -> void:
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE * 0.05, 0.15)
	tw.tween_callback(queue_free)
