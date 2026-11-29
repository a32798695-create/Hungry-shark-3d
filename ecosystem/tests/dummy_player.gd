extends Node3D
## Scripted stand-in for the player shark (implements the player API used by the
## ecosystem): moves along a path, can "bite" via the Edibles contract.

const FishSpecies := preload("res://ecosystem/fish/fish_species.gd")

@export var path_mode: StringName = &"static" # static, circle, line, approach
@export var path_center: Vector3 = Vector3.ZERO
@export var path_radius: float = 10.0
@export var speed: float = 4.0
@export var line_target: Vector3 = Vector3.ZERO

var velocity := Vector3.ZERO
var hp: float = 300.0
var max_hp: float = 300.0
var frenzy: bool = false
var damage_taken: float = 0.0
var eaten: Array = []

var _t: float = 0.0
var _mouth: Marker3D


func _ready() -> void:
	add_to_group(&"player")
	_mouth = Marker3D.new()
	_mouth.position = Vector3(0, 0, -2.1)
	add_child(_mouth)
	var mi := MeshInstance3D.new()
	var spec := {"height": 0.1, "width": 0.09, "peak": 0.33, "blunt": 0.35, "tail": 0.3, "fork": 0.75, "dorsal": 0.17}
	mi.mesh = FishSpecies._build_fish(spec, 4.5)
	var mat := ShaderMaterial.new()
	mat.shader = FishSpecies.FISH_SHADER
	mat.set_shader_parameter("body_length", 4.5)
	mat.set_shader_parameter("color_top", Color(0.25, 0.33, 0.42))
	mat.set_shader_parameter("color_side", Color(0.45, 0.52, 0.6))
	mat.set_shader_parameter("color_belly", Color(0.95, 0.95, 0.93))
	mat.set_shader_parameter("color_fin", Color(0.25, 0.3, 0.38))
	mat.set_shader_parameter("scale_density", 0.0)
	mat.set_shader_parameter("metallic_amount", 0.0)
	mi.material_override = mat
	add_child(mi)


func _process(delta: float) -> void:
	_t += delta
	var old := global_position
	match path_mode:
		&"circle":
			var a := _t * speed / maxf(path_radius, 0.1)
			global_position = path_center + Vector3(cos(a) * path_radius, 0, sin(a) * path_radius)
		&"line", &"approach":
			var to := line_target - global_position
			if to.length() > 0.3:
				global_position += to.normalized() * speed * delta
	if delta > 0.0:
		velocity = (global_position - old) / delta
	if velocity.length() > 0.1:
		var flat := velocity
		flat.y = 0.0
		if flat.length() > 0.05:
			look_at(global_position + flat, Vector3.UP)


## Eats the nearest edible within reach through the Edibles contract.
func try_bite(reach: float = 3.0) -> Dictionary:
	var entry := Edibles.nearest(get_tree(), _mouth.global_position, reach, get_bite_size())
	if entry.is_empty():
		return {}
	var res := Edibles.consume(entry, self)
	if not res.is_empty():
		eaten.append(res)
	return res


func apply_damage(amount: float, _source: Node = null, _hit_position: Vector3 = Vector3.ZERO) -> void:
	if frenzy:
		return
	hp -= amount
	damage_taken += amount


func heal(amount: float) -> void:
	hp = minf(hp + amount, max_hp)


func apply_knockback(_impulse: Vector3) -> void:
	pass


func is_dead() -> bool:
	return hp <= 0.0


func is_underwater() -> bool:
	return global_position.y < WorldInfo.get_water_height(global_position.x, global_position.z)


func is_on_land() -> bool:
	var p := global_position
	return WorldInfo.is_land(p.x, p.z) and p.y < WorldInfo.get_terrain_height(p.x, p.z) + 1.0


func is_airborne() -> bool:
	return not is_underwater() and not is_on_land()


func is_frenzy() -> bool:
	return frenzy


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
