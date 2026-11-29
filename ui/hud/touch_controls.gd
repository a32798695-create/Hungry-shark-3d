extends Control
## On-screen controls: floating virtual joystick (left half) + BITE and BOOST buttons
## (right). Multitouch-safe: every finger index is tracked separately. Drives the player
## through set_touch_vector(), set_boost_held() and request_bite(). Drawn in _draw().

const UITheme = preload("res://ui/ui_theme.gd")

const JOY_RADIUS := 96.0
const KNOB_RADIUS := 44.0
const BITE_RADIUS := 84.0
const BOOST_RADIUS := 64.0

var player: Node
var safe_left := 0.0
var safe_right := 0.0

var _joy_index := -1
var _joy_center := Vector2.ZERO
var _joy_pos := Vector2.ZERO
var _joy_vec := Vector2.ZERO
var _boost_index := -1
var _bite_index := -1
var _bite_anim := 0.0
var _boost_anim := 0.0
var _t := 0.0
var _font: Font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UITheme.TITLE_FONT


func bite_center() -> Vector2:
	return Vector2(size.x - 150.0 - safe_right, size.y - 150.0)


func boost_center() -> Vector2:
	return bite_center() + Vector2(-178.0, 58.0)


func _joy_rest() -> Vector2:
	return Vector2(175.0 + safe_left, size.y - 165.0)


func reset() -> void:
	_release_joy()
	_release_boost()
	_bite_index = -1


func _player_ok() -> bool:
	return player != null and is_instance_valid(player)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if get_tree().paused:
		if _joy_index >= 0 or _boost_index >= 0:
			reset()
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_on_press(st.index, st.position)
		else:
			_on_release(st.index)
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _joy_index:
			_joy_pos = sd.position
			var off := _joy_pos - _joy_center
			# Floating base follows the finger when dragged far.
			if off.length() > JOY_RADIUS * 1.35:
				_joy_center = _joy_pos - off.normalized() * JOY_RADIUS * 1.35
			_update_joy()


func _on_press(index: int, pos: Vector2) -> void:
	if pos.distance_to(bite_center()) <= BITE_RADIUS * 1.15:
		_bite_index = index
		_bite_anim = 1.0
		if _player_ok():
			player.call("request_bite")
		GameSettings.vibrate(15)
		get_viewport().set_input_as_handled()
		return
	if pos.distance_to(boost_center()) <= BOOST_RADIUS * 1.2:
		_boost_index = index
		_boost_anim = 1.0
		if _player_ok():
			player.call("set_boost_held", true)
		get_viewport().set_input_as_handled()
		return
	# Joystick: anywhere on the left half except the top HUD strip.
	if _joy_index < 0 and pos.x < size.x * 0.5 and pos.y > 130.0:
		_joy_index = index
		_joy_center = pos
		_joy_pos = pos
		_update_joy()
		get_viewport().set_input_as_handled()


func _on_release(index: int) -> void:
	if index == _joy_index:
		_release_joy()
	if index == _boost_index:
		_release_boost()
	if index == _bite_index:
		_bite_index = -1


func _release_joy() -> void:
	_joy_index = -1
	_joy_vec = Vector2.ZERO
	if _player_ok():
		player.call("set_touch_vector", Vector2.ZERO)


func _release_boost() -> void:
	_boost_index = -1
	if _player_ok():
		player.call("set_boost_held", false)


func _update_joy() -> void:
	var off := (_joy_pos - _joy_center) / JOY_RADIUS
	if off.length() > 1.0:
		off = off.normalized()
	# Dead zone with remap.
	var l := off.length()
	var dz := 0.12
	var v := Vector2.ZERO if l < dz else off.normalized() * ((l - dz) / (1.0 - dz))
	_joy_vec = Vector2(v.x, -v.y)
	if _player_ok():
		player.call("set_touch_vector", _joy_vec)


func _process(delta: float) -> void:
	_t += delta
	_bite_anim = maxf(0.0, _bite_anim - delta * 4.0)
	if _boost_index < 0:
		_boost_anim = maxf(0.0, _boost_anim - delta * 4.0)
	queue_redraw()


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	_draw_joystick()
	_draw_boost()
	_draw_bite()


func _draw_joystick() -> void:
	var active := _joy_index >= 0
	var c := _joy_center if active else _joy_rest()
	var a := 0.9 if active else 0.35
	draw_circle(c, JOY_RADIUS, Color(0.02, 0.08, 0.15, 0.32 * a))
	draw_arc(c, JOY_RADIUS, 0.0, TAU, 64, Color(1, 1, 1, 0.55 * a), 4.0, true)
	draw_arc(c, JOY_RADIUS - 14.0, 0.0, TAU, 64, Color(1, 1, 1, 0.12 * a), 2.0, true)
	# Direction ticks.
	for i in 4:
		var ang := float(i) * PI * 0.5
		var d := Vector2(cos(ang), sin(ang))
		var tip := c + d * (JOY_RADIUS - 22.0)
		var side := Vector2(-d.y, d.x) * 9.0
		draw_colored_polygon(PackedVector2Array([tip + d * 10.0, tip - side, tip + side]), Color(1, 1, 1, 0.35 * a))
	var knob := c
	if active:
		knob = c + Vector2(_joy_vec.x, -_joy_vec.y) * JOY_RADIUS
		# Highlight arc in the push direction.
		if _joy_vec.length() > 0.05:
			var ang := Vector2(_joy_vec.x, -_joy_vec.y).angle()
			draw_arc(c, JOY_RADIUS, ang - 0.5, ang + 0.5, 24, Color(UITheme.ACCENT2.r, UITheme.ACCENT2.g, UITheme.ACCENT2.b, 0.9), 7.0, true)
	draw_circle(knob + Vector2(0, 4), KNOB_RADIUS, Color(0, 0, 0, 0.25 * a))
	draw_circle(knob, KNOB_RADIUS, Color(1, 1, 1, 0.78 * a))
	draw_circle(knob, KNOB_RADIUS - 10.0, Color(0.85, 0.94, 1.0, 0.9 * a))
	draw_arc(knob, KNOB_RADIUS, 0.0, TAU, 48, Color(UITheme.ACCENT2.r, UITheme.ACCENT2.g, UITheme.ACCENT2.b, 0.8 * a), 3.0, true)


func _draw_button_base(c: Vector2, r: float, col: Color, pressed: float) -> void:
	var rr := r * (1.0 - 0.08 * pressed)
	draw_circle(c + Vector2(0, 6), rr, Color(0, 0, 0, 0.3))
	draw_circle(c, rr, Color(col.r * 0.55, col.g * 0.55, col.b * 0.55, 0.88))
	draw_circle(c, rr - 6.0, Color(col.r, col.g, col.b, 0.86))
	# Glossy top highlight.
	draw_circle(c - Vector2(0, rr * 0.32), rr * 0.55, Color(1, 1, 1, 0.12))
	draw_arc(c, rr, 0.0, TAU, 64, Color(1, 1, 1, 0.65), 3.0, true)


func _draw_bite() -> void:
	var c := bite_center()
	var frenzy: bool = _player_ok() and player.call("is_frenzy")
	var col := Color(0.95, 0.28, 0.16) if not frenzy else Color(1.0, 0.62, 0.1)
	_draw_button_base(c, BITE_RADIUS, col, _bite_anim)
	var s := BITE_RADIUS / 84.0 * (1.0 - 0.08 * _bite_anim)
	var open := 0.25 + 0.75 * _bite_anim
	# Stylised jaws: upper and lower arcs lined with triangular teeth.
	var w := 50.0 * s
	var top_y := -10.0 * s - open * 8.0 * s
	var bot_y := 14.0 * s + open * 8.0 * s
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	for i in 13:
		var x := lerpf(-w, w, float(i) / 12.0)
		var k := 1.0 - pow(x / w, 2.0)
		upper.append(c + Vector2(x, top_y - k * 16.0 * s))
		lower.append(c + Vector2(x, bot_y + k * 14.0 * s))
	draw_polyline(upper, Color(1, 1, 1, 0.95), 6.0 * s, true)
	draw_polyline(lower, Color(1, 1, 1, 0.95), 6.0 * s, true)
	for i in range(1, 12, 2):
		var pu := upper[i]
		var pl := lower[i]
		var tw := 6.5 * s
		draw_colored_polygon(PackedVector2Array([pu + Vector2(-tw, 0), pu + Vector2(tw, 0), pu + Vector2(0, 15.0 * s)]), Color(1, 1, 1))
		draw_colored_polygon(PackedVector2Array([pl + Vector2(-tw, 0), pl + Vector2(0, -13.0 * s), pl + Vector2(tw, 0)]), Color(1, 1, 1))
	_draw_text_centered("УКУС", c + Vector2(0, BITE_RADIUS * 0.66), 19)
	# Cooldown sweep.
	if _player_ok():
		var cd: float = player.call("get_bite_cooldown_ratio")
		if cd > 0.0:
			draw_arc(c, BITE_RADIUS + 8.0, -PI * 0.5, -PI * 0.5 + TAU * cd, 48, Color(1, 1, 1, 0.7), 5.0, true)


func _draw_boost() -> void:
	var c := boost_center()
	var ratio := 1.0
	var exhausted := false
	var active := _boost_index >= 0
	if _player_ok():
		ratio = player.call("get_stamina_ratio")
		exhausted = player.call("is_exhausted")
		active = active or bool(player.call("is_boosting"))
	var col := Color(0.1, 0.62, 0.9) if not exhausted else Color(0.35, 0.38, 0.42)
	if active and not exhausted:
		col = Color(0.2, 0.82, 1.0)
	_draw_button_base(c, BOOST_RADIUS, col, _boost_anim)
	var s := BOOST_RADIUS / 64.0
	# Double chevron "dash" icon.
	for k in 2:
		var off := Vector2(-9.0 + k * 16.0, -6.0) * s
		var pts := PackedVector2Array([
			c + off + Vector2(-10, -18) * s, c + off + Vector2(6, 0) * s, c + off + Vector2(-10, 18) * s,
		])
		draw_polyline(pts, Color(1, 1, 1, 0.95), 7.0 * s, true)
	_draw_text_centered("РЫВОК", c + Vector2(0, BOOST_RADIUS * 0.62), 16)
	# Stamina ring.
	var ring_col := Color(1.0, 0.85, 0.25) if not exhausted else Color(1.0, 0.25, 0.2)
	if exhausted:
		ring_col.a = 0.55 + 0.45 * sin(_t * 10.0)
	draw_arc(c, BOOST_RADIUS + 9.0, 0.0, TAU, 64, Color(0, 0, 0, 0.35), 7.0, true)
	if ratio > 0.001:
		draw_arc(c, BOOST_RADIUS + 9.0, -PI * 0.5, -PI * 0.5 + TAU * ratio, 64, ring_col, 7.0, true)


func _draw_text_centered(text: String, pos: Vector2, font_size: int) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var p := pos - Vector2(w * 0.5, -font_size * 0.35)
	draw_string_outline(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color(0, 0, 0, 0.6))
	draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1, 1, 1))
