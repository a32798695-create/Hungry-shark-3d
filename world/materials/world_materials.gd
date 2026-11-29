extends RefCounted
## Shared materials + procedural textures for the world module (static cache).
## Access: const WorldMaterials := preload("res://world/materials/world_materials.gd")
##         WorldMaterials.terrain()  /  WorldMaterials.prop(&"foliage")  …

const TERRAIN_SHADER := preload("res://world/shaders/terrain.gdshader")
const PROP_SHADER := preload("res://world/shaders/prop.gdshader")

static var _caustics: Texture2D
static var _detail: NoiseTexture2D
static var _ripple: NoiseTexture2D
static var _terrain: ShaderMaterial
static var _props: Dictionary = {}
static var _caustics_on: bool = true


## Tileable caustics web (bright lines), generated synchronously from cellular noise.
static func caustics_texture() -> Texture2D:
	if _caustics:
		return _caustics
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	n.cellular_jitter = 1.0
	n.frequency = 0.035
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	n.seed = 91
	var img := n.get_seamless_image(256, 256, false, false, 0.1, true)
	img.convert(Image.FORMAT_L8)
	var data := img.get_data()
	for i in data.size():
		var v := float(data[i]) / 255.0
		var c := 1.0 - smoothstep(0.0, 0.32, v)
		data[i] = int(clampf(pow(c, 1.6), 0.0, 1.0) * 255.0)
	img = Image.create_from_data(256, 256, false, Image.FORMAT_L8, data)
	img.generate_mipmaps()
	_caustics = ImageTexture.create_from_image(img)
	return _caustics


static func detail_noise() -> NoiseTexture2D:
	if _detail:
		return _detail
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.02
	n.fractal_octaves = 4
	n.seed = 7
	_detail = NoiseTexture2D.new()
	_detail.width = 256
	_detail.height = 256
	_detail.seamless = true
	_detail.generate_mipmaps = true
	_detail.noise = n
	return _detail


static func ripple_normal() -> NoiseTexture2D:
	if _ripple:
		return _ripple
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = 0.03
	n.fractal_octaves = 3
	n.domain_warp_enabled = true
	n.domain_warp_amplitude = 18.0
	n.seed = 21
	_ripple = NoiseTexture2D.new()
	_ripple.width = 256
	_ripple.height = 256
	_ripple.seamless = true
	_ripple.as_normal_map = true
	_ripple.bump_strength = 6.0
	_ripple.generate_mipmaps = true
	_ripple.noise = n
	return _ripple


static func terrain() -> ShaderMaterial:
	if _terrain:
		return _terrain
	_terrain = ShaderMaterial.new()
	_terrain.shader = TERRAIN_SHADER
	_terrain.set_shader_parameter("detail_noise", detail_noise())
	_terrain.set_shader_parameter("ripple_normal", ripple_normal())
	_terrain.set_shader_parameter("caustics_tex", caustics_texture())
	_terrain.set_shader_parameter("caustics_strength", 1.0 if _caustics_on else 0.0)
	return _terrain


## Prop material variants:
##  &"solid"   – static props (rocks, umbrellas, wrecks)
##  &"palm"    – palms (wind sway + leaf flutter)
##  &"grass"   – dune grass (fast light sway)
##  &"kelp"    – seaweed / kelp (slow underwater current)
##  &"coral"   – corals (tiny sway)
##  &"glow"    – bioluminescent deep plants (emission where vertex alpha < 1)
##  &"distant" – far scenery (no caustics / depth tint)
static func prop(kind: StringName) -> ShaderMaterial:
	if _props.has(kind):
		return _props[kind]
	var m := ShaderMaterial.new()
	m.shader = PROP_SHADER
	m.set_shader_parameter("caustics_tex", caustics_texture())
	m.set_shader_parameter("caustics_strength", 1.0 if _caustics_on else 0.0)
	match kind:
		&"palm":
			m.set_shader_parameter("sway_amount", 0.35)
			m.set_shader_parameter("sway_speed", 0.9)
			m.set_shader_parameter("flutter_amount", 0.06)
			m.set_shader_parameter("roughness_value", 0.75)
		&"grass":
			m.set_shader_parameter("sway_amount", 0.18)
			m.set_shader_parameter("sway_speed", 1.6)
			m.set_shader_parameter("roughness_value", 0.9)
		&"kelp":
			m.set_shader_parameter("sway_amount", 0.6)
			m.set_shader_parameter("sway_speed", 0.55)
			m.set_shader_parameter("underwater_current", true)
			m.set_shader_parameter("roughness_value", 0.6)
		&"coral":
			m.set_shader_parameter("sway_amount", 0.05)
			m.set_shader_parameter("sway_speed", 0.7)
			m.set_shader_parameter("underwater_current", true)
			m.set_shader_parameter("roughness_value", 0.7)
		&"glow":
			m.set_shader_parameter("sway_amount", 0.15)
			m.set_shader_parameter("sway_speed", 0.4)
			m.set_shader_parameter("underwater_current", true)
			m.set_shader_parameter("emission_energy", 2.6)
			m.set_shader_parameter("roughness_value", 0.5)
		&"distant":
			m.set_shader_parameter("caustics_strength", 0.0)
			m.set_shader_parameter("use_depth_tint", false)
			m.set_shader_parameter("roughness_value", 0.95)
		_:
			m.set_shader_parameter("roughness_value", 0.8)
	_props[kind] = m
	return m


static func set_caustics_enabled(on: bool) -> void:
	_caustics_on = on
	var v := 1.0 if on else 0.0
	if _terrain:
		_terrain.set_shader_parameter("caustics_strength", v)
	for k in _props:
		if k == &"distant":
			continue
		(_props[k] as ShaderMaterial).set_shader_parameter("caustics_strength", v)
