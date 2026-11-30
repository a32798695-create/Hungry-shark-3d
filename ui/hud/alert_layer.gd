extends Control
## v1.1 HUD alerts (never blocks touches):
##  * EventBus.shark_photographed → white camera flash + «ВАС СФОТОГРАФИРОВАЛИ!»
##  * EventBus.submarine_alarm    → pulsing red banner «ТРЕВОГА! ПРОЖЕКТОР»
##  * EventBus.cave_entered       → location title with the cave name (fades out on cave_exited)
##  * EventBus.sonic_pulse (player inside the radius) → screen distortion ripple + «УЛЬТРАЗВУК!»
## The ripple rect must sit BELOW the other HUD widgets: the HUD calls attach_ripple(root).

const UITheme = preload("res://ui/ui_theme.gd")
const RIPPLE_SHADER = preload("res://ui/shaders/sonic_ripple.gdshader")

var player: Node3D

var _flash: ColorRect
var _banner: Label
var _banner_t := 0.0
var _banner_pulse := false
var _banner_base := Color.WHITE
var _photo_cd := 0.0
## Seconds since the last submarine_alarm (the sub re-fires every ~2.5 s while in the beam).
var _alarm_quiet := 999.0
var _cave_caption: Label
var _cave_name: Label
var _cave_tween: Tween
var _cave_current := ""
var _ripple: ColorRect
var _ripple_mat: ShaderMaterial
var _ripple_t := -1.0
var _ripple_len := 1.1
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.visible = false
	add_child(_flash)
	_banner = UITheme.label("", 36, Color(1, 1, 1), true, 10)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.modulate.a = 0.0
	add_child(_banner)
	_cave_caption = UITheme.label("ПЕЩЕРА", 18, Color(0.62, 0.86, 1.0), true, 6)
	_cave_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cave_caption.modulate.a = 0.0
	add_child(_cave_caption)
	_cave_name = UITheme.label("", 40, Color(0.9, 0.97, 1.0), true, 10)
	_cave_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cave_name.modulate.a = 0.0
	add_child(_cave_name)
	EventBus.shark_photographed.connect(_on_photographed)
	EventBus.submarine_alarm.connect(_on_sub_alarm)
	EventBus.cave_entered.connect(_on_cave_entered)
	EventBus.cave_exited.connect(_on_cave_exited)
	EventBus.sonic_pulse.connect(_on_sonic_pulse)


## Creates the distortion rect as the FIRST child of `root` (so it only refracts the 3D view).
func attach_ripple(root: Control) -> void:
	if _ripple:
		return
	_ripple = ColorRect.new()
	_ripple.name = "SonicRipple"
	_ripple.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ripple.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ripple_mat = ShaderMaterial.new()
	_ripple_mat.shader = RIPPLE_SHADER
	_ripple.material = _ripple_mat
	_ripple.visible = false
	root.add_child(_ripple)
	root.move_child(_ripple, 0)


func layout(vp: Vector2) -> void:
	_banner.position = Vector2(0.0, vp.y * 0.28 + 92.0)
	_banner.size = Vector2(vp.x, 50.0)
	_banner.pivot_offset = Vector2(vp.x * 0.5, 25.0)
	_cave_caption.position = Vector2(0.0, vp.y - 250.0)
	_cave_caption.size = Vector2(vp.x, 26.0)
	_cave_name.position = Vector2(0.0, vp.y - 226.0)
	_cave_name.size = Vector2(vp.x, 56.0)
	if _ripple_mat:
		_ripple_mat.set_shader_parameter(&"aspect", vp.x / maxf(vp.y, 1.0))


func is_ripple_active() -> bool:
	return _ripple_t >= 0.0


func get_banner_text() -> String:
	return _banner.text if _banner_t > 0.0 else ""


# ------------------------------------------------------------------ events

func show_banner(text: String, color: Color, duration: float, pulse: bool = false) -> void:
	_banner.text = text
	_banner.label_settings = _banner.label_settings.duplicate()
	_banner.label_settings.font_color = color
	_banner_base = color
	_banner_t = duration
	_banner_pulse = pulse
	_banner.scale = Vector2(1.25, 1.25)
	var tw := create_tween()
	tw.tween_property(_banner, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _on_photographed(_pos: Vector3) -> void:
	if _photo_cd > 0.0:
		return
	_photo_cd = 0.8
	_flash.visible = true
	_flash.color = Color(1, 1, 1, 0.92)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void: _flash.visible = false)
	show_banner("ВАС СФОТОГРАФИРОВАЛИ!", Color(1.0, 1.0, 1.0), 2.0)


func _on_sub_alarm(_sub: Node3D, _pos: Vector3) -> void:
	# Show again only after ~6 s without alarms (continuous beam contact re-fires the signal).
	var recent := _alarm_quiet < 6.0
	_alarm_quiet = 0.0
	if recent:
		return
	show_banner("ТРЕВОГА! ПРОЖЕКТОР", Color(1.0, 0.25, 0.2), 2.5, true)


func _on_cave_entered(cave_name: String) -> void:
	_cave_current = cave_name
	_cave_name.text = cave_name.to_upper()
	if _cave_tween:
		_cave_tween.kill()
	_cave_tween = create_tween()
	_cave_tween.set_parallel(true)
	_cave_tween.tween_property(_cave_caption, "modulate:a", 1.0, 0.5)
	_cave_tween.tween_property(_cave_name, "modulate:a", 1.0, 0.6)
	_cave_tween.chain().tween_interval(2.6)
	_cave_tween.chain().tween_property(_cave_caption, "modulate:a", 0.0, 0.8)
	_cave_tween.parallel().tween_property(_cave_name, "modulate:a", 0.0, 0.8)


func _on_cave_exited(cave_name: String) -> void:
	if cave_name != _cave_current or _cave_name.modulate.a <= 0.01:
		return
	if _cave_tween:
		_cave_tween.kill()
	_cave_tween = create_tween()
	_cave_tween.set_parallel(true)
	_cave_tween.tween_property(_cave_caption, "modulate:a", 0.0, 0.4)
	_cave_tween.tween_property(_cave_name, "modulate:a", 0.0, 0.4)


func _on_sonic_pulse(origin: Vector3, radius: float, strength: float) -> void:
	if player == null or not is_instance_valid(player) or strength <= 0.0:
		return
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return
	if player.global_position.distance_to(origin) > radius:
		return
	var c := Vector2(0.5, 0.5)
	var cam := get_viewport().get_camera_3d()
	if cam and not cam.is_position_behind(origin):
		var vp := get_viewport_rect().size
		var sp := cam.unproject_position(origin)
		c = Vector2(clampf(sp.x / maxf(vp.x, 1.0), -0.2, 1.2), clampf(sp.y / maxf(vp.y, 1.0), -0.2, 1.2))
	if _ripple_mat:
		_ripple_mat.set_shader_parameter(&"center", c)
		_ripple_mat.set_shader_parameter(&"strength", clampf(strength, 0.3, 2.0))
	_ripple_t = 0.0
	_ripple_len = 0.9 + 0.4 * clampf(strength, 0.0, 1.5)
	show_banner("УЛЬТРАЗВУК!", Color(0.55, 0.9, 1.0), 1.4, true)


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if get_tree().paused:
		return
	_t += delta
	_photo_cd = maxf(0.0, _photo_cd - delta)
	_alarm_quiet += delta
	if _banner_t > 0.0:
		_banner_t -= delta
		var a := clampf(_banner_t / 0.35, 0.0, 1.0)
		if _banner_pulse:
			a *= 0.7 + 0.3 * sin(_t * 14.0)
		_banner.modulate.a = a
	elif _banner.modulate.a > 0.0:
		_banner.modulate.a = 0.0
	if _ripple_t >= 0.0 and _ripple:
		_ripple_t += delta
		var k := _ripple_t / _ripple_len
		if k >= 1.0:
			_ripple_t = -1.0
			_ripple.visible = false
		else:
			_ripple.visible = true
			_ripple_mat.set_shader_parameter(&"progress", k)
