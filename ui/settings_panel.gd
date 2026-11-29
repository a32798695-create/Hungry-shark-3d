extends PanelContainer
## Settings panel (graphics quality, audio, controls). Reused by the main menu and pause menu.
## Emits `closed` when the player presses «ГОТОВО» (or Back).

signal closed

const UITheme = preload("res://ui/ui_theme.gd")

const QUALITY_HINTS: PackedStringArray = [
	"Без теней и каустики, меньше частиц — максимум FPS.",
	"Тени, каустика и солнечные лучи под водой.",
	"Отражения на воде, плотная растительность, полная дальность.",
	"Объёмный туман, тени высокого разрешения, максимум частиц и деталей.",
]

var _quality_buttons: Array[Button] = []
var _quality_hint: Label
var _sliders: Dictionary = {}
var _value_labels: Dictionary = {}
var _toggles: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UITheme.get_theme()
	custom_minimum_size = Vector2(620, 0)
	_build()
	refresh()


func refresh() -> void:
	for i in _quality_buttons.size():
		_quality_buttons[i].set_pressed_no_signal(i == GameSettings.quality)
	_quality_hint.text = QUALITY_HINTS[clampi(GameSettings.quality, 0, 3)]
	_set_slider("master", GameSettings.master_volume)
	_set_slider("music", GameSettings.music_volume)
	_set_slider("sfx", GameSettings.sfx_volume)
	_set_slider("sens", GameSettings.joystick_sensitivity)
	_set_toggle("invert", GameSettings.invert_y)
	_set_toggle("vibration", GameSettings.vibration)
	_set_toggle("fps", GameSettings.show_fps)


func _build() -> void:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(560, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)

	var title := UITheme.label("НАСТРОЙКИ", 38, Color(1, 1, 1), true, 6)
	v.add_child(title)

	v.add_child(_section("ГРАФИКА"))
	var qrow := HBoxContainer.new()
	qrow.add_theme_constant_override("separation", 8)
	var group := ButtonGroup.new()
	for i in GameSettings.QUALITY_NAMES.size():
		var b := UITheme.button(GameSettings.QUALITY_NAMES[i], "ToggleChip", Vector2(128, 56))
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var level := i
		b.pressed.connect(func() -> void:
			GameSettings.set_quality(level)
			_quality_hint.text = QUALITY_HINTS[level])
		qrow.add_child(b)
		_quality_buttons.append(b)
	v.add_child(qrow)
	_quality_hint = UITheme.label("", 18, UITheme.TEXT_DIM)
	_quality_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quality_hint.custom_minimum_size = Vector2(540, 0)
	v.add_child(_quality_hint)

	v.add_child(_section("ЗВУК"))
	v.add_child(_slider_row("master", "Общая громкость", 0.0, 1.0, 0.01, func(x: float) -> void: GameSettings.set_master_volume(x), true))
	v.add_child(_slider_row("music", "Музыка", 0.0, 1.0, 0.01, func(x: float) -> void: GameSettings.set_music_volume(x), true))
	v.add_child(_slider_row("sfx", "Эффекты", 0.0, 1.0, 0.01, func(x: float) -> void: GameSettings.set_sfx_volume(x), true))

	v.add_child(_section("УПРАВЛЕНИЕ"))
	v.add_child(_slider_row("sens", "Чувствительность джойстика", 0.5, 2.0, 0.05, func(x: float) -> void: GameSettings.set_joystick_sensitivity(x), false))
	v.add_child(_toggle_row("invert", "Инверсия по вертикали", func(on: bool) -> void: GameSettings.set_invert_y(on)))
	v.add_child(_toggle_row("vibration", "Вибрация", func(on: bool) -> void: GameSettings.set_vibration(on)))

	v.add_child(_section("ПРОЧЕЕ"))
	v.add_child(_toggle_row("fps", "Показывать FPS", func(on: bool) -> void: GameSettings.set_show_fps(on)))

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	v.add_child(spacer)
	var done := UITheme.button("ГОТОВО", "PrimaryButton", Vector2(260, 70))
	done.add_theme_font_size_override("font_size", 30)
	done.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	done.pressed.connect(close)
	v.add_child(done)


func close() -> void:
	closed.emit()


func _section(text: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var l := UITheme.label(text, 20, UITheme.ACCENT2, true, 0)
	box.add_child(l)
	var line := ColorRect.new()
	line.color = Color(UITheme.ACCENT2.r, UITheme.ACCENT2.g, UITheme.ACCENT2.b, 0.3)
	line.custom_minimum_size = Vector2(0, 2)
	box.add_child(line)
	return box


func _slider_row(key: String, text: String, min_v: float, max_v: float, step: float,
		on_change: Callable, percent: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := UITheme.label(text, 21)
	l.custom_minimum_size = Vector2(210, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.custom_minimum_size = Vector2(220, 44)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var val := UITheme.label("", 21, UITheme.TEXT, true)
	val.custom_minimum_size = Vector2(72, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	_sliders[key] = s
	_value_labels[key] = [val, percent]
	s.value_changed.connect(func(x: float) -> void:
		_update_value_label(key, x)
		on_change.call(x))
	return row


func _toggle_row(key: String, text: String, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := UITheme.label(text, 21)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var b := UITheme.button("ВЫКЛ", "ToggleChip", Vector2(120, 50))
	b.toggle_mode = true
	b.toggled.connect(func(on: bool) -> void:
		b.text = "ВКЛ" if on else "ВЫКЛ"
		on_change.call(on))
	row.add_child(b)
	_toggles[key] = b
	return row


func _set_slider(key: String, value: float) -> void:
	var s: HSlider = _sliders.get(key)
	if s:
		s.set_value_no_signal(value)
		_update_value_label(key, value)


func _update_value_label(key: String, value: float) -> void:
	var info: Array = _value_labels.get(key, [])
	if info.is_empty():
		return
	var l: Label = info[0]
	l.text = ("%d%%" % roundi(value * 100.0)) if info[1] else ("×%.2f" % value)


func _set_toggle(key: String, on: bool) -> void:
	var b: Button = _toggles.get(key)
	if b:
		b.set_pressed_no_signal(on)
		b.text = "ВКЛ" if on else "ВЫКЛ"


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
