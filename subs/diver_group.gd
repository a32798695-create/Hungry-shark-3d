extends Node3D
## A loose group of 2–3 divers exploring the reef seabed together. The group owns a
## slowly wandering anchor point just above the seabed; each diver follows its own slot
## around it. One diver noticing the shark alerts the others (short random delays).
## Frees itself once every member is gone (eaten / surfaced and despawned).

const Diver := preload("res://subs/diver.gd")

const STRIPES: Array[Color] = [Color(0.05, 0.75, 0.95), Color(1.0, 0.45, 0.05), Color(0.95, 0.15, 0.3),
	Color(0.3, 0.95, 0.35), Color(1.0, 0.85, 0.1), Color(0.7, 0.35, 1.0)]
const FINS: Array[Color] = [Color(1.0, 0.85, 0.1), Color(0.1, 0.55, 1.0), Color(1.0, 0.35, 0.1),
	Color(0.95, 0.95, 0.95), Color(0.2, 0.9, 0.5)]
const TANKS: Array[Color] = [Color(0.86, 0.87, 0.9), Color(0.95, 0.8, 0.15), Color(0.85, 0.2, 0.15),
	Color(0.2, 0.4, 0.8)]
const SLOTS: Array[Vector3] = [Vector3(0, 0, 0), Vector3(1.9, 0.4, 1.6), Vector3(-1.7, -0.2, 2.3)]

@export var diver_count: int = 3
## Divers wander inside this shore-distance band (reef).
@export var band: Vector2 = Vector2(52.0, 160.0)

var anchor: Vector3 = Vector3.ZERO
var heading: float = 0.0
var divers: Array[Node3D] = []
var alerted: bool = false

var _rng := RandomNumberGenerator.new()
var _target: Vector3 = Vector3.ZERO
var _t: float = 0.0
var _spawned: bool = false


## Call before add_child: anchor position (just above the seabed) and member count.
func setup(anchor_pos: Vector3, count: int) -> void:
	anchor = anchor_pos
	diver_count = clampi(count, 1, 3)


func _ready() -> void:
	_rng.randomize()
	top_level = true
	global_position = Vector3.ZERO
	if anchor == Vector3.ZERO:
		anchor = WorldInfo.random_water_point(&"reef", _rng, 3.0, 4.0)
	heading = _rng.randf() * TAU
	_pick_target()
	EventBus.diver_alerted.connect(_on_diver_alerted)
	var c0 := _rng.randi() % STRIPES.size()
	for i in diver_count:
		var d := Diver.new()
		d.group = self
		d.slot = i
		d.stripe_color = STRIPES[(c0 + i * 2) % STRIPES.size()]
		d.fin_color = FINS[_rng.randi() % FINS.size()]
		d.tank_color = TANKS[_rng.randi() % TANKS.size()]
		d.position = get_slot_target(i) + Vector3(_rng.randf_range(-0.5, 0.5), 0.0, _rng.randf_range(-0.5, 0.5))
		d.rotation.y = heading
		add_child(d)
		divers.append(d)
	_spawned = true


func get_slot_target(slot: int) -> Vector3:
	var off: Vector3 = SLOTS[clampi(slot, 0, SLOTS.size() - 1)]
	var wob := Vector3(sin(_t * 0.31 + float(slot) * 1.7), sin(_t * 0.23 + float(slot)) * 0.4, cos(_t * 0.27 + float(slot) * 2.3)) * 0.8
	var p := anchor + Basis(Vector3.UP, heading) * off + wob
	var fl := WorldInfo.get_terrain_height(p.x, p.z) + 1.6
	p.y = maxf(p.y, fl)
	return p


func alert_all(from: Vector3) -> void:
	if alerted:
		return
	alerted = true
	for d in divers:
		if is_instance_valid(d) and d.has_method("alert"):
			d.call("alert", from, _rng.randf_range(0.2, 0.8))


func on_member_eaten(_diver: Node3D, eater_pos: Vector3) -> void:
	alert_all(eater_pos)


func alive_count() -> int:
	var n := 0
	for d in divers:
		if is_instance_valid(d) and not bool(d.call("is_dead")):
			n += 1
	return n


func is_alerted() -> bool:
	return alerted


func _on_diver_alerted(pos: Vector3) -> void:
	if alerted or pos.distance_to(anchor) > 30.0:
		return
	var pl := Edibles.get_player(get_tree())
	alert_all(pl.global_position if pl else pos)


func _process(delta: float) -> void:
	_t += delta
	for i in range(divers.size() - 1, -1, -1):
		if not is_instance_valid(divers[i]):
			divers.remove_at(i)
	if _spawned and divers.is_empty():
		queue_free()
		return
	if alerted:
		return
	var to := _target - anchor
	to.y *= 0.5
	if to.length() < 3.0:
		_pick_target()
		return
	var step := to.normalized() * 0.42 * delta
	var next := anchor + step
	if WorldInfo.get_solid_distance(next) < 4.0:
		_pick_target()
		return
	anchor = next
	heading = lerp_angle(heading, atan2(-to.x, -to.z), clampf(delta * 0.4, 0.0, 1.0))


func _pick_target() -> void:
	for i in 12:
		var a := _rng.randf() * TAU
		var dist := _rng.randf_range(10.0, 24.0)
		var x := anchor.x + cos(a) * dist
		var z := anchor.z + sin(a) * dist
		if not WorldInfo.is_inside_world(Vector3(x, 0, z), 25.0):
			continue
		var d := WorldInfo.get_shore_distance(x, z)
		if d < band.x or d > band.y:
			continue
		var fl := WorldInfo.get_terrain_height(x, z)
		if fl > -7.0:
			continue
		var p := Vector3(x, minf(fl + _rng.randf_range(2.4, 3.6), -3.5), z)
		if not WorldInfo.is_open_water(p, 3.0):
			continue
		_target = p
		return
	_target = anchor + Vector3(_rng.randf_range(-6.0, 6.0), 0.0, _rng.randf_range(-6.0, 6.0))
