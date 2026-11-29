extends RefCounted
## Shared UI look (built in code): palette, fonts, theme and widget factories.

const TITLE_FONT: FontFile = preload("res://assets/fonts/RussoOne-Regular.ttf")
const BODY_FONT: FontFile = preload("res://assets/fonts/Rubik-Variable.ttf")

const ACCENT := Color(1.0, 0.43, 0.15)          # primary orange
const ACCENT_DARK := Color(0.72, 0.2, 0.06)
const ACCENT2 := Color(0.15, 0.78, 0.92)        # ocean cyan
const PANEL_BG := Color(0.02, 0.07, 0.13, 0.93)
const TEXT := Color(0.96, 0.98, 1.0)
const TEXT_DIM := Color(0.68, 0.79, 0.88)
const OUTLINE := Color(0.01, 0.04, 0.09)

static var _theme: Theme
static var _body: FontVariation
static var _body_bold: FontVariation
static var _grabber: ImageTexture
static var _grabber_hl: ImageTexture


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


## Rubik at a readable weight (the variable font defaults to Light).
static func body_font(bold: bool = false) -> Font:
	if _body == null:
		_body = FontVariation.new()
		_body.base_font = BODY_FONT
		_body.variation_opentype = {"wght": 500}
		_body_bold = FontVariation.new()
		_body_bold.base_font = BODY_FONT
		_body_bold.variation_opentype = {"wght": 700}
	return _body_bold if bold else _body


static func box(bg: Color, radius: int = 14, border: Color = Color(0, 0, 0, 0), border_w: int = 0,
		skew: float = 0.0, shadow: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if border_w > 0:
		sb.border_color = border
		sb.set_border_width_all(border_w)
	sb.skew = Vector2(skew, 0.0)
	if shadow > 0:
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_size = shadow
		sb.shadow_offset = Vector2(0, shadow * 0.5)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	sb.anti_aliasing = true
	return sb


static func _circle_texture(radius: int, fill: Color, ring: Color) -> ImageTexture:
	var s := radius * 2 + 2
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var c := Vector2(s * 0.5, s * 0.5)
	for y in s:
		for x in s:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a := clampf(float(radius) - d + 0.5, 0.0, 1.0)
			var col := fill if d < radius - 3.0 else ring
			img.set_pixel(x, y, Color(col.r, col.g, col.b, col.a * a))
	return ImageTexture.create_from_image(img)


static func _build() -> Theme:
	var t := Theme.new()
	t.default_font = body_font()
	t.default_font_size = 24

	# Buttons (secondary look by default; primary via type variation "PrimaryButton").
	var normal := box(Color(0.05, 0.16, 0.26, 0.92), 16, Color(ACCENT2.r, ACCENT2.g, ACCENT2.b, 0.55), 2, 0.0, 6)
	var hover := box(Color(0.08, 0.24, 0.37, 0.96), 16, ACCENT2, 3, 0.0, 6)
	var pressed := box(Color(0.03, 0.1, 0.18, 0.96), 16, ACCENT2, 3, 0.0, 2)
	var disabled := box(Color(0.1, 0.12, 0.15, 0.7), 16)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 16, Color(1, 1, 1, 0.6), 2))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color(1, 1, 1))
	t.set_color("font_pressed_color", "Button", ACCENT2)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_outline_color", "Button", OUTLINE)
	t.set_constant("outline_size", "Button", 4)
	t.set_font("font", "Button", TITLE_FONT)
	t.set_font_size("font_size", "Button", 28)

	t.add_type("PrimaryButton")
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", box(ACCENT, 18, Color(1.0, 0.78, 0.45), 3, -0.12, 10))
	t.set_stylebox("hover", "PrimaryButton", box(Color(1.0, 0.55, 0.22), 18, Color(1.0, 0.9, 0.6), 4, -0.12, 12))
	t.set_stylebox("pressed", "PrimaryButton", box(ACCENT_DARK, 18, Color(1.0, 0.78, 0.45), 3, -0.12, 3))
	t.set_stylebox("hover_pressed", "PrimaryButton", box(ACCENT_DARK, 18, Color(1.0, 0.78, 0.45), 3, -0.12, 3))
	t.set_color("font_pressed_color", "PrimaryButton", Color(1, 0.93, 0.8))
	t.set_font_size("font_size", "PrimaryButton", 40)
	t.set_constant("outline_size", "PrimaryButton", 6)
	t.set_font("font", "PrimaryButton", TITLE_FONT)

	t.add_type("MenuButtonBig")
	t.set_type_variation("MenuButtonBig", "Button")
	t.set_stylebox("normal", "MenuButtonBig", box(Color(0.03, 0.13, 0.22, 0.86), 16, Color(ACCENT2.r, ACCENT2.g, ACCENT2.b, 0.6), 2, -0.12, 8))
	t.set_stylebox("hover", "MenuButtonBig", box(Color(0.07, 0.22, 0.34, 0.95), 16, ACCENT2, 3, -0.12, 8))
	t.set_stylebox("pressed", "MenuButtonBig", box(Color(0.02, 0.08, 0.14, 0.95), 16, ACCENT2, 3, -0.12, 3))
	t.set_stylebox("hover_pressed", "MenuButtonBig", box(Color(0.02, 0.08, 0.14, 0.95), 16, ACCENT2, 3, -0.12, 3))
	t.set_font_size("font_size", "MenuButtonBig", 30)
	t.set_font("font", "MenuButtonBig", TITLE_FONT)
	t.set_constant("outline_size", "MenuButtonBig", 4)

	t.add_type("ToggleChip")
	t.set_type_variation("ToggleChip", "Button")
	t.set_stylebox("normal", "ToggleChip", box(Color(0.06, 0.15, 0.24, 0.9), 12, Color(1, 1, 1, 0.12), 2))
	t.set_stylebox("hover", "ToggleChip", box(Color(0.09, 0.22, 0.33, 0.95), 12, Color(ACCENT2.r, ACCENT2.g, ACCENT2.b, 0.7), 2))
	t.set_stylebox("pressed", "ToggleChip", box(ACCENT, 12, Color(1.0, 0.8, 0.5), 2))
	t.set_stylebox("hover_pressed", "ToggleChip", box(Color(1.0, 0.52, 0.22), 12, Color(1.0, 0.85, 0.6), 2))
	t.set_font_size("font_size", "ToggleChip", 21)
	t.set_constant("outline_size", "ToggleChip", 3)
	t.set_font("font", "ToggleChip", body_font(true))
	t.set_color("font_pressed_color", "ToggleChip", Color(1, 1, 1))
	t.set_color("font_hover_pressed_color", "ToggleChip", Color(1, 1, 1))
	t.set_color("font_outline_color", "ToggleChip", Color(0.25, 0.08, 0.0))

	# Panels.
	var panel := box(PANEL_BG, 22, Color(ACCENT2.r, ACCENT2.g, ACCENT2.b, 0.35), 2, 0.0, 18)
	panel.content_margin_left = 30
	panel.content_margin_right = 30
	panel.content_margin_top = 24
	panel.content_margin_bottom = 24
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)

	# Labels.
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", OUTLINE)
	t.set_constant("outline_size", "Label", 0)

	# Sliders (big touch-friendly grabber).
	if _grabber == null:
		_grabber = _circle_texture(17, Color(1, 1, 1), ACCENT)
		_grabber_hl = _circle_texture(19, Color(1, 0.95, 0.85), Color(1.0, 0.6, 0.25))
	t.set_icon("grabber", "HSlider", _grabber)
	t.set_icon("grabber_highlight", "HSlider", _grabber_hl)
	t.set_icon("grabber_disabled", "HSlider", _grabber)
	var track := box(Color(0.0, 0.0, 0.0, 0.45), 6)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	t.set_stylebox("slider", "HSlider", track)
	var area := box(ACCENT2, 6)
	area.content_margin_top = 5
	area.content_margin_bottom = 5
	t.set_stylebox("grabber_area", "HSlider", area)
	t.set_stylebox("grabber_area_highlight", "HSlider", area)

	# Scroll bars (slim).
	for item in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
		var c := Color(0, 0, 0, 0.25) if item == "scroll" else Color(ACCENT2.r, ACCENT2.g, ACCENT2.b, 0.7 if item == "grabber" else 1.0)
		var sb := box(c, 4)
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		t.set_stylebox(item, "VScrollBar", sb)
	return t


## Label factory with optional title font + outline.
static func label(text: String, size: int = 24, color: Color = TEXT, title_font: bool = false,
		outline: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	var ls := LabelSettings.new()
	ls.font = TITLE_FONT if title_font else body_font()
	ls.font_size = size
	ls.font_color = color
	if outline > 0:
		ls.outline_size = outline
		ls.outline_color = OUTLINE
	l.label_settings = ls
	return l


static func button(text: String, variation: String = "", min_size: Vector2 = Vector2(300, 68)) -> Button:
	var b := Button.new()
	b.text = text
	if variation != "":
		b.theme_type_variation = variation
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(func() -> void: Sfx.play(&"ui_click"))
	return b
