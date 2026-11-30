extends Node3D
## Extra hit sphere along the megalodon's 13 m body (head / flank / tail). In group
## "damageable" so the player's bite (Edibles.find_damageables) can hit any part of the
## body; everything is forwarded to the boss (which ignores duplicate hits per frame).

var boss: Node3D
var radius: float = 1.5


func _ready() -> void:
	add_to_group(Edibles.GROUP_DAMAGEABLE)


func apply_damage(amount: float, source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void:
	if boss and is_instance_valid(boss):
		boss.call("apply_damage", amount, source, hit_position if hit_position != Vector3.ZERO else global_position)


func get_hit_radius() -> float:
	return radius


func is_dead() -> bool:
	return boss == null or not is_instance_valid(boss) or bool(boss.call("is_dead"))
