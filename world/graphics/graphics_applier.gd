extends Node
## Applies GameSettings' graphics preset to the scene it lives in (world or menu)
## and re-applies on EventBus.quality_changed. Targets are assigned by the owner:
##   atmosphere (environment + sun), water (water_surface.gd), underwater (underwater_fx.gd),
##   decor (Node with set_detail_visibility(density) – optional).

const WorldMaterials := preload("res://world/materials/world_materials.gd")

var atmosphere: Node = null
var water: Node = null
var underwater: Node = null
var decor: Node = null
var preset: Dictionary = {}


func _ready() -> void:
	EventBus.quality_changed.connect(_on_quality_changed)


func _on_quality_changed(_level: int) -> void:
	apply()


func is_forward_plus() -> bool:
	return _rendering_method() == "forward_plus"


func apply() -> void:
	preset = GameSettings.get_preset()
	var vp := get_viewport()
	if vp:
		vp.msaa_3d = int(preset.get("msaa", 0)) as Viewport.MSAA
		var scale := float(preset.get("render_scale", 1.0))
		vp.scaling_3d_scale = scale
		# FSR upscaling is Forward+ only; the Mobile renderer must use bilinear scaling.
		var use_fsr := scale < 0.99 and is_forward_plus()
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if use_fsr else Viewport.SCALING_3D_MODE_BILINEAR
		vp.fsr_sharpness = 0.4
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if int(preset.get("msaa", 0)) == 0 and scale >= 0.99 else Viewport.SCREEN_SPACE_AA_DISABLED
	var shadows := bool(preset.get("shadows", true))
	var shadow_size := int(preset.get("shadow_size", 2048))
	RenderingServer.directional_shadow_atlas_set_size(shadow_size, true)
	if atmosphere:
		var sun: DirectionalLight3D = atmosphere.sun
		sun.shadow_enabled = shadows
		sun.directional_shadow_max_distance = float(preset.get("shadow_distance", 80.0))
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if shadow_size >= 4096 \
			else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		var env: Environment = atmosphere.environment
		env.glow_enabled = bool(preset.get("glow", true))
		# Environment SSR exists on Forward+ only; Mobile uses the water shader fallback.
		env.ssr_enabled = is_forward_plus() and bool(preset.get("ssr", false))
		if env.ssr_enabled:
			env.ssr_max_steps = 48
			env.ssr_fade_in = 0.15
			env.ssr_fade_out = 2.0
		atmosphere.set_view_distance(float(preset.get("view_distance", 300.0)))
	if water and water.has_method("apply_quality"):
		water.apply_quality(int(preset.get("water_quality", 2)), bool(preset.get("ssr", false)))
	WorldMaterials.set_caustics_enabled(bool(preset.get("caustics", true)))
	if underwater:
		underwater.set_god_rays_enabled(bool(preset.get("god_rays", true)))
		underwater.set_particle_scale(float(preset.get("particles", 1.0)))
	if decor and decor.has_method("set_detail_visibility"):
		decor.set_detail_visibility(float(preset.get("detail_density", 1.0)))


func wants_volumetric_fog() -> bool:
	return bool(preset.get("volumetric_fog", false))


static func _rendering_method() -> String:
	var key := "rendering/renderer/rendering_method"
	if OS.has_feature("mobile") and ProjectSettings.has_setting(key + ".mobile"):
		return str(ProjectSettings.get_setting_with_override(key + ".mobile"))
	return str(ProjectSettings.get_setting_with_override(key))
