extends CanvasLayer
## In-game HUD: touch controls, status bars, score / combo / frenzy, wanted stars,
## depth, warnings, big messages, floating world texts, screen effects, pause menu,
## settings and game-over panel. Runs with PROCESS_MODE_ALWAYS (pause menu works).

const UITheme = preload("res://ui/ui_theme.gd")
const TouchControls = preload("res://ui/hud/touch_controls.gd")
const StatBars = preload("res://ui/hud/stat_bars.gd")
const WantedStars = preload("res://ui/hud/wanted_stars.gd")
const BossHud = preload("res://ui/hud/boss_hud.gd")
const AlertLayer = preload("res://ui/hud/alert_layer.gd")
const SettingsPanelScene = preload("res://ui/settings_panel.tscn")
const SCREEN_FX_SHADER = preload("res://ui/shaders/screen_fx.gdshader")

const KIND_NAMES := {
	&"small_fish": "Рыбы", &"fish": "Рыбы", &"big_fish": "Рыбы", &"deep_fish": "Глубоководные рыбы",
	&"jellyfish": "Медузы", &"crab": "Крабы", &"turtle": "Черепахи", &"ray": "Скаты",
	&"bird": "Птицы", &"human": "Люди", &"police": "Полицейские", &"shark": "Акулы",
	&"diver": "Дайверы", &"rare_fish": "Редкие рыбы", &"giant_jellyfish": "Гигантские медузы",
	&"megalodon": "Мегалодоны",
}
const ZONE_NAMES := {&"beach": "ПЛЯЖ", &"shallows": "МЕЛКОВОДЬЕ", &"reef": "РИФ", &"deep": "ГЛУБИНА"}

var player: Node3D

var _root: Control
var _fx_rect: ColorRect
var _fx_mat: ShaderMaterial
var _float_layer: Control
var _touch: Control
var _bars: Control
var _score_label: Label
var _combo_label: Label
var _frenzy_bar: Control
var _wanted: Control
var _depth_label: Label
var _zone_label: Label
var _pause_btn: Button
var _message: Label
var _warning: Label
var _oxygen_bar: ProgressBar
var _fps_label: Label
var _boss_hud: Control
var _alerts: Control
var _pause_overlay: Control
var _pause_panel: Control
var _settings: Control
var _over_overlay: Control
var _over_score: Label
var _over_details: VBoxContainer
var _over_title: Label
var _over_cause: Label
var _over_best: Label

var _floating: Array = []          # active: {label, pos, t, life}
var _float_pool: Array[Label] = []
var _score_shown := 0.0
var _score_target := 0
var _damage := 0.0
var _heartbeat := 0.0
var _beat_t := 0.0
var _frenzy_fx := 0.0
var _frenzy_ratio := 0.0
var _frenzy_active := false
var _land_fx := 0.0
var _hp_ratio := 1.0
var _death_cause := ""
var _msg_tween: Tween
var _combo_tween: Tween
var _safe := Vector2.ZERO


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_connect_signals()
	get_viewport().size_changed.connect(_layout)
	_layout()
	_apply_settings()
	if Sfx.has_method("play_music"):
		Sfx.call("play_music", &"music_game")
	var p := get_tree().get_first_node_in_group(&"player") as Node3D
	if p:
		_set_player(p)


func on_game_ready(ctx: Dictionary) -> void:
	var p: Variant = ctx.get("player")
	if p is Node3D:
		_set_player(p)


func _set_player(p: Node3D) -> void:
	player = p
	_touch.set("player", p)
	_boss_hud.set("player", p)
	_alerts.set("player", p)


# ================================================================== build

func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UITheme.get_theme()
	add_child(_root)

	_fx_rect = ColorRect.new()
	_fx_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = SCREEN_FX_SHADER
	_fx_rect.material = _fx_mat
	_root.add_child(_fx_rect)

	_float_layer = Control.new()
	_float_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_float_layer)

	_touch = TouchControls.new()
	_touch.name = "TouchControls"
	_root.add_child(_touch)

	_bars = StatBars.new()
	_bars.name = "StatBars"
	_root.add_child(_bars)

	# Score / combo / frenzy (top centre).
	_score_label = UITheme.label("0", 46, Color(1, 1, 1), true, 10)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_score_label)
	_combo_label = UITheme.label("", 26, Color(1.0, 0.86, 0.3), true, 8)
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combo_label.modulate.a = 0.0
	_root.add_child(_combo_label)
	_frenzy_bar = Control.new()
	_frenzy_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frenzy_bar.draw.connect(_draw_frenzy_bar)
	_root.add_child(_frenzy_bar)

	# Top right: wanted stars, depth, pause.
	_wanted = WantedStars.new()
	_root.add_child(_wanted)
	_depth_label = UITheme.label("", 22, Color(0.75, 0.93, 1.0), true, 6)
	_depth_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_depth_label)
	_zone_label = UITheme.label("", 15, Color(0.7, 0.85, 0.95, 0.9), false, 4)
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_zone_label)
	_pause_btn = Button.new()
	_pause_btn.text = "II"
	_pause_btn.custom_minimum_size = Vector2(68, 64)
	_pause_btn.add_theme_font_size_override("font_size", 28)
	_pause_btn.focus_mode = Control.FOCUS_NONE
	_pause_btn.pressed.connect(func() -> void:
		Sfx.play(&"ui_click")
		_set_paused(true))
	_root.add_child(_pause_btn)

	# Centre message + bottom warning.
	_message = UITheme.label("", 64, Color(1, 1, 1), true, 14)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.modulate.a = 0.0
	_root.add_child(_message)
	_warning = UITheme.label("", 30, Color(1.0, 0.6, 0.35), true, 9)
	_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning.visible = false
	_root.add_child(_warning)
	_oxygen_bar = ProgressBar.new()
	_oxygen_bar.show_percentage = false
	_oxygen_bar.max_value = 1.0
	_oxygen_bar.custom_minimum_size = Vector2(320, 14)
	_oxygen_bar.add_theme_stylebox_override("background", UITheme.box(Color(0, 0, 0, 0.5), 7))
	var fill := UITheme.box(Color(0.55, 0.9, 1.0), 7)
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	_oxygen_bar.add_theme_stylebox_override("fill", fill)
	_oxygen_bar.visible = false
	_root.add_child(_oxygen_bar)

	_fps_label = UITheme.label("", 16, Color(0.8, 1.0, 0.8), false, 4)
	_root.add_child(_fps_label)

	# v1.1: boss bar / proximity arrow, alerts (photo flash, searchlight, caves, sonic ripple).
	_boss_hud = BossHud.new()
	_boss_hud.name = "BossHud"
	_root.add_child(_boss_hud)
	_alerts = AlertLayer.new()
	_alerts.name = "Alerts"
	_root.add_child(_alerts)
	_alerts.call("attach_ripple", _root)

	_build_pause()
	_build_game_over()


func _build_pause() -> void:
	_pause_overlay = ColorRect.new()
	(_pause_overlay as ColorRect).color = Color(0.0, 0.03, 0.07, 0.62)
	_pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	_root.add_child(_pause_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	_pause_panel = panel
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	panel.add_child(v)
	var t := UITheme.label("ПАУЗА", 54, Color(1, 1, 1), true, 10)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var resume := UITheme.button("ПРОДОЛЖИТЬ", "PrimaryButton", Vector2(380, 84))
	resume.add_theme_font_size_override("font_size", 34)
	resume.pressed.connect(func() -> void: _set_paused(false))
	v.add_child(resume)
	var settings := UITheme.button("НАСТРОЙКИ", "MenuButtonBig", Vector2(380, 72))
	settings.pressed.connect(_open_settings)
	v.add_child(settings)
	var menu := UITheme.button("В МЕНЮ", "MenuButtonBig", Vector2(380, 72))
	menu.pressed.connect(func() -> void: GameState.go_to_menu())
	v.add_child(menu)

	_settings = SettingsPanelScene.instantiate()
	_settings.visible = false
	_settings.connect("closed", _close_settings)
	_pause_overlay.add_child(_settings)


func _build_game_over() -> void:
	_over_overlay = ColorRect.new()
	(_over_overlay as ColorRect).color = Color(0.05, 0.0, 0.01, 0.7)
	_over_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_over_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_over_overlay.visible = false
	_root.add_child(_over_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_over_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	_over_title = UITheme.label("ИГРА ОКОНЧЕНА", 50, Color(1.0, 0.42, 0.3), true, 10)
	_over_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_over_title)
	_over_cause = UITheme.label("", 22, UITheme.TEXT_DIM)
	_over_cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_over_cause)
	_over_score = UITheme.label("0", 72, Color(1.0, 0.88, 0.4), true, 12)
	_over_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_over_score)
	_over_best = UITheme.label("", 24, Color(1, 1, 1))
	_over_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_over_best)
	_over_details = VBoxContainer.new()
	_over_details.add_theme_constant_override("separation", 2)
	v.add_child(_over_details)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	v.add_child(row)
	var again := UITheme.button("ЕЩЁ РАЗ", "PrimaryButton", Vector2(260, 80))
	again.add_theme_font_size_override("font_size", 32)
	again.pressed.connect(func() -> void: GameState.restart())
	row.add_child(again)
	var menu := UITheme.button("В МЕНЮ", "MenuButtonBig", Vector2(240, 80))
	menu.pressed.connect(func() -> void: GameState.go_to_menu())
	row.add_child(menu)


# ================================================================== layout

func _compute_safe() -> Vector2:
	var safe := DisplayServer.get_display_safe_area()
	var screen := DisplayServer.screen_get_size()
	var vp := _root.get_viewport_rect().size
	if screen.x <= 0 or safe.size.x <= 0 or not OS.has_feature("mobile"):
		return Vector2.ZERO
	var k := vp.x / float(screen.x)
	return Vector2(safe.position.x * k, (screen.x - safe.end.x) * k)


func _layout() -> void:
	var vp := _root.get_viewport_rect().size
	_safe = _compute_safe()
	var l := 18.0 + _safe.x
	var r := 18.0 + _safe.y
	_touch.set("safe_left", _safe.x)
	_touch.set("safe_right", _safe.y)
	_bars.position = Vector2(l, 14)
	_bars.size = Vector2(430, 112)
	_score_label.position = Vector2(vp.x * 0.5 - 200.0, 6)
	_score_label.size = Vector2(400, 60)
	_frenzy_bar.position = Vector2(vp.x * 0.5 - 160.0, 66)
	_frenzy_bar.size = Vector2(320, 26)
	_combo_label.position = Vector2(vp.x * 0.5 - 200.0, 94)
	_combo_label.size = Vector2(400, 40)
	_combo_label.pivot_offset = Vector2(200, 20)
	_pause_btn.position = Vector2(vp.x - r - 68.0, 12)
	_wanted.position = Vector2(vp.x - r - 68.0 - 14.0 - 230.0, 10)
	_wanted.size = Vector2(230, 58)
	_depth_label.position = Vector2(vp.x - r - 300.0, 82)
	_depth_label.size = Vector2(300, 30)
	_zone_label.position = Vector2(vp.x - r - 300.0, 110)
	_zone_label.size = Vector2(300, 22)
	_message.position = Vector2(0, vp.y * 0.28)
	_message.size = Vector2(vp.x, 90)
	_message.pivot_offset = Vector2(vp.x * 0.5, 45)
	_warning.position = Vector2(0, vp.y - 128.0)
	_warning.size = Vector2(vp.x, 44)
	_oxygen_bar.position = Vector2(vp.x * 0.5 - 160.0, vp.y - 80.0)
	_oxygen_bar.size = Vector2(320, 14)
	_fps_label.position = Vector2(l, vp.y - 30.0)
	_settings.position = Vector2(vp.x * 0.5 - 320.0, 24)
	_settings.size = Vector2(640, vp.y - 48.0)
	_fx_mat.set_shader_parameter(&"aspect", vp.x / maxf(vp.y, 1.0))
	_boss_hud.set("safe_left", _safe.x)
	_boss_hud.set("safe_right", _safe.y)
	_boss_hud.call("layout", vp)
	_alerts.call("layout", vp)


# ================================================================== signals

func _connect_signals() -> void:
	EventBus.player_stats_changed.connect(_on_stats)
	EventBus.player_damaged.connect(_on_damaged)
	EventBus.player_died.connect(_on_died)
	EventBus.score_changed.connect(_on_score)
	EventBus.combo_changed.connect(_on_combo)
	EventBus.frenzy_progress.connect(func(r: float) -> void: _frenzy_ratio = r)
	EventBus.frenzy_started.connect(func(_d: float) -> void: _frenzy_active = true)
	EventBus.frenzy_ended.connect(func() -> void: _frenzy_active = false)
	EventBus.show_message.connect(show_message)
	EventBus.floating_text.connect(_on_floating_text)
	EventBus.game_over.connect(_on_game_over)
	EventBus.game_paused.connect(_on_game_paused)
	EventBus.settings_changed.connect(func(_k: StringName) -> void: _apply_settings())


func _apply_settings() -> void:
	_fps_label.visible = GameSettings.show_fps


func _on_stats(hp: float, max_hp: float, hunger: float, max_hunger: float, stamina: float, max_stamina: float) -> void:
	_bars.call("set_stats", hp, max_hp, hunger, max_hunger, stamina, max_stamina)
	if player and is_instance_valid(player) and player.has_method("is_exhausted"):
		_bars.set("exhausted", player.call("is_exhausted"))
	_hp_ratio = hp / maxf(max_hp, 1.0)


func _on_damaged(amount: float, _source: Node, _hp: float, max_hp: float) -> void:
	_damage = clampf(_damage + 0.35 + amount / maxf(max_hp, 1.0) * 4.0, 0.0, 1.0)


func _on_died(cause: String) -> void:
	_death_cause = cause
	_touch.call("reset")
	_touch.visible = false
	show_message("ТЫ ПОГИБЛА", Color(1.0, 0.3, 0.25), 2.4)


func _on_score(score: int) -> void:
	_score_target = score
	var tw := create_tween()
	_score_label.pivot_offset = _score_label.size * 0.5
	tw.tween_property(_score_label, "scale", Vector2(1.12, 1.12), 0.06)
	tw.tween_property(_score_label, "scale", Vector2.ONE, 0.15)


func _on_combo(combo: int, mult: float) -> void:
	if combo < 2:
		var tw0 := create_tween()
		tw0.tween_property(_combo_label, "modulate:a", 0.0, 0.4)
		return
	_combo_label.text = "КОМБО ×%d   ОЧКИ ×%.1f" % [combo, mult]
	_combo_label.modulate.a = 1.0
	if _combo_tween:
		_combo_tween.kill()
	_combo_tween = create_tween()
	_combo_label.scale = Vector2(1.35, 1.35)
	_combo_tween.tween_property(_combo_label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func show_message(text: String, color: Color = Color(1, 1, 1), duration: float = 1.8) -> void:
	_message.text = text
	_message.label_settings = _message.label_settings.duplicate()
	_message.label_settings.font_color = color
	if _msg_tween:
		_msg_tween.kill()
	_message.modulate.a = 0.0
	_message.scale = Vector2(0.6, 0.6)
	_msg_tween = create_tween()
	_msg_tween.set_parallel(true)
	_msg_tween.tween_property(_message, "modulate:a", 1.0, 0.15)
	_msg_tween.tween_property(_message, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_msg_tween.chain().tween_interval(maxf(duration - 0.5, 0.2))
	_msg_tween.chain().tween_property(_message, "modulate:a", 0.0, 0.35)


func _on_floating_text(world_position: Vector3, text: String, color: Color) -> void:
	var l: Label
	if not _float_pool.is_empty():
		l = _float_pool.pop_back()
	elif _floating.size() >= 28:
		var oldest: Dictionary = _floating.pop_front()
		l = oldest["label"]
	else:
		l = UITheme.label("", 30, color, true, 8)
		_float_layer.add_child(l)
	l.text = text
	l.label_settings = l.label_settings.duplicate()
	l.label_settings.font_color = color
	l.modulate.a = 1.0
	l.visible = false
	_floating.append({"label": l, "pos": world_position, "t": 0.0, "life": 1.3})


func _on_game_paused(paused: bool) -> void:
	_pause_overlay.visible = paused and not GameState.is_game_over
	if paused:
		_settings.visible = false
		_pause_panel.visible = true
		_touch.call("reset")


func _set_paused(p: bool) -> void:
	if GameState.is_game_over:
		return
	GameState.set_paused(p)


func _open_settings() -> void:
	_settings.call("refresh")
	_pause_panel.visible = false
	_settings.visible = true


func _close_settings() -> void:
	_settings.visible = false
	_pause_panel.visible = true


func _on_game_over(stats: Dictionary) -> void:
	_touch.visible = false
	if _msg_tween:
		_msg_tween.kill()
	_message.modulate.a = 0.0
	_combo_label.modulate.a = 0.0
	_warning.visible = false
	_oxygen_bar.visible = false
	_pause_overlay.visible = false
	_over_overlay.visible = true
	_over_overlay.modulate.a = 0.0
	create_tween().tween_property(_over_overlay, "modulate:a", 1.0, 0.5)
	_over_cause.text = _death_cause
	var score := int(stats.get("score", 0))
	var best := int(stats.get("best_score", 0))
	var new_best: bool = stats.get("new_best", false)
	_over_best.text = ("НОВЫЙ РЕКОРД!" if new_best else "Рекорд: %s" % _fmt(best))
	if new_best:
		_over_best.label_settings = _over_best.label_settings.duplicate()
		_over_best.label_settings.font_color = Color(1.0, 0.85, 0.3)
	var counter := create_tween()
	counter.tween_method(func(x: float) -> void: _over_score.text = _fmt(int(x)), 0.0, float(score), 1.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for c in _over_details.get_children():
		c.queue_free()
	var t := float(stats.get("time_alive", 0.0))
	_over_details.add_child(_detail_row("Время в океане", "%d:%02d" % [int(t) / 60, int(t) % 60]))
	var grouped := {}
	var kills: Dictionary = stats.get("kills", {})
	for k in kills:
		var name_ru: String = KIND_NAMES.get(k, String(k))
		grouped[name_ru] = int(grouped.get(name_ru, 0)) + int(kills[k])
	var names := grouped.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return int(grouped[a]) > int(grouped[b]))
	for n in names:
		_over_details.add_child(_detail_row("Съедено — " + String(n), str(grouped[n])))
	if names.is_empty():
		_over_details.add_child(_detail_row("Съедено", "0"))


func _detail_row(left: String, right: String) -> Control:
	var h := HBoxContainer.new()
	var a := UITheme.label(left, 21, UITheme.TEXT_DIM)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(a)
	var b := UITheme.label(right, 22, Color(1, 1, 1), true)
	h.add_child(b)
	return h


static func _fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


# ================================================================== per frame

func _process(delta: float) -> void:
	var paused := get_tree().paused
	# Score counter roll-up.
	_score_shown = lerpf(_score_shown, float(_score_target), clampf(delta * 10.0, 0.0, 1.0))
	if absf(_score_shown - _score_target) < 1.0:
		_score_shown = _score_target
	_score_label.text = _fmt(int(round(_score_shown)))
	_frenzy_bar.queue_redraw()
	if _fps_label.visible:
		_fps_label.text = "FPS %d" % Engine.get_frames_per_second()
	if paused:
		return

	_update_player_info(delta)
	_update_floating(delta)
	# Screen effects.
	_damage = maxf(0.0, _damage - delta * 1.8)
	var low := clampf((0.3 - _hp_ratio) / 0.3, 0.0, 1.0) if not _is_player_dead() else 0.0
	if low > 0.0:
		_beat_t -= delta
		if _beat_t <= 0.0:
			_beat_t = lerpf(1.0, 0.55, low)
			_heartbeat = 1.0
			Sfx.play(&"heartbeat", null, lerpf(-10.0, 0.0, low))
	_heartbeat = maxf(0.0, _heartbeat - delta * 3.0)
	var fz := 1.0 if _frenzy_active else 0.0
	_frenzy_fx = lerpf(_frenzy_fx, fz, clampf(delta * 3.0, 0.0, 1.0))
	_fx_mat.set_shader_parameter(&"damage", _damage)
	_fx_mat.set_shader_parameter(&"low_hp", low)
	_fx_mat.set_shader_parameter(&"heartbeat", _heartbeat)
	_fx_mat.set_shader_parameter(&"frenzy", _frenzy_fx)
	_fx_mat.set_shader_parameter(&"land", _land_fx)


func _is_player_dead() -> bool:
	return player != null and is_instance_valid(player) and player.has_method("is_dead") and player.call("is_dead")


func _update_player_info(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		_depth_label.text = ""
		_zone_label.text = ""
		return
	var p := player.global_position
	var depth := maxf(0.0, WorldInfo.get_water_height(p.x, p.z) - p.y)
	var on_land: bool = player.has_method("is_on_land") and player.call("is_on_land")
	var airborne: bool = player.has_method("is_airborne") and player.call("is_airborne")
	if on_land:
		_depth_label.text = "НА СУШЕ"
	elif airborne:
		_depth_label.text = "В ПРЫЖКЕ  %d м" % roundi(p.y - WorldInfo.WATER_LEVEL)
	else:
		_depth_label.text = "ГЛУБИНА  %d м" % roundi(depth)
	_zone_label.text = ZONE_NAMES.get(WorldInfo.get_zone(p), "")
	# Land / oxygen warning.
	_land_fx = lerpf(_land_fx, 1.0 if on_land else 0.0, clampf(delta * 3.0, 0.0, 1.0))
	if on_land and not _is_player_dead():
		var ox: float = player.call("get_oxygen_ratio") if player.has_method("get_oxygen_ratio") else 1.0
		_warning.visible = true
		_warning.text = "НЕТ ВОДЫ! ОТТАЛКИВАЙСЯ ХВОСТОМ К МОРЮ" if ox >= 1.0 else "ЗАДЫХАЕШЬСЯ! СКОРЕЕ В ВОДУ!"
		_warning.modulate.a = 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.01)
		_oxygen_bar.visible = true
		_oxygen_bar.value = ox
	else:
		_warning.visible = false
		_oxygen_bar.visible = false


func _update_floating(delta: float) -> void:
	var cam := _root.get_viewport().get_camera_3d()
	for i in range(_floating.size() - 1, -1, -1):
		var f: Dictionary = _floating[i]
		f["t"] = float(f["t"]) + delta
		var l: Label = f["label"]
		var k := float(f["t"]) / float(f["life"])
		if k >= 1.0:
			l.visible = false
			_floating.remove_at(i)
			_float_pool.append(l)
			continue
		var wp: Vector3 = f["pos"]
		if cam == null or cam.is_position_behind(wp):
			l.visible = false
			continue
		var sp := cam.unproject_position(wp)
		l.visible = true
		l.reset_size()
		l.pivot_offset = l.size * 0.5
		l.position = sp - l.size * 0.5 + Vector2(0.0, -70.0 * k)
		l.modulate.a = 1.0 - smoothstep(0.6, 1.0, k)
		var s := 0.7 + 0.5 * (1.0 - pow(1.0 - minf(k * 5.0, 1.0), 3.0)) - 0.2 * k
		l.scale = Vector2(s, s)


func _draw_frenzy_bar() -> void:
	var w := _frenzy_bar.size.x
	var h := 14.0
	var r := Rect2(Vector2(0, 4), Vector2(w, h))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.02, 0.06, 0.65)
	sb.set_corner_radius_all(7)
	sb.border_color = Color(1.0, 0.75, 0.3, 0.55)
	sb.set_border_width_all(2)
	_frenzy_bar.draw_style_box(sb, r.grow(2))
	var ratio := clampf(_frenzy_ratio, 0.0, 1.0)
	if ratio > 0.01:
		var t := Time.get_ticks_msec() * 0.001
		var fill := StyleBoxFlat.new()
		var c := Color(1.0, 0.45, 0.1).lerp(Color(1.0, 0.85, 0.25), ratio)
		if _frenzy_active:
			c = c.lerp(Color(1, 1, 0.8), 0.3 * (0.5 + 0.5 * sin(t * 12.0)))
		fill.bg_color = c
		fill.set_corner_radius_all(7)
		_frenzy_bar.draw_style_box(fill, Rect2(r.position, Vector2(maxf(w * ratio, h), h)))
	var font := UITheme.TITLE_FONT
	var label := "БЕЗУМИЕ" if _frenzy_active else "ЯРОСТЬ"
	var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var p := Vector2(w * 0.5 - tw * 0.5, 4 + 12)
	_frenzy_bar.draw_string_outline(font, p, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.8))
	_frenzy_bar.draw_string(font, p, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1))


# ================================================================== input

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		if _settings.visible:
			_close_settings()
		elif not GameState.is_game_over:
			_set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if GameState.is_game_over:
				return
			if _settings and _settings.visible:
				_close_settings()
			else:
				_set_paused(not get_tree().paused)
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			if GameState.in_game and not GameState.is_game_over and not get_tree().paused:
				_set_paused(true)
