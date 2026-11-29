extends Node3D
## A flock of seagulls circling / gliding over the water near the shore, with
## flapping wings, occasional dives to the surface and cries. Works without a
## player (main menu). Group "edible": gulls skimming low (y < REACH_HEIGHT) can be
## snatched by a breaching shark (kind &"bird"). Each gull node is in group "bird".

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const REACH_HEIGHT := 2.6

@export var radius: float = 30.0
@export var count: int = 8
@export var min_height: float = 7.0
@export var max_height: float = 16.0
## Respawn eaten gulls after this many seconds (0 = never).
@export var respawn_time: float = 25.0

static var _body_mesh: Mesh
static var _wing_mesh: Mesh
static var _mat: StandardMaterial3D

var _gulls: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _respawn_timer: float = 0.0
var _next_id: int = 1


func _ready() -> void:
	_rng.randomize()
	add_to_group(Edibles.GROUP_EDIBLE)
	_ensure_meshes()
	for i in count:
		_spawn_gull()


static func _ensure_meshes() -> void:
	if _body_mesh:
		return
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.roughness = 0.7
	var white := Color(0.97, 0.97, 0.97)
	var grey := Color(0.62, 0.66, 0.72)
	var b := MeshBuilder.new()
	b.ellipsoid(Transform3D(Basis(), Vector3.ZERO), Vector3(0.09, 0.085, 0.24), white, 6, 10, grey, 0.55)
	b.ellipsoid(Transform3D(Basis(), Vector3(0, 0.06, -0.22)), Vector3(0.06, 0.06, 0.07), white, 6, 8)
	b.cylinder(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.05, -0.27)), 0.08, 0.016, 0.004, Color(0.98, 0.78, 0.1), 5, false)
	for s in [-1.0, 1.0]:
		b.ellipsoid(Transform3D(Basis(), Vector3(s * 0.045, 0.08, -0.25)), Vector3.ONE * 0.012, Color(0.05, 0.05, 0.05), 4, 6)
	b.polygon(Transform3D.IDENTITY, [Vector3(0, 0.02, 0.18), Vector3(-0.07, 0.01, 0.36), Vector3(0.07, 0.01, 0.36)], white, Vector3.UP)
	_body_mesh = b.commit(_mat)
	# right wing along +X (mirrored for the left), grey top with black tip
	var w := MeshBuilder.new()
	var pts := [Vector3(0, 0, -0.08), Vector3(0.32, 0.02, -0.1), Vector3(0.62, 0.0, 0.02), Vector3(0.36, 0, 0.1), Vector3(0, 0, 0.1)]
	w.polygon(Transform3D.IDENTITY, pts, grey, Vector3.UP)
	w.polygon(Transform3D(Basis(), Vector3(0, -0.004, 0)), [Vector3(0.48, 0.0, -0.06), Vector3(0.62, 0.0, 0.02), Vector3(0.5, 0, 0.06)], Color(0.08, 0.08, 0.08), Vector3.UP)
	w.polygon(Transform3D(Basis(), Vector3(0, 0.004, 0)), [Vector3(0.48, 0.0, -0.06), Vector3(0.62, 0.0, 0.02), Vector3(0.5, 0, 0.06)], Color(0.08, 0.08, 0.08), Vector3.UP)
	_wing_mesh = w.commit(_mat)


func _spawn_gull() -> void:
	var node := Node3D.new()
	node.add_to_group(&"bird")
	add_child(node)
	var body := MeshInstance3D.new()
	body.mesh = _body_mesh
	body.visibility_range_end = 220.0
	node.add_child(body)
	var wings: Array[Node3D] = []
	for s in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(s * 0.06, 0.04, -0.03)
		node.add_child(pivot)
		var wm := MeshInstance3D.new()
		wm.mesh = _wing_mesh
		wm.scale = Vector3(s, 1, 1)
		wm.visibility_range_end = 220.0
		pivot.add_child(wm)
		wings.append(pivot)
	var g := {
		"id": _next_id, "node": node, "wings": wings,
		"angle": _rng.randf() * TAU, "radius": _rng.randf_range(radius * 0.4, radius),
		"height": _rng.randf_range(min_height, max_height),
		"speed": _rng.randf_range(0.25, 0.45) * (1.0 if _rng.randf() < 0.7 else -1.0),
		"flap": _rng.randf() * TAU, "flapping": 1.0, "glide_timer": _rng.randf_range(1.0, 4.0),
		"dive": 0.0, "dive_timer": _rng.randf_range(6.0, 20.0), "cry_timer": _rng.randf_range(2.0, 12.0),
		"y": 0.0, "phase": _rng.randf() * TAU,
	}
	_next_id += 1
	g["y"] = g["height"]
	_gulls.append(g)
	_place(g, 0.0)


func _process(delta: float) -> void:
	for g in _gulls:
		_update_gull(g, delta)
	if respawn_time > 0.0 and _gulls.size() < count:
		_respawn_timer += delta
		if _respawn_timer > respawn_time:
			_respawn_timer = 0.0
			_spawn_gull()


func _update_gull(g: Dictionary, delta: float) -> void:
	var spd: float = g["speed"]
	var r: float = g["radius"]
	g["angle"] = float(g["angle"]) + spd * delta * (16.0 / maxf(r, 4.0))
	# dives
	g["dive_timer"] = float(g["dive_timer"]) - delta
	if float(g["dive_timer"]) <= 0.0 and float(g["dive"]) <= 0.0:
		g["dive"] = 1.0
		g["dive_timer"] = _rng.randf_range(10.0, 26.0)
	var target_y: float = g["height"]
	if float(g["dive"]) > 0.0:
		g["dive"] = float(g["dive"]) - delta * 0.18
		var d: float = g["dive"]
		# down fast, skim, climb back
		target_y = lerpf(float(g["height"]), 0.7, clampf(sin(d * PI) * 1.4, 0.0, 1.0))
	var y: float = g["y"]
	var new_y := lerpf(y, target_y, clampf(delta * 1.2, 0.0, 1.0))
	if y > 1.0 and new_y <= 1.0:
		FX.splash(_world_pos(g), 0.25)
	g["y"] = new_y
	# wings: alternate flapping and gliding
	g["glide_timer"] = float(g["glide_timer"]) - delta
	if float(g["glide_timer"]) <= 0.0:
		g["flapping"] = 0.0 if float(g["flapping"]) > 0.5 else 1.0
		g["glide_timer"] = _rng.randf_range(1.0, 3.5) if float(g["flapping"]) > 0.5 else _rng.randf_range(2.0, 5.0)
	var climbing := new_y < target_y - 0.3
	var flapping := float(g["flapping"]) > 0.5 or climbing
	g["flap"] = float(g["flap"]) + delta * (11.0 if flapping else 0.0)
	var wing_angle := sin(float(g["flap"])) * 0.75 if flapping else 0.12 + sin(float(g["phase"]) + Time.get_ticks_msec() * 0.002) * 0.05
	var wings: Array[Node3D] = g["wings"]
	wings[0].rotation.z = -wing_angle
	wings[1].rotation.z = wing_angle
	# cries
	g["cry_timer"] = float(g["cry_timer"]) - delta
	if float(g["cry_timer"]) <= 0.0:
		g["cry_timer"] = _rng.randf_range(5.0, 16.0)
		Sfx.play(&"gull", _world_pos(g), -2.0, _rng.randf_range(0.9, 1.15))
	_place(g, delta)


func _world_pos(g: Dictionary) -> Vector3:
	var a: float = g["angle"]
	var r: float = g["radius"]
	var wobble := sin(a * 3.0 + float(g["phase"])) * 2.0
	return global_position + Vector3(cos(a) * (r + wobble), float(g["y"]), sin(a) * (r + wobble))


func _place(g: Dictionary, _delta: float) -> void:
	var node: Node3D = g["node"]
	var p := _world_pos(g)
	var a: float = g["angle"]
	var spd: float = g["speed"]
	# tangent direction of the circle
	var tangent := Vector3(-sin(a), 0, cos(a)) * signf(spd)
	var bank := -0.35 * signf(spd)
	node.global_position = p
	var b := Basis.looking_at(tangent, Vector3.UP)
	b = b * Basis(Vector3.FORWARD, bank)
	node.global_transform.basis = b


# ------------------------------------------------------------------ edible contract

func edible_query(center: Vector3, query_radius: float) -> Array:
	var out: Array = []
	for g in _gulls:
		if float(g["y"]) > REACH_HEIGHT:
			continue
		var p := _world_pos(g)
		if p.distance_to(center) <= query_radius + 0.3:
			out.append({"provider": self, "id": int(g["id"]), "position": p,
				"size": float(Edibles.nutrition(&"bird")["size"]), "kind": &"bird"})
	return out


func edible_consume(id: int, _eater: Node3D) -> Dictionary:
	for i in _gulls.size():
		var g: Dictionary = _gulls[i]
		if int(g["id"]) == id:
			var p := _world_pos(g)
			(g["node"] as Node3D).queue_free()
			_gulls.remove_at(i)
			FX.blood(p, 0.5)
			Sfx.play(&"gull", p, 2.0, 1.4)
			return Edibles.make_result(&"bird", p)
	return {}
