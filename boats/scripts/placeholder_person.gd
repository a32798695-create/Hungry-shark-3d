extends Node3D
## Minimal stand-in for res://ecosystem/humans/human.tscn with the same API, used
## only when the ecosystem module's human scene is missing (module 4 fallback).

@export var outfit: StringName = &"beach"
@export var initial_mode: StringName = &"sit"

var mode: StringName = &"sit"
var edible: bool = false
var _eaten: bool = false
var _t: float = 0.0
var _life: float = 0.0
var _arms: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _body: Node3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"human")
	add_to_group(&"edible")
	_build()
	set_mode(initial_mode)


func set_mode(m: StringName) -> void:
	mode = m
	if _body == null:
		return
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	for l in _legs:
		l.rotation = Vector3.ZERO
	for a in _arms:
		a.rotation = Vector3.ZERO
	match m:
		&"sit":
			_body.position = Vector3(0, -0.05, 0.25)
			for l in _legs:
				l.rotation.x = PI * 0.5
		&"sunbathe":
			_body.rotation.x = -PI * 0.5
			_body.position = Vector3(0, 0.12, 0.0)
		&"aim":
			for a in _arms:
				a.rotation.x = PI * 0.5


func set_edible(enabled: bool) -> void:
	edible = enabled


func get_kind() -> StringName:
	return &"police" if outfit == &"police" else &"human"


func edible_query(center: Vector3, radius: float) -> Array:
	if not edible or _eaten:
		return []
	var p := global_position + Vector3(0, 0.4, 0)
	if p.distance_to(center) > radius + 0.5:
		return []
	return [{"provider": self, "id": 0, "position": p, "size": float(Edibles.nutrition(get_kind())["size"]), "kind": get_kind()}]


func edible_consume(_id: int, eater: Node3D) -> Dictionary:
	if _eaten:
		return {}
	_eaten = true
	remove_from_group(&"edible")
	var res := Edibles.make_result(get_kind(), global_position)
	FX.blood(global_position + Vector3.UP * 0.4, 1.0)
	Sfx.play(&"scream", global_position)
	var mouth: Node3D = eater.call("get_mouth_node") if eater and eater.has_method("get_mouth_node") else null
	if mouth:
		reparent(mouth, false)
		position = Vector3(0, -0.4, 0)
		rotation = Vector3(PI * 0.5, 0, 0)
		mode = &"grabbed"
		get_tree().create_timer(1.4).timeout.connect(queue_free)
	else:
		queue_free()
	return res


func _physics_process(delta: float) -> void:
	_t += delta
	if mode == &"overboard" or mode == &"swim":
		_life += delta
		var p := global_position
		var wy := WorldInfo.get_water_height(p.x, p.z)
		var target_y := wy - 1.1
		p.y = lerpf(p.y, target_y, minf(delta * 3.0, 1.0))
		p.z -= 0.6 * delta
		global_position = p
		for i in _arms.size():
			_arms[i].rotation.x = PI * 0.8 + sin(_t * 7.0 + float(i) * PI) * 0.7
		if WorldInfo.is_land(p.x, p.z) or _life > 90.0:
			queue_free()
	elif mode == &"grabbed":
		for i in _arms.size():
			_arms[i].rotation.z = sin(_t * 14.0 + float(i)) * 1.2


func _build() -> void:
	var skin := _mat(Color(0.93, 0.74, 0.6).lerp(Color(0.45, 0.3, 0.2), _rng.randf()))
	var shirt: StandardMaterial3D
	var pants: StandardMaterial3D
	match outfit:
		&"police":
			shirt = _mat(Color(0.1, 0.16, 0.32))
			pants = _mat(Color(0.06, 0.07, 0.1))
		&"sailor":
			shirt = _mat(Color(0.95, 0.95, 0.95))
			pants = _mat(Color(0.12, 0.2, 0.45))
		_:
			shirt = _mat(Color.from_hsv(_rng.randf(), 0.6, 0.9))
			pants = _mat(Color.from_hsv(_rng.randf(), 0.4, 0.6))
	_body = Node3D.new()
	add_child(_body)
	_part(_body, CapsuleMesh.new(), shirt, Vector3(0, 1.15, 0), Vector3(0.36, 0.62, 0.24))
	_part(_body, SphereMesh.new(), skin, Vector3(0, 1.62, 0), Vector3(0.22, 0.26, 0.22))
	if outfit == &"police":
		_part(_body, CylinderMesh.new(), pants, Vector3(0, 1.76, 0), Vector3(0.24, 0.08, 0.24))
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(side * 0.1, 0.85, 0)
		_body.add_child(leg)
		_part(leg, CapsuleMesh.new(), pants, Vector3(0, -0.42, 0), Vector3(0.14, 0.85, 0.14))
		_legs.append(leg)
		var arm := Node3D.new()
		arm.position = Vector3(side * 0.24, 1.42, 0)
		_body.add_child(arm)
		_part(arm, CapsuleMesh.new(), skin, Vector3(0, -0.3, 0), Vector3(0.1, 0.6, 0.1))
		_arms.append(arm)


func _part(parent: Node3D, mesh: PrimitiveMesh, mat: Material, pos: Vector3, size: Vector3) -> void:
	var mi := MeshInstance3D.new()
	if mesh is CapsuleMesh:
		(mesh as CapsuleMesh).radius = 0.5
		(mesh as CapsuleMesh).height = 1.0
	elif mesh is SphereMesh:
		(mesh as SphereMesh).radius = 0.5
		(mesh as SphereMesh).height = 1.0
	elif mesh is CylinderMesh:
		(mesh as CylinderMesh).top_radius = 0.5
		(mesh as CylinderMesh).bottom_radius = 0.5
		(mesh as CylinderMesh).height = 1.0
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	mi.scale = size
	parent.add_child(mi)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	return m
