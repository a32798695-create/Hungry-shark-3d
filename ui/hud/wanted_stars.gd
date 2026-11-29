extends Control
## Wanted level: five stars (EventBus.wanted_level_changed). Flashes when the level rises.

const UITheme = preload("res://ui/ui_theme.gd")

var level := 0
var heat := 0.0
var _flash := 0.0
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(230, 58)
	EventBus.wanted_level_changed.connect(_on_wanted)
	level = GameState.wanted_level
	heat = GameState.wanted_heat


func _on_wanted(new_level: int, new_heat: float) -> void:
	if new_level > level:
		_flash = 1.0
		if new_level == 1:
			EventBus.show_message.emit("ТЕБЯ ЗАМЕТИЛИ!", Color(1.0, 0.4, 0.3), 1.6)
		elif new_level >= 3 and new_level > level:
			EventBus.show_message.emit("ПОЛИЦИЯ НА ХВОСТЕ!", Color(0.45, 0.7, 1.0), 1.6)
	level = new_level
	heat = new_heat


func _process(delta: float) -> void:
	_t += delta
	_flash = maxf(0.0, _flash - delta * 1.5)
	queue_redraw()


func _star(c: Vector2, r_out: float, r_in: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI * 0.5 + float(i) * PI / 5.0
		var r := r_out if i % 2 == 0 else r_in
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


func _draw() -> void:
	var siren := level > 0
	for i in 5:
		var c := Vector2(size.x - 22.0 - (4 - i) * 44.0, 24.0)
		var filled := i < level
		var pop := 1.0 + (0.35 * _flash if filled and i == level - 1 else 0.0)
		var pts := _star(c, 19.0 * pop, 8.5 * pop)
		var shadow := _star(c + Vector2(0, 3), 19.0 * pop, 8.5 * pop)
		draw_colored_polygon(shadow, Color(0, 0, 0, 0.35))
		var col := Color(0.0, 0.05, 0.1, 0.45)
		if filled:
			col = Color(1.0, 0.82, 0.2)
			if siren:
				var blink := 0.5 + 0.5 * sin(_t * 8.0 + i)
				col = col.lerp(Color(1.0, 0.3, 0.25) if int(_t * 3.0) % 2 == 0 else Color(0.35, 0.6, 1.0), 0.35 * blink)
		draw_colored_polygon(pts, col)
		var outline := pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, Color(1, 1, 1, 0.85 if filled else 0.4), 2.0, true)
	# Heat progress towards the next star.
	if level < 5 and heat > 0.0:
		var frac := clampf(heat - float(level), 0.0, 1.0)
		var w := 5.0 * 44.0 - 10.0
		var r := Rect2(Vector2(size.x - w - 8.0, 50.0), Vector2(w, 4.0))
		draw_rect(r, Color(0, 0, 0, 0.4))
		draw_rect(Rect2(r.position, Vector2(w * frac, 4.0)), Color(1.0, 0.4, 0.3, 0.9))
