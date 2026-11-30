extends Node
## Persistent user settings and graphics quality presets (autoload "GameSettings").
##
## Graphics presets are *data only* here. The world module's GraphicsApplier
## (res://world/graphics/graphics_applier.gd) reads them and applies them to the
## environment / lights / viewport, and re-applies on EventBus.quality_changed.
## Other modules read individual values, e.g. GameSettings.get_q("particles").

const SAVE_PATH := "user://settings.cfg"

enum Quality { LOW, MEDIUM, HIGH, ULTRA }
const QUALITY_NAMES: PackedStringArray = ["Низкое", "Среднее", "Высокое", "Ультра"]

## Keys (all presets define every key):
##  shadows            bool   directional light shadows
##  shadow_size        int    directional shadow atlas size
##  shadow_distance    float  max shadow distance (m)
##  caustics           bool   animated caustics projected on seabed / underwater surfaces
##  god_rays           bool   underwater light shafts
##  ssr                bool   reflections on water (Environment SSR on Forward+, shader fallback on Mobile)
##  volumetric_fog     bool   volumetric underwater fog (Forward+), dense depth/height fog fallback on Mobile
##  glow               bool   bloom
##  particles          float  multiplier for particle amounts (0..1.5)
##  view_distance      float  camera far plane / fog end (m)
##  detail_density     float  multiplier for decorations (palms, corals, rocks, grass)
##  creature_density   float  multiplier for fish / NPC counts
##  water_quality      int    0..3 water shader tier (waves detail, refraction, foam)
##  msaa               int    0 off, 1 = 2x, 2 = 4x  (Viewport.MSAA_* values)
##  render_scale       float  3D resolution scale (0.5..1.0)
##  terrain_resolution float  terrain grid spacing in metres (smaller = denser)
##  -- v1.1 local lights (submarine searchlights, cave glow, vessel lamps) --
##  local_light_distance float  Light3D distance_fade_begin (m); lights beyond are culled
##  local_light_shadows  bool   shadows on spot / omni lights
##  max_local_lights     int    budget of simultaneously enabled local lights per module
##  light_beams          bool   fake volumetric beam meshes (additive cones) for spotlights
##  cave_detail          float  0..1 cave mesh resolution / decoration density
const PRESETS: Array[Dictionary] = [
	{ # LOW
		"shadows": false, "shadow_size": 1024, "shadow_distance": 40.0,
		"caustics": false, "god_rays": false, "ssr": false, "volumetric_fog": false,
		"glow": false, "particles": 0.35, "view_distance": 150.0,
		"detail_density": 0.35, "creature_density": 0.5, "water_quality": 0,
		"msaa": 0, "render_scale": 0.7, "terrain_resolution": 4.0,
		"local_light_distance": 22.0, "local_light_shadows": false, "max_local_lights": 2,
		"light_beams": false, "cave_detail": 0.4,
	},
	{ # MEDIUM
		"shadows": true, "shadow_size": 1024, "shadow_distance": 60.0,
		"caustics": true, "god_rays": true, "ssr": false, "volumetric_fog": false,
		"glow": true, "particles": 0.65, "view_distance": 240.0,
		"detail_density": 0.6, "creature_density": 0.75, "water_quality": 1,
		"msaa": 0, "render_scale": 0.85, "terrain_resolution": 3.0,
		"local_light_distance": 35.0, "local_light_shadows": false, "max_local_lights": 4,
		"light_beams": true, "cave_detail": 0.6,
	},
	{ # HIGH
		"shadows": true, "shadow_size": 2048, "shadow_distance": 90.0,
		"caustics": true, "god_rays": true, "ssr": true, "volumetric_fog": false,
		"glow": true, "particles": 1.0, "view_distance": 340.0,
		"detail_density": 0.85, "creature_density": 1.0, "water_quality": 2,
		"msaa": 1, "render_scale": 1.0, "terrain_resolution": 2.0,
		"local_light_distance": 55.0, "local_light_shadows": false, "max_local_lights": 8,
		"light_beams": true, "cave_detail": 0.85,
	},
	{ # ULTRA
		"shadows": true, "shadow_size": 4096, "shadow_distance": 130.0,
		"caustics": true, "god_rays": true, "ssr": true, "volumetric_fog": true,
		"glow": true, "particles": 1.5, "view_distance": 480.0,
		"detail_density": 1.0, "creature_density": 1.25, "water_quality": 3,
		"msaa": 2, "render_scale": 1.0, "terrain_resolution": 1.5,
		"local_light_distance": 80.0, "local_light_shadows": true, "max_local_lights": 12,
		"light_beams": true, "cave_detail": 1.0,
	},
]

var quality: int = Quality.MEDIUM
var master_volume: float = 0.9
var music_volume: float = 0.55
var sfx_volume: float = 0.9
## Multiplier applied to virtual-joystick output (0.5 .. 2.0).
var joystick_sensitivity: float = 1.0
var invert_y: bool = false
var vibration: bool = true
var show_fps: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_input_actions()
	quality = Quality.MEDIUM if OS.has_feature("mobile") else Quality.HIGH
	load_settings()


# ------------------------------------------------------------------ quality

func get_preset() -> Dictionary:
	return PRESETS[clampi(quality, 0, PRESETS.size() - 1)]


## Shorthand: GameSettings.get_q("particles")
func get_q(key: String, default: Variant = null) -> Variant:
	return get_preset().get(key, default)


func set_quality(level: int) -> void:
	level = clampi(level, 0, PRESETS.size() - 1)
	if level == quality:
		return
	quality = level
	save_settings()
	EventBus.quality_changed.emit(quality)
	EventBus.settings_changed.emit(&"quality")


# ------------------------------------------------------------------ generic setters

func set_master_volume(v: float) -> void:
	master_volume = clampf(v, 0.0, 1.0)
	_changed(&"master_volume")


func set_music_volume(v: float) -> void:
	music_volume = clampf(v, 0.0, 1.0)
	_changed(&"music_volume")


func set_sfx_volume(v: float) -> void:
	sfx_volume = clampf(v, 0.0, 1.0)
	_changed(&"sfx_volume")


func set_joystick_sensitivity(v: float) -> void:
	joystick_sensitivity = clampf(v, 0.5, 2.0)
	_changed(&"joystick_sensitivity")


func set_invert_y(v: bool) -> void:
	invert_y = v
	_changed(&"invert_y")


func set_vibration(v: bool) -> void:
	vibration = v
	_changed(&"vibration")


func set_show_fps(v: bool) -> void:
	show_fps = v
	_changed(&"show_fps")


## Short haptic pulse on supported devices (respects the vibration setting).
func vibrate(duration_ms: int = 40) -> void:
	if vibration and OS.has_feature("mobile"):
		Input.vibrate_handheld(duration_ms)


func _changed(key: StringName) -> void:
	save_settings()
	EventBus.settings_changed.emit(key)


# ------------------------------------------------------------------ persistence

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "quality", quality)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("controls", "joystick_sensitivity", joystick_sensitivity)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("controls", "vibration", vibration)
	cfg.set_value("misc", "show_fps", show_fps)
	cfg.save(SAVE_PATH)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	quality = clampi(int(cfg.get_value("graphics", "quality", quality)), 0, PRESETS.size() - 1)
	master_volume = float(cfg.get_value("audio", "master", master_volume))
	music_volume = float(cfg.get_value("audio", "music", music_volume))
	sfx_volume = float(cfg.get_value("audio", "sfx", sfx_volume))
	joystick_sensitivity = float(cfg.get_value("controls", "joystick_sensitivity", joystick_sensitivity))
	invert_y = bool(cfg.get_value("controls", "invert_y", invert_y))
	vibration = bool(cfg.get_value("controls", "vibration", vibration))
	show_fps = bool(cfg.get_value("misc", "show_fps", show_fps))


# ------------------------------------------------------------------ input map
## Keyboard / gamepad bindings so the game is fully playable on desktop too.
## Touch controls (virtual joystick + buttons) feed the same actions via
## Input.action_press / Input.parse_input_event or by writing to the player directly.

func _ensure_input_actions() -> void:
	_add_action("move_left", [KEY_A, KEY_LEFT], [], [[JOY_AXIS_LEFT_X, -1.0]])
	_add_action("move_right", [KEY_D, KEY_RIGHT], [], [[JOY_AXIS_LEFT_X, 1.0]])
	_add_action("move_up", [KEY_W, KEY_UP], [], [[JOY_AXIS_LEFT_Y, -1.0]])
	_add_action("move_down", [KEY_S, KEY_DOWN], [], [[JOY_AXIS_LEFT_Y, 1.0]])
	_add_action("bite", [KEY_J, KEY_E, KEY_ENTER], [JOY_BUTTON_X, JOY_BUTTON_B], [])
	_add_action("boost", [KEY_SPACE, KEY_SHIFT, KEY_K], [JOY_BUTTON_A, JOY_BUTTON_RIGHT_SHOULDER], [])
	_add_action("pause", [KEY_ESCAPE, KEY_P], [JOY_BUTTON_START], [])


func _add_action(action: StringName, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.3)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)
	for b in buttons:
		var jb := InputEventJoypadButton.new()
		jb.button_index = b
		InputMap.action_add_event(action, jb)
	for a in axes:
		var jm := InputEventJoypadMotion.new()
		jm.axis = a[0]
		jm.axis_value = a[1]
		InputMap.action_add_event(action, jm)
