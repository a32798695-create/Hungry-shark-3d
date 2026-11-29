extends Control
## Top-left status: HP (with delayed "ghost" damage bar and numbers), hunger, stamina.
## Values are pushed by the HUD from EventBus.player_stats_changed.

const UITheme = preload("res://ui/ui_theme.gd")

var hp := 300.0
var max_hp := 300.0
var hunger := 100.0
var max_hunger := 100.0
var stamina := 100.0
var max_stamina := 100.0
var exhausted := false

var _hp_shown := 1.0
var _hp_ghost := 1.0
var _hunger_shown := 1.0
var _stam_shown := 1.0
var _heal_flash := 0.0
var _t := 0.0
var _font: Font
var _num_font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(430, 112)
	_font = UITheme.body_font(true)
	_num_font = UITheme.TITLE_FONT


func set_stats(p_hp: float, p_max_hp: float, p_hunger: float, p_max_hunger: float, p_stam: float, p_max_stam: float) -> void:
	if p_hp > hp + 0.5:
		_heal_flash = 1.0
	hp = p_hp
	max_hp = maxf(p_max_hp, 1.0)
	hunger = p_hunger
	max_hunger = maxf(p_max_hunger, 1.0)
	stamina = p_stam
	max_stamina = maxf(p_max_stam, 1.0)


func _process(delta: float) -> void:
	_t += delta
	var hr := clampf(hp / max_hp, 0.0, 1.0)
	_hp_shown = lerpf(_hp_shown, hr, clampf(delta * 12.0, 0.0, 1.0))
	if _hp_ghost > hr:
		_hp_ghost = maxf(hr, _hp_ghost - delta * 0.35)
	else:
		_hp_ghost = hr
	_hunger_shown = lerpf(_hunger_shown, clampf(hunger / max_hunger, 0.0, 1.0), clampf(delta * 8.0, 0.0, 1.0))
	_stam_shown = lerpf(_stam_shown, clampf(stamina / max_stamina, 0.0, 1.0), clampf(delta * 10.0, 0.0, 1.0))
	_heal_flash = maxf(0.0, _heal_flash - delta * 2.5)
	queue_redraw()


func _bar(rect: Rect2, ratio: float, col_a: Color, col_b: Color, ghost: float = -1.0) -> void:
	var r := rect.size.y * 0.5
	# Frame.
	draw_style_box(_rounded(Color(0.0, 0.03, 0.07, 0.72), r + 3.0, Color(1, 1, 1, 0.25), 2), rect.grow(3.0))
	if ghost > ratio:
		var gr := Rect2(rect.position, Vector2(rect.size.x * ghost, rect.size.y))
		draw_style_box(_rounded(Color(1.0, 0.92, 0.85, 0.75), r), gr)
	if ratio > 0.005:
		var fr := Rect2(rect.position, Vector2(maxf(rect.size.x * ratio, rect.size.y), rect.size.y))
		draw_style_box(_rounded(col_a, r), fr)
		# Brighter upper half for a glossy gradient.
		var top := Rect2(fr.position + Vector2(2, 2), Vector2(fr.size.x - 4, fr.size.y * 0.42))
		if top.size.x > 4:
			draw_style_box(_rounded(Color(col_b.r, col_b.g, col_b.b, 0.55), r * 0.6), top)


func _rounded(c: Color, r: float, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(int(r))
	sb.anti_aliasing = true
	if bw > 0:
		sb.border_color = border
		sb.set_border_width_all(bw)
	return sb


func _draw() -> void:
	var hr := _hp_shown
	# --- HP -------------------------------------------------------------------
	var hp_rect := Rect2(Vector2(46, 8), Vector2(350, 30))
	var hp_col := Color(0.25, 0.85, 0.35).lerp(Color(1.0, 0.82, 0.2), clampf((0.6 - hr) / 0.3, 0.0, 1.0))
	hp_col = hp_col.lerp(Color(1.0, 0.18, 0.15), clampf((0.3 - hr) / 0.2, 0.0, 1.0))
	if hr < 0.25:
		hp_col = hp_col.lerp(Color(1, 1, 1), 0.25 * (0.5 + 0.5 * sin(_t * 9.0)))
	hp_col = hp_col.lerp(Color(0.7, 1.0, 0.7), _heal_flash * 0.5)
	_bar(hp_rect, hr, hp_col, hp_col.lightened(0.5), _hp_ghost)
	_draw_heart(Vector2(22, 23), 17.0)
	var txt := "%d / %d" % [roundi(hp), roundi(max_hp)]
	var tw := _num_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var tp := Vector2(hp_rect.end.x - tw - 12.0, hp_rect.position.y + 22.0)
	draw_string_outline(_num_font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 5, Color(0, 0, 0, 0.8))
	draw_string(_num_font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1))

	# --- Hunger ---------------------------------------------------------------
	var hu_rect := Rect2(Vector2(46, 52), Vector2(290, 17))
	var hratio := _hunger_shown
	var hu_col := Color(1.0, 0.6, 0.18)
	if hratio < 0.2:
		hu_col = Color(1.0, 0.3, 0.15).lerp(Color(1, 1, 1), 0.3 * (0.5 + 0.5 * sin(_t * 8.0)))
	_bar(hu_rect, hratio, hu_col, Color(1.0, 0.9, 0.5))
	_draw_fish_icon(Vector2(22, 60), 13.0, Color(1.0, 0.7, 0.3))
	_label_after(hu_rect, "ГОЛОД" if hratio >= 0.2 else "ГОЛОДАЕТ!", hratio < 0.2)

	# --- Stamina --------------------------------------------------------------
	var st_rect := Rect2(Vector2(46, 82), Vector2(290, 17))
	var st_col := Color(0.2, 0.8, 1.0) if not exhausted else Color(0.5, 0.55, 0.6)
	_bar(st_rect, _stam_shown, st_col, Color(0.8, 0.97, 1.0))
	_draw_bolt(Vector2(22, 90), 13.0, Color(0.45, 0.9, 1.0))
	_label_after(st_rect, "ВЫНОСЛИВОСТЬ" if not exhausted else "УСТАЛОСТЬ", exhausted)


func _label_after(rect: Rect2, text: String, alert: bool) -> void:
	var p := Vector2(rect.position.x + 10.0, rect.position.y + 13.5)
	var col := Color(1, 1, 1, 0.92) if not alert else Color(1.0, 0.85, 0.8)
	draw_string_outline(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.75))
	draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)


func _draw_heart(c: Vector2, r: float) -> void:
	var pts := PackedVector2Array()
	var beat := 1.0 + (0.08 * maxf(sin(_t * 7.0), 0.0) if hp / max_hp < 0.3 else 0.0)
	for i in 40:
		var t := float(i) / 40.0 * TAU
		var x := 16.0 * pow(sin(t), 3.0)
		var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		pts.append(c + Vector2(x, y) * (r / 17.0) * beat)
	draw_colored_polygon(pts, Color(0.95, 0.2, 0.25))
	pts.append(pts[0])
	draw_polyline(pts, Color(0.2, 0.0, 0.02, 0.9), 2.0, true)
	draw_circle(c + Vector2(-5, -5) * (r / 17.0), r * 0.18, Color(1, 1, 1, 0.55))


func _draw_fish_icon(c: Vector2, r: float, col: Color) -> void:
	var body := PackedVector2Array()
	for i in 24:
		var t := float(i) / 24.0 * TAU
		body.append(c + Vector2(cos(t) * r * 0.85 - r * 0.15, sin(t) * r * 0.5))
	draw_colored_polygon(body, col)
	draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.55, 0), c + Vector2(r * 1.15, -r * 0.55), c + Vector2(r * 1.15, r * 0.55)]), col)
	draw_circle(c + Vector2(-r * 0.55, -r * 0.1), r * 0.12, Color(0.1, 0.05, 0.0))


func _draw_bolt(c: Vector2, r: float, col: Color) -> void:
	var s := r / 13.0
	var pts := PackedVector2Array([
		c + Vector2(3, -14) * s, c + Vector2(-8, 2) * s, c + Vector2(-1, 2) * s,
		c + Vector2(-4, 14) * s, c + Vector2(8, -3) * s, c + Vector2(1, -3) * s,
	])
	draw_colored_polygon(pts, col)
