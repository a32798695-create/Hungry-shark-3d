extends Control
## Main menu overlay. Everything lives on the LEFT side; the right part of the
## screen stays free for the live 3D beach scene behind it.

const UITheme = preload("res://ui/ui_theme.gd")
const SettingsPanelScene = preload("res://ui/settings_panel.tscn")
const TITLE_SHADER = preload("res://ui/shaders/title.gdshader")
const FADE_SHADER = preload("res://ui/shaders/left_fade.gdshader")

var _fade: ColorRect
var _margin: MarginContainer
var _menu_box: VBoxContainer
var _title_box: Control
var _title_labels: Array[Label] = []
var _buttons: Array[Button] = []
var _settings: Control
var _best: Label
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UITheme.get_theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	get_viewport().size_changed.connect(_layout)
	_layout()
	_animate_in()
	if Sfx.has_method("play_music"):
		Sfx.call("play_music", &"music_menu")


func _build() -> void:
	_fade = ColorRect.new()
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	fm.shader = FADE_SHADER
	_fade.material = fm
	add_child(_fade)

	_margin = MarginContainer.new()
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_margin)
	var root := VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override("separation", 0)
	_margin.add_child(root)

	# --- Title -------------------------------------------------------------
	_title_box = VBoxContainer.new()
	_title_box.add_theme_constant_override("separation", -34)
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_title_box)
	for word in ["APEX", "BITE"]:
		var l := Label.new()
		l.text = word
		var ls := LabelSettings.new()
		ls.font = UITheme.TITLE_FONT
		ls.font_size = 132
		ls.font_color = Color(1, 1, 1)
		ls.outline_size = 18
		ls.outline_color = Color(0.02, 0.06, 0.14)
		ls.shadow_size = 10
		ls.shadow_color = Color(0, 0, 0, 0.55)
		ls.shadow_offset = Vector2(6, 9)
		l.label_settings = ls
		var mat := ShaderMaterial.new()
		mat.shader = TITLE_SHADER
		mat.set_shader_parameter(&"text_size", Vector2(420, 150))
		l.material = mat
		_title_box.add_child(l)
		_title_labels.append(l)
	var tag := UITheme.label("Голод не знает пощады. Океан — твои охотничьи угодья.", 22, Color(0.82, 0.94, 1.0), false, 5)
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag.custom_minimum_size = Vector2(430, 0)
	root.add_child(tag)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 30)
	root.add_child(gap)

	# --- Buttons -----------------------------------------------------------
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 16)
	root.add_child(_menu_box)
	var play := UITheme.button("ИГРАТЬ", "PrimaryButton", Vector2(400, 98))
	play.add_theme_font_size_override("font_size", 46)
	play.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	play.pressed.connect(_on_play)
	_menu_box.add_child(play)
	_buttons.append(play)
	var settings := UITheme.button("НАСТРОЙКИ", "MenuButtonBig", Vector2(400, 78))
	settings.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	settings.pressed.connect(_open_settings)
	_menu_box.add_child(settings)
	_buttons.append(settings)
	if not OS.has_feature("mobile") and not OS.has_feature("web"):
		var quit := UITheme.button("ВЫХОД", "MenuButtonBig", Vector2(400, 66))
		quit.add_theme_font_size_override("font_size", 24)
		quit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		quit.pressed.connect(func() -> void: get_tree().quit())
		_menu_box.add_child(quit)
		_buttons.append(quit)

	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 18)
	_menu_box.add_child(gap2)
	_best = UITheme.label("", 24, Color(1.0, 0.86, 0.45), true, 5)
	_menu_box.add_child(_best)
	_update_best()
	play.grab_focus.call_deferred()

	# --- Settings (also on the left) -----------------------------------------
	_settings = SettingsPanelScene.instantiate()
	_settings.visible = false
	_settings.connect("closed", _close_settings)
	add_child(_settings)


func _update_best() -> void:
	if GameState.best_score > 0:
		_best.text = "РЕКОРД: %s" % _format_int(GameState.best_score)
	else:
		_best.text = ""


static func _format_int(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


func _safe_margins() -> Vector2:
	# Left / right insets for display cutouts, in viewport units.
	var safe := DisplayServer.get_display_safe_area()
	var screen := DisplayServer.screen_get_size()
	var vp := get_viewport_rect().size
	if screen.x <= 0 or safe.size.x <= 0 or not OS.has_feature("mobile"):
		return Vector2.ZERO
	var k := vp.x / float(screen.x)
	return Vector2(safe.position.x * k, (screen.x - safe.end.x) * k)


func _layout() -> void:
	var vp := get_viewport_rect().size
	var safe := _safe_margins()
	var scale_k := clampf(vp.y / 720.0, 0.75, 1.4)
	_fade.position = Vector2.ZERO
	_fade.size = Vector2(clampf(vp.x * 0.56, 560.0, 900.0), vp.y)
	_margin.position = Vector2(56.0 + safe.x, 0.0)
	_margin.size = Vector2(minf(vp.x * 0.48, 620.0), vp.y)
	_margin.add_theme_constant_override("margin_top", int(34 * scale_k))
	_margin.add_theme_constant_override("margin_bottom", int(24 * scale_k))
	_settings.position = Vector2(40.0 + safe.x, 24.0)
	_settings.size = Vector2(minf(640.0, vp.x * 0.5), vp.y - 48.0)


func _animate_in() -> void:
	_margin.modulate.a = 0.0
	var start := _margin.position
	_margin.position = start - Vector2(80, 0)
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_margin, "modulate:a", 1.0, 0.7)
	tw.tween_property(_margin, "position", start, 0.8)


func _process(delta: float) -> void:
	_t += delta
	# Gentle bob / breathing of the title.
	if _title_box:
		var s := 1.0 + sin(_t * 1.6) * 0.012
		_title_box.pivot_offset = Vector2(0, _title_box.size.y * 0.5)
		_title_box.scale = Vector2(s, s)
		_title_box.rotation = sin(_t * 0.9) * 0.008


func _on_play() -> void:
	for b in _buttons:
		b.disabled = true
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_margin, "modulate:a", 0.0, 0.35)
	tw.tween_property(_fade, "modulate:a", 0.0, 0.35)
	tw.chain().tween_callback(GameState.start_game)


func _open_settings() -> void:
	_settings.call("refresh")
	_settings.visible = true
	_settings.modulate.a = 0.0
	create_tween().tween_property(_settings, "modulate:a", 1.0, 0.2)
	_margin.visible = false


func _close_settings() -> void:
	_settings.visible = false
	_margin.visible = true
	if not _buttons.is_empty():
		_buttons[0].grab_focus()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _settings and _settings.visible:
			_close_settings()
		else:
			get_tree().quit()
