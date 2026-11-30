extends Node3D
## Sky, sun, WorldEnvironment and the above/below-water atmosphere switch
## (fog mode/colour/density, sun & ambient energy driven by camera depth).
## v1.1: WorldInfo.cave_darkness (camera inside an underwater cave) dims the sun, ambient
## light, fog colour and sun scatter so no daylight reaches the inside of a cave.

const SKY_SHADER := preload("res://world/shaders/sky.gdshader")

const HORIZON := Color(0.66, 0.83, 0.95)
const UNDER_SHALLOW := Color(0.08, 0.6, 0.68)
const UNDER_DEEP := Color(0.004, 0.03, 0.075)
## Fog colour deep inside a cave (very dark blue, keeps silhouettes against the openings).
const UNDER_CAVE := Color(0.002, 0.009, 0.02)
const SUN_ENERGY := 1.2

var environment: Environment
var world_env: WorldEnvironment
var sun: DirectionalLight3D
var sky_material: ShaderMaterial
var view_distance := 300.0
var volumetric_allowed := false
var underwater := false
var depth_factor := 0.0
## Current underwater fog colour (also fed to the water surface for the TIR tint).
var under_color := UNDER_SHALLOW
## Smoothed WorldInfo.cave_darkness as applied this frame.
var cave_darkness := 0.0


func _ready() -> void:
	_build()


func _build() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-47.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = SUN_ENERGY
	sun.light_angular_distance = 0.6
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 80.0
	sun.directional_shadow_fade_start = 0.8
	add_child(sun)

	var cloud_n := FastNoiseLite.new()
	cloud_n.seed = 3
	cloud_n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	cloud_n.frequency = 0.012
	cloud_n.fractal_octaves = 5
	var cloud_tex := NoiseTexture2D.new()
	cloud_tex.width = 512
	cloud_tex.height = 512
	cloud_tex.seamless = true
	cloud_tex.generate_mipmaps = true
	cloud_tex.noise = cloud_n

	sky_material = ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	sky_material.set_shader_parameter("cloud_noise", cloud_tex)
	sky_material.set_shader_parameter("horizon_color", HORIZON)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_sky_contribution = 0.85
	environment.ambient_light_energy = 1.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.95
	environment.tonemap_white = 6.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.55
	environment.glow_strength = 0.9
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.1
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.18
	environment.adjustment_contrast = 1.06
	environment.adjustment_brightness = 1.0
	environment.fog_enabled = true
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = environment
	add_child(world_env)
	volumetric_allowed = _rendering_method() == "forward_plus"
	_apply_above()


func set_view_distance(d: float) -> void:
	view_distance = d
	if not underwater:
		_apply_above()


func _apply_above() -> void:
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = HORIZON
	environment.fog_light_energy = 1.0
	environment.fog_density = 1.0
	environment.fog_depth_begin = view_distance * 0.3
	environment.fog_depth_end = view_distance * 0.97
	environment.fog_depth_curve = 1.6
	environment.fog_sky_affect = 0.0
	environment.fog_sun_scatter = 0.0
	environment.fog_aerial_perspective = 0.0
	environment.volumetric_fog_enabled = false
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_energy = 1.0
	environment.background_energy_multiplier = 1.0
	sun.light_energy = SUN_ENERGY
	sun.visible = true


## Called every frame by the owner with the current camera state.
func update_camera(cam_pos: Vector3, is_under: bool, volumetric_wanted: bool) -> void:
	var depth := maxf(WorldInfo.WATER_LEVEL - cam_pos.y, 0.0)
	depth_factor = clampf(depth / 60.0, 0.0, 1.0)
	if is_under != underwater:
		underwater = is_under
		if not underwater:
			_apply_above()
	if not underwater:
		return
	var f := pow(depth_factor, 0.75)
	cave_darkness = clampf(WorldInfo.cave_darkness, 0.0, 1.0)
	var dk := cave_darkness
	under_color = UNDER_SHALLOW.lerp(UNDER_DEEP, f).lerp(UNDER_CAVE, smoothstep(0.0, 1.0, dk) * 0.92)
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	environment.fog_light_color = under_color
	environment.fog_light_energy = 1.0
	environment.fog_density = lerpf(lerpf(0.028, 0.055, depth_factor), 0.042, dk)
	environment.fog_sky_affect = 1.0
	environment.fog_sun_scatter = lerpf(0.35, 0.05, depth_factor) * (1.0 - dk)
	environment.ambient_light_energy = lerpf(0.9, 0.25, f) * lerpf(1.0, 0.1, dk)
	sun.light_energy = lerpf(1.0, 0.12, f) * (1.0 - dk)
	# Fully inside: skip the sun (and its shadow pass) entirely.
	sun.visible = dk < 0.985
	if volumetric_allowed and volumetric_wanted:
		environment.volumetric_fog_enabled = true
		environment.volumetric_fog_density = lerpf(0.02, 0.05, depth_factor) * (1.0 - dk * 0.7)
		environment.volumetric_fog_albedo = under_color.lightened(0.3 * (1.0 - dk))
		environment.volumetric_fog_length = 64.0
		environment.volumetric_fog_anisotropy = 0.6
	else:
		environment.volumetric_fog_enabled = false


static func _rendering_method() -> String:
	var key := "rendering/renderer/rendering_method"
	if OS.has_feature("mobile") and ProjectSettings.has_setting(key + ".mobile"):
		return str(ProjectSettings.get_setting_with_override(key + ".mobile"))
	return str(ProjectSettings.get_setting_with_override(key))
