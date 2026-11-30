extends Node3D
## v1.1 trawl net hanging from a fishing boat's stern gantry: a swaying diamond-mesh
## sack (net.gdshader) with a few dozen struggling fish inside (one MultiMesh).
##   * group "edible": every netted fish is an entry (kind &"fish" / &"small_fish").
##   * group "damageable": a shark bite tears a hole (Sfx net_tear), a share of the
##     fish escapes through it (EventBus.net_torn(position, released)); at 0 HP the
##     net is ripped open and everything left swims away.
## Local frame: origin at the sack centre, mouth up and forward (-Z, towards the
## boat), cod end down and aft. Emits `torn(amount, source)` for the crew.

signal torn(amount: float, source: Node)

const NET_SHADER := preload("res://boats/shaders/net.gdshader")
const FISH_SHADER := preload("res://boats/shaders/netfish.gdshader")
const RINGS := 14
const SEGS := 18

@export var fish_total: int = 30
var max_hp: float = 45.0
var hp: float = 45.0
var mouth := Vector3(0.0, 1.6, -0.9)
var cod_end := Vector3(0.0, -1.5, 1.4)

var _mat: ShaderMaterial
var _fish_mat: ShaderMaterial
var _mm: MultiMeshInstance3D
var _fish: Array = []        # {"pos": Vector3 local, "v": float, "kind": StringName, "state": 0 netted / 1 escaped / 2 eaten, "xf": Transform3D}
var _tears: int = 0
var _rng := RandomNumberGenerator.new()
var _splash_t: float = 1.0
var _dead: bool = false


func _ready() -> void:
	_rng.randomize()
	add_to_group(Edibles.GROUP_EDIBLE)
	add_to_group(Edibles.GROUP_DAMAGEABLE)
	var ph := _rng.randf() * TAU
	_mat = ShaderMaterial.new()
	_mat.shader = NET_SHADER
	_mat.set_shader_parameter(&"phase", ph)
	_fish_mat = ShaderMaterial.new()
	_fish_mat.shader = FISH_SHADER
	_fish_mat.set_shader_parameter(&"phase", ph)
	var mi := MeshInstance3D.new()
	mi.name = "NetMesh"
	mi.mesh = _build_sack()
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 1.0
	add_child(mi)
	_build_fish()


# ------------------------------------------------------------------ geometry

func _spine(v: float) -> Vector3:
	var p := mouth.lerp(cod_end, v)
	p.z -= sin(v * PI) * 0.35
	p.y -= sin(v * PI) * 0.25
	return p


func _radius(v: float) -> Vector2:
	# (half-width, half-height) of the sack ring; bulges where the catch collects
	var r := lerpf(1.2, 0.3, pow(v, 1.3)) + 0.25 * sin(clampf((v - 0.45) / 0.5, 0.0, 1.0) * PI)
	if v > 0.97:
		r *= lerpf(1.0, 0.25, (v - 0.97) / 0.03)
	return Vector2(r, r * (0.75 + 0.25 * v))


func _frame(v: float) -> Basis:
	var t := (_spine(minf(v + 0.02, 1.0)) - _spine(maxf(v - 0.02, 0.0))).normalized()
	var x := Vector3.RIGHT
	var y := t.cross(x).normalized()
	x = y.cross(t).normalized()
	return Basis(x, y, t)


func _build_sack() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in RINGS:
		var v := float(i) / float(RINGS - 1)
		var c := _spine(v)
		var fr := _frame(v)
		var r := _radius(v)
		for j in SEGS + 1:
			var u := float(j) / float(SEGS)
			var a := u * TAU
			var p := c + fr.x * cos(a) * r.x + fr.y * sin(a) * r.y
			st.set_uv(Vector2(u, v))
			st.add_vertex(p)
	var row := SEGS + 1
	for i in RINGS - 1:
		for j in SEGS:
			var a := i * row + j
			var b := a + 1
			var c2 := a + row
			var d := c2 + 1
			st.add_index(a)
			st.add_index(c2)
			st.add_index(b)
			st.add_index(b)
			st.add_index(c2)
			st.add_index(d)
	st.generate_normals()
	return st.commit()


static func _fish_mesh() -> ArrayMesh:
	# unit-length fish facing -Z: spindle body + forked tail
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prof := [[-0.5, 0.0, 0.0], [-0.42, 0.06, 0.08], [-0.2, 0.1, 0.15], [0.05, 0.085, 0.13], [0.3, 0.04, 0.06], [0.38, 0.015, 0.025]]
	var n := 8
	var rings: Array = []
	for p in prof:
		var ring := PackedVector3Array()
		for k in n:
			var a := TAU * float(k) / float(n)
			ring.append(Vector3(cos(a) * float(p[1]), sin(a) * float(p[2]), float(p[0])))
		rings.append(ring)
	for i in rings.size() - 1:
		var r0: PackedVector3Array = rings[i]
		var r1: PackedVector3Array = rings[i + 1]
		for k in n:
			var k1 := (k + 1) % n
			st.add_vertex(r0[k])
			st.add_vertex(r1[k])
			st.add_vertex(r1[k1])
			st.add_vertex(r0[k])
			st.add_vertex(r1[k1])
			st.add_vertex(r0[k1])
	var t0 := Vector3(0, 0, 0.36)
	for s in [-1.0, 1.0]:
		st.add_vertex(t0)
		st.add_vertex(Vector3(0, s * 0.16, 0.55))
		st.add_vertex(Vector3(0, s * 0.05, 0.47))
	st.add_vertex(Vector3(0, 0.1, -0.15))
	st.add_vertex(Vector3(0, 0.2, 0.0))
	st.add_vertex(Vector3(0, 0.09, 0.12))
	st.generate_normals()
	return st.commit()


func _build_fish() -> void:
	var count := clampi(fish_total, 0, 60)
	_mm = MultiMeshInstance3D.new()
	_mm.name = "Catch"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _fish_mesh()
	mm.instance_count = count
	_mm.multimesh = mm
	_mm.material_override = _fish_mat
	_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mm.custom_aabb = AABB(Vector3(-25, -25, -25), Vector3(50, 50, 50))
	add_child(_mm)
	for i in count:
		var v := _rng.randf_range(0.45, 0.95)
		var fr := _frame(v)
		var r := _radius(v)
		var a := _rng.randf() * TAU
		var k := sqrt(_rng.randf()) * 0.6
		var pos := _spine(v) + fr.x * cos(a) * r.x * k + fr.y * sin(a) * r.y * k
		var small := _rng.randf() < 0.45
		var s := _rng.randf_range(0.22, 0.3) if small else _rng.randf_range(0.34, 0.46)
		var b := Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, _rng.randf_range(-0.6, 0.6))
		var xf := Transform3D(b * Basis.from_scale(Vector3.ONE * s), pos)
		mm.set_instance_transform(i, xf)
		mm.set_instance_custom_data(i, Color(v, 0.0, 0.0, _rng.randf()))
		_fish.append({"pos": pos, "v": v, "kind": &"small_fish" if small else &"fish", "state": 0, "xf": xf})


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if _dead:
		return
	_splash_t -= delta
	if _splash_t <= 0.0:
		_splash_t = _rng.randf_range(1.2, 3.0)
		if get_fish_left() > 0:
			var cam := get_viewport().get_camera_3d()
			if cam and cam.global_position.distance_to(global_position) < 45.0:
				var p := global_transform * (mouth + Vector3(_rng.randf_range(-0.8, 0.8), 0.0, _rng.randf_range(0.0, 0.8)))
				FX.splash(p, 0.18)


# ------------------------------------------------------------------ public API

func get_fish_left() -> int:
	var n := 0
	for f in _fish:
		if int(f["state"]) == 0:
			n += 1
	return n


func is_dead() -> bool:
	return _dead


func get_hit_radius() -> float:
	return 2.3


func apply_damage(amount: float, source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void:
	if _dead or amount <= 0.0:
		return
	if hit_position == Vector3.ZERO:
		hit_position = global_position
	hp = maxf(hp - amount, 0.0)
	var local := to_local(hit_position)
	var uv := _closest_uv(local)
	var radius := clampf(0.06 + amount / max_hp * 0.22, 0.06, 0.3)
	_add_tear(uv, radius)
	var left := get_fish_left()
	var share := clampf(amount / max_hp * 1.4, 0.3, 1.0)
	var count := left if hp <= 0.0 else mini(left, maxi(1, ceili(float(left) * share)))
	var released := _release(count, _spine(uv.y))
	Sfx.play(&"net_tear", hit_position)
	FX.bubbles(hit_position, 1.0)
	FX.debris(hit_position, 0.3, Color(0.16, 0.42, 0.36))
	EventBus.net_torn.emit(hit_position, released)
	torn.emit(amount, source)
	if hp <= 0.0:
		_dead = true
		_add_tear(Vector2(fmod(uv.x + 0.5, 1.0), 0.75), 0.32)
		_mat.set_shader_parameter(&"struggle", 0.0)
		remove_from_group(Edibles.GROUP_DAMAGEABLE)
		remove_from_group(Edibles.GROUP_EDIBLE)


## Lets every remaining fish go without a signal (boat sunk / net dropped).
func release_all() -> int:
	return _release(get_fish_left(), cod_end)


func edible_query(center: Vector3, radius: float) -> Array:
	var out: Array = []
	if _dead and get_fish_left() == 0:
		return out
	var xf := global_transform
	if xf.origin.distance_to(center) > radius + 4.0:
		return out
	for i in _fish.size():
		var f: Dictionary = _fish[i]
		if int(f["state"]) != 0:
			continue
		var p: Vector3 = xf * (f["pos"] as Vector3)
		if p.distance_to(center) <= radius:
			var k: StringName = f["kind"]
			out.append({"provider": self, "id": i, "position": p, "size": float(Edibles.nutrition(k)["size"]), "kind": k})
	return out


func edible_consume(id: int, _eater: Node3D) -> Dictionary:
	if id < 0 or id >= _fish.size():
		return {}
	var f: Dictionary = _fish[id]
	if int(f["state"]) != 0:
		return {}
	f["state"] = 2
	var p: Vector3 = global_transform * (f["pos"] as Vector3)
	_mm.multimesh.set_instance_transform(id, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), f["pos"]))
	FX.blood(p, 0.4)
	if get_fish_left() == 0:
		_mat.set_shader_parameter(&"struggle", 0.0)
	return Edibles.make_result(f["kind"], p)


# ------------------------------------------------------------------ internals

func _closest_uv(local: Vector3) -> Vector2:
	var best_v := 0.5
	var best_d := INF
	for i in 11:
		var v := float(i) / 10.0
		var d := _spine(v).distance_squared_to(local)
		if d < best_d:
			best_d = d
			best_v = v
	var fr := _frame(best_v)
	var rel := local - _spine(best_v)
	var a := atan2(rel.dot(fr.y), rel.dot(fr.x))
	return Vector2(fposmod(a / TAU, 1.0), clampf(best_v, 0.1, 0.95))


func _add_tear(uv: Vector2, radius: float) -> void:
	var slot := _tears % 4
	_tears += 1
	_mat.set_shader_parameter(StringName("tear%d" % slot), Vector4(uv.x, uv.y, radius, 0.0))


func _release(count: int, from_local: Vector3) -> int:
	var n := 0
	var now := WorldInfo.time
	var mm := _mm.multimesh
	for i in _fish.size():
		if n >= count:
			break
		var f: Dictionary = _fish[i]
		if int(f["state"]) != 0:
			continue
		f["state"] = 1
		n += 1
		# turn the fish towards the hole and outwards, then the shader swims it away
		var pos: Vector3 = f["pos"]
		var out_dir := (pos - _spine(float(f["v"]))).normalized()
		var dir := ((from_local - pos).normalized() + out_dir * 0.6 + Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(-0.4, 0.1), _rng.randf_range(-0.4, 0.4))).normalized()
		if dir.length() < 0.1:
			dir = Vector3(0, -0.3, 1).normalized()
		var s: float = (f["xf"] as Transform3D).basis.get_scale().x
		var b := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT) * Basis.from_scale(Vector3.ONE * s)
		mm.set_instance_transform(i, Transform3D(b, pos))
		mm.set_instance_custom_data(i, Color(float(f["v"]), now + _rng.randf_range(0.0, 0.35), 0.0, _rng.randf()))
	return n
