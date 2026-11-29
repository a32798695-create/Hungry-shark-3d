extends MeshInstance3D
## Camera-following ocean surface. One square grid whose vertex spacing grows
## geometrically from the centre (dense near the camera, coarse at the horizon),
## snapped to a world grid so waves never "swim". Shader displaces vertices with
## the shared wave function (res://core/shaders/waves.gdshaderinc).

const WATER_SHADER := preload("res://world/shaders/water.gdshader")
const WATER_LOW_SHADER := preload("res://world/shaders/water_low.gdshader")

## Half size of the grid in metres.
@export var radius := 650.0
@export var snap := 4.0

var quality := -1
var ssr := false
var material_full: ShaderMaterial
var material_low: ShaderMaterial
var _normal_a: NoiseTexture2D
var _normal_b: NoiseTexture2D
var _foam: NoiseTexture2D


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	_make_textures()
	material_full = ShaderMaterial.new()
	material_full.shader = WATER_SHADER
	material_full.set_shader_parameter("normal_a", _normal_a)
	material_full.set_shader_parameter("normal_b", _normal_b)
	material_full.set_shader_parameter("foam_tex", _foam)
	# Drawn first among transparents: it writes depth, so later transparent objects
	# (rays, particles, FX) are depth-tested against it correctly from both sides.
	material_full.render_priority = -10
	material_low = ShaderMaterial.new()
	material_low.render_priority = -10
	material_low.shader = WATER_LOW_SHADER
	material_low.set_shader_parameter("normal_a", _normal_a)
	material_low.set_shader_parameter("foam_tex", _foam)
	apply_quality(int(GameSettings.get_q("water_quality", 2)), bool(GameSettings.get_q("ssr", false)))


func _make_textures() -> void:
	_normal_a = _noise_tex(11, 0.018, true, 7.0, 256)
	_normal_b = _noise_tex(29, 0.035, true, 5.0, 256)
	_foam = _noise_tex(5, 0.045, false, 0.0, 256)
	(_foam.noise as FastNoiseLite).noise_type = FastNoiseLite.TYPE_CELLULAR
	(_foam.noise as FastNoiseLite).cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB


func _noise_tex(seed_v: int, freq: float, normal: bool, bump: float, size: int) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_octaves = 3
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.generate_mipmaps = true
	t.as_normal_map = normal
	if normal:
		t.bump_strength = bump
	t.noise = n
	return t


## water_quality 0..3 → grid density + shader tier.
func apply_quality(q: int, ssr_on: bool) -> void:
	q = clampi(q, 0, 3)
	if q != quality:
		quality = q
		var res: int = [56, 96, 128, 168][q]
		mesh = _build_grid(res, radius)
	ssr = ssr_on
	if q == 0:
		material_override = material_low
	else:
		material_override = material_full
		material_full.set_shader_parameter("quality", q)
		material_full.set_shader_parameter("ssr_enabled", ssr_on)
		material_full.set_shader_parameter("ssr_steps", 16.0 if q < 3 else 28.0)


func set_under_color(c: Color) -> void:
	material_full.set_shader_parameter("under_color", c)
	material_low.set_shader_parameter("under_color", c)


func follow(cam_pos: Vector3) -> void:
	global_position = Vector3(snappedf(cam_pos.x, snap), WorldInfo.WATER_LEVEL, snappedf(cam_pos.z, snap))


static func _warp(u: float, r: float) -> float:
	# u in [-1, 1] → metres. Near-linear centre (≈0.6 m cells at res 128) growing outward.
	var a := absf(u)
	var lin := a * 0.03
	var expo := (exp(a * 5.0) - 1.0) / (exp(5.0) - 1.0)
	return signf(u) * r * (lin + expo * 0.97)


func _build_grid(res: int, r: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var coords := PackedFloat32Array()
	for i in res + 1:
		coords.append(_warp(float(i) / res * 2.0 - 1.0, r))
	for j in res + 1:
		for i in res + 1:
			verts.append(Vector3(coords[i], 0.0, coords[j]))
			norms.append(Vector3.UP)
	var row := res + 1
	for j in res:
		for i in res:
			var a := j * row + i
			idx.append_array([a, a + 1, a + row, a + 1, a + row + 1, a + row])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.custom_aabb = AABB(Vector3(-r, -4.0, -r), Vector3(2.0 * r, 8.0, 2.0 * r))
	return m
