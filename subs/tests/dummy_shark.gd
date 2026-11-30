extends CharacterBody3D
## Scripted stand-in for the player shark (player API from docs/ARCHITECTURE.md) used by
## the subs tests. Moves along `scripted_velocity`; bite() mirrors the player's bite flow.

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")

var max_hp: float = 300.0
var hp: float = 300.0
var boosting: bool = false
var frenzy: bool = false
var scripted_velocity: Vector3 = Vector3.ZERO
var damage_taken: float = 0.0
var knockback_total: Vector3 = Vector3.ZERO
var eaten: Array[Dictionary] = []
var _mouth: Marker3D


func _ready() -> void:
	add_to_group(&"player")
	collision_layer = 1 << 1
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 0.5
	cs.shape = sp
	add_child(cs)
	var mb := MeshBuilder.new()
	var grey := Color(0.42, 0.47, 0.53)
	var belly := Color(0.88, 0.88, 0.86)
	mb.ellipsoid(Transform3D(Basis(), Vector3(0, 0, -0.2)), Vector3(0.55, 0.6, 2.1), grey, 10, 14, belly, -0.35)
	mb.polygon(Transform3D.IDENTITY, [Vector3(0, 0.45, -0.4), Vector3(0, 1.35, 0.25), Vector3(0, 0.45, 0.55)], grey, Vector3(1, 0, 0))
	mb.polygon(Transform3D.IDENTITY, [Vector3(0, 0.0, 1.7), Vector3(0, 1.1, 2.6), Vector3(0, 0.15, 2.0), Vector3(0, -0.9, 2.5)], grey, Vector3(1, 0, 0))
	for s in [-1.0, 1.0]:
		mb.polygon(Transform3D.IDENTITY, [Vector3(s * 0.4, -0.25, -0.6), Vector3(s * 1.3, -0.65, 0.1), Vector3(s * 0.45, -0.25, 0.1)], grey, Vector3(0, 1, 0))
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.6
	var mi := MeshInstance3D.new()
	mi.mesh = mb.commit(mat)
	add_child(mi)
	_mouth = Marker3D.new()
	_mouth.position = Vector3(0, -0.1, -2.2)
	add_child(_mouth)


func _physics_process(delta: float) -> void:
	velocity = scripted_velocity
	knockback_total *= 1.0
	global_position += velocity * delta
	if velocity.length() > 0.5:
		look_at(global_position + velocity, Vector3.UP)


## Mirrors player/shark.gd _resolve_bite(): eat the nearest edible or damage the nearest damageable.
func bite() -> Dictionary:
	var m := _mouth.global_position
	var entries := Edibles.query(get_tree(), m, 1.9, get_bite_size())
	if not entries.is_empty():
		var r := Edibles.consume(entries[0], self)
		if not r.is_empty():
			eaten.append(r)
			return r
	var targets := Edibles.find_damageables(get_tree(), m, 2.1, self)
	if not targets.is_empty():
		targets[0].call("apply_damage", get_bite_damage(), self, m)
		return {"damaged": targets[0]}
	return {}


func apply_damage(amount: float, _source: Node = null, _hit_position: Vector3 = Vector3.ZERO) -> void:
	hp = maxf(hp - amount, 0.0)
	damage_taken += amount


func heal(amount: float) -> void:
	hp = minf(hp + amount, max_hp)


func apply_knockback(impulse: Vector3) -> void:
	knockback_total += impulse
	scripted_velocity += impulse * 0.3


func is_dead() -> bool:
	return hp <= 0.0


func is_underwater() -> bool:
	return WorldInfo.is_underwater(global_position)


func is_airborne() -> bool:
	return false


func is_on_land() -> bool:
	return false


func is_frenzy() -> bool:
	return frenzy


func is_boosting() -> bool:
	return boosting


func get_bite_size() -> float:
	return 2.2


func get_bite_damage() -> float:
	return 45.0


func get_body_length() -> float:
	return 4.5


func get_mouth_node() -> Node3D:
	return _mouth


func get_forward() -> Vector3:
	return -global_transform.basis.z
