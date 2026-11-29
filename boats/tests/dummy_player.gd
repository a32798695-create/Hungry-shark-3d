extends CharacterBody3D
## Scripted stand-in for the player shark (implements the player API from
## docs/ARCHITECTURE.md) used by module-4 tests.

var max_hp := 300.0
var hp := 300.0
var frenzy := false
## When set, the dummy flies along this velocity (scripted by the test).
var scripted_velocity := Vector3.ZERO
var use_gravity := false
var damage_taken := 0.0
var _mouth: Marker3D


func _ready() -> void:
	add_to_group(&"player")
	collision_layer = 1 << 1
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var caps := CapsuleShape3D.new()
	caps.radius = 0.6
	caps.height = 4.0
	cs.shape = caps
	cs.rotation.x = PI * 0.5
	add_child(cs)
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.6
	cm.height = 4.2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.4, 0.46, 0.52)
	cm.material = mat
	mi.mesh = cm
	mi.rotation.x = PI * 0.5
	add_child(mi)
	var fin := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.9, 0.9, 0.1)
	pm.material = mat
	fin.mesh = pm
	fin.position = Vector3(0, 0.85, 0.2)
	fin.rotation.y = PI * 0.5
	add_child(fin)
	_mouth = Marker3D.new()
	_mouth.position = Vector3(0, 0, -2.1)
	add_child(_mouth)


func _physics_process(delta: float) -> void:
	if use_gravity and is_airborne():
		scripted_velocity.y -= 9.8 * delta
	velocity = scripted_velocity
	global_position += velocity * delta
	if velocity.length() > 0.5:
		look_at(global_position + velocity, Vector3.UP)


func apply_damage(amount: float, _source: Node = null, _hit_position: Vector3 = Vector3.ZERO) -> void:
	if frenzy:
		return
	hp = maxf(hp - amount, 0.0)
	damage_taken += amount


func heal(amount: float) -> void:
	hp = minf(hp + amount, max_hp)


func apply_knockback(impulse: Vector3) -> void:
	scripted_velocity += impulse * 0.3


func is_dead() -> bool:
	return hp <= 0.0


func is_underwater() -> bool:
	return WorldInfo.is_underwater(global_position)


func is_airborne() -> bool:
	return not is_underwater() and not WorldInfo.is_land(global_position.x, global_position.z)


func is_on_land() -> bool:
	return WorldInfo.is_land(global_position.x, global_position.z)


func is_frenzy() -> bool:
	return frenzy


func get_bite_size() -> float:
	return 2.2


func get_bite_damage() -> float:
	return 30.0


func get_body_length() -> float:
	return 4.5


func get_mouth_node() -> Node3D:
	return _mouth


func get_forward() -> Vector3:
	return -global_transform.basis.z
