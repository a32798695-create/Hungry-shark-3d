extends "res://ecosystem/creatures/creature_base.gd"
## Rays: &"stingray" rests on the sandy bottom and glides away when disturbed;
## &"manta" glides slowly through open water with big undulating wings.

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const RAY_SHADER := preload("res://ecosystem/creatures/ray.gdshader")

static var _meshes: Dictionary = {}

var variant: StringName = &"stingray"
var _mat: ShaderMaterial
var _rest_timer: float = 0.0
var _resting: bool = true
var _half_span: float = 0.5


func _init() -> void:
	kind = &"ray"
	cruise_speed = 1.6
	flee_speed = 4.2
	flee_radius = 6.5
	turn_rate = 1.1


func _build() -> void:
	var manta := variant == &"manta"
	_half_span = 1.6 if manta else 0.5
	var length := 1.6 if manta else 0.85
	hit_radius = 1.2 if manta else 0.5
	nutrition_scale = 1.6 if manta else 0.8
	cruise_speed = 1.8 if manta else 1.6
	var mi := MeshInstance3D.new()
	mi.mesh = _get_mesh(variant, _half_span, length, manta)
	_mat = ShaderMaterial.new()
	_mat.shader = RAY_SHADER
	_mat.set_shader_parameter("half_span", _half_span)
	_mat.set_shader_parameter("phase", _rng.randf() * TAU)
	if manta:
		_mat.set_shader_parameter("flap_speed", 1.6)
		_mat.set_shader_parameter("flap_amp", 0.55)
		_mat.set_shader_parameter("wave_len", 0.9)
		_mat.set_shader_parameter("pattern", 1)
		_mat.set_shader_parameter("top_color", Color(0.1, 0.12, 0.16))
		_mat.set_shader_parameter("patch_color", Color(0.9, 0.92, 0.95))
		_mat.set_shader_parameter("belly_color", Color(0.93, 0.94, 0.96))
	else:
		_mat.set_shader_parameter("flap_speed", 3.2)
		_mat.set_shader_parameter("flap_amp", 0.12)
		_mat.set_shader_parameter("wave_len", 3.2)
		var tone := _rng.randf_range(0.85, 1.15)
		_mat.set_shader_parameter("top_color", Color(0.5 * tone, 0.42 * tone, 0.3 * tone))
		_mat.set_shader_parameter("spot_color", Color(0.18, 0.13, 0.08))
	mi.material_override = _mat
	mi.visibility_range_end = 180.0 if manta else 110.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if manta else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_resting = not manta
	_rest_timer = _rng.randf_range(4.0, 14.0)


static func _get_mesh(id: StringName, half_span: float, length: float, manta: bool) -> Mesh:
	if _meshes.has(id):
		return _meshes[id]
	var mb := MeshBuilder.new()
	mb.use_uv2 = true
	var cols := 13
	var rows := 11
	var thick := 0.09 if manta else 0.05
	var grid_top: Array = []
	for side in [0, 1]: # 0 top, 1 belly
		mb.part = float(side)
		var start := mb.verts.size()
		var pts: Array = []
		for r in rows:
			var t := float(r) / (rows - 1) # 0 nose → 1 back
			var z := -length * 0.5 + t * length
			# wing outline: widest a bit in front of the middle
			var w := sin(pow(t, 0.8) * PI) * (1.0 - t * 0.25)
			if manta:
				w = pow(sin(pow(t, 0.7) * PI), 0.8)
			var hw := maxf(half_span * w, 0.03)
			for c in cols:
				var u := lerpf(-1.0, 1.0, float(c) / (cols - 1))
				var sweep := (0.35 if manta else 0.12) * length * u * u
				var x := u * hw
				var body := pow(maxf(1.0 - u * u, 0.0), 1.5) * sin(t * PI)
				var y := thick * body * (1.0 if side == 0 else -0.55)
				pts.append(Vector3(x, y, z + sweep))
		for r in rows:
			for c in cols:
				var p: Vector3 = pts[r * cols + c]
				var pl: Vector3 = pts[r * cols + maxi(c - 1, 0)]
				var pr: Vector3 = pts[r * cols + mini(c + 1, cols - 1)]
				var pu: Vector3 = pts[maxi(r - 1, 0) * cols + c]
				var pd: Vector3 = pts[mini(r + 1, rows - 1) * cols + c]
				var n := (pr - pl).cross(pu - pd)
				if (side == 0 and n.y < 0.0) or (side == 1 and n.y > 0.0):
					n = -n
				mb.add_vertex(p, n, Color.WHITE, Vector2(lerpf(-1.0, 1.0, float(c) / (cols - 1)), float(r) / (rows - 1)))
		mb.grid(start, rows, cols)
	# eyes on top of the head
	mb.part = 2.0
	for s in [-1.0, 1.0]:
		var ez := -length * 0.32
		mb.ellipsoid(Transform3D(Basis(), Vector3(s * half_span * (0.18 if manta else 0.14), thick * 0.7, ez)),
			Vector3.ONE * (0.04 if manta else 0.025), Color.WHITE, 4, 6)
	# tail
	mb.part = 3.0
	var tail_len := length * (0.6 if manta else 1.0)
	mb.loft(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, length * 0.45)),
		[[0.0, 0.035, 0.025, Color.WHITE], [tail_len, 0.004, 0.004, Color.WHITE]], 5, false, false)
	if manta:
		# cephalic lobes ("horns") in front of the mouth
		mb.part = 0.0
		for s in [-1.0, 1.0]:
			mb.ellipsoid(Transform3D(Basis(Vector3.UP, s * 0.2), Vector3(s * 0.22, 0.0, -length * 0.55)),
				Vector3(0.05, 0.03, 0.2), Color.WHITE, 4, 8)
	var mesh := mb.commit()
	_meshes[id] = mesh
	return mesh


func _think(delta: float) -> void:
	var p := global_position
	var floor_y := WorldInfo.get_terrain_height(p.x, p.z)
	if variant == &"stingray":
		if _resting:
			_mat.set_shader_parameter("flap_intensity", 0.08)
			_rest_timer -= delta
			velocity = velocity.lerp(Vector3.ZERO, clampf(delta * 2.0, 0.0, 1.0))
			global_position.y = lerpf(p.y, floor_y + 0.07, clampf(delta * 2.0, 0.0, 1.0))
			if _rest_timer <= 0.0 or _threat > 0.2:
				_resting = false
				_target = WorldInfo.random_water_point_near(home, 14.0, _rng, 0.5, 1.0)
				_target.y = WorldInfo.get_terrain_height(_target.x, _target.z) + 0.6
				if _threat > 0.2:
					FX.sand_puff(p, 0.6)
			return
		_mat.set_shader_parameter("flap_intensity", 1.0)
		var desired := (_target - p).normalized() * cruise_speed
		if _threat > 0.0:
			desired = desired.lerp(away_from_player() * flee_speed, _threat)
		steer(desired, delta)
		global_position.y = maxf(global_position.y, floor_y + 0.12)
		if global_position.distance_to(_target) < 1.2 and _threat <= 0.0:
			_resting = true
			_rest_timer = _rng.randf_range(6.0, 16.0)
		clamp_in_water(0.07, 0.3)
	else:
		_retarget -= delta
		if _retarget <= 0.0 or p.distance_to(_target) < 3.0:
			_target = WorldInfo.random_water_point_near(home, 30.0, _rng, 4.0, 2.5)
			_retarget = _rng.randf_range(8.0, 16.0)
		var desired := (_target - p).normalized() * cruise_speed
		if _threat > 0.0:
			desired = desired.lerp(away_from_player() * flee_speed, _threat)
		steer(desired, delta)
		clamp_in_water(2.0, 1.5)
		_mat.set_shader_parameter("flap_intensity", 1.0 + _threat * 0.8)


func _animate(_delta: float) -> void:
	# gentle banking into turns
	var lateral := global_transform.basis.x.dot(velocity)
	rotation.z = lerpf(rotation.z, clampf(-lateral * 0.15, -0.35, 0.35), 0.05)
