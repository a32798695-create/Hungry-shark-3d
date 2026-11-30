extends Control
## v1.1 boss HUD (drawn in _draw, never blocks touches):
##  * big «МЕГАЛОДОН» HP bar at the top centre (smooth damage trail, hit flash / shake)
##    while the boss is engaged (EventBus.boss_engaged … boss_disengaged / boss_defeated);
##  * proximity indicator after EventBus.boss_spawned: pulsing red screen-edge arrow with a
##    fin icon and the distance in metres, fading out while the boss is on screen;
##  * victory banner on EventBus.boss_defeated.

const UITheme = preload("res://ui/ui_theme.gd")

var player: Node3D
var safe_left := 0.0
var safe_right := 0.0
## y of the bar title (below the score / frenzy / combo block).
var top_y := 136.0

var _boss: Node3D
var _tracking := false
var _bar_on := false
var _bar_alpha := 0.0
var _hp := 1000.0
var _max_hp := 1000.0
var _ratio := 1.0
var _shown := 1.0
var _trail := 1.0
var _trail_hold := 0.0
var _hit_flash := 0.0
var _shake := 0.0
var _defeated_t := -1.0
var _ind_alpha := 0.0
var _ind_pos := Vector2.ZERO
var _ind_dir := Vector2.RIGHT
var _ind_dist := 0.0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _frame_box: StyleBoxFlat
var _win_title: Label
var _win_sub: Label
var _win_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_box = StyleBoxFlat.new()
	_frame_box.bg_color = Color(0.05, 0.0, 0.01, 0.78)
	_frame_box.border_color = Color(1.0, 0.3, 0.2, 0.85)
	_frame_box.set_border_width_all(2)
	_frame_box.set_corner_radius_all(6)
	_frame_box.anti_aliasing = true
	_win_title = UITheme.label("МЕГАЛОДОН ПОВЕРЖЕН!", 58, Color(1.0, 0.82, 0.25), true, 14)
	_win_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_title.modulate.a = 0.0
	add_child(_win_title)
	_win_sub = UITheme.label("", 26, Color(1.0, 0.95, 0.8), true, 8)
	_win_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_sub.modulate.a = 0.0
	add_child(_win_sub)
	EventBus.boss_spawned.connect(_on_spawned)
	EventBus.boss_engaged.connect(_on_engaged)
	EventBus.boss_disengaged.connect(_on_disengaged)
	EventBus.boss_health_changed.connect(_on_health)
	EventBus.boss_defeated.connect(_on_defeated)
	EventBus.game_over.connect(func(_s: Dictionary) -> void:
		_tracking = false
		_bar_on = false)


func layout(vp: Vector2) -> void:
	_win_title.position = Vector2(0.0, vp.y * 0.42)
	_win_title.size = Vector2(vp.x, 80.0)
	_win_title.pivot_offset = Vector2(vp.x * 0.5, 40.0)
	_win_sub.position = Vector2(0.0, vp.y * 0.42 + 78.0)
	_win_sub.size = Vector2(vp.x, 40.0)


func is_bar_visible() -> bool:
	return _bar_alpha > 0.01


func is_indicator_visible() -> bool:
	return _ind_alpha > 0.01


# ------------------------------------------------------------------ events

func _sync_from(b: Node3D) -> void:
	_boss = b
	var mh: Variant = b.get(&"max_hp")
	var h: Variant = b.get(&"hp")
	if mh != null:
		_max_hp = maxf(float(mh), 1.0)
	if h != null:
		_hp = float(h)
	_ratio = clampf(_hp / _max_hp, 0.0, 1.0)


func _on_spawned(b: Node3D) -> void:
	if b == null:
		return
	_sync_from(b)
	_shown = _ratio
	_trail = _ratio
	_tracking = true
	_defeated_t = -1.0
	EventBus.show_message.emit("ОСТОРОЖНО: МЕГАЛОДОН!", Color(1.0, 0.28, 0.2), 2.6)


func _on_engaged(b: Node3D) -> void:
	if b == null:
		return
	if b != _boss:
		_sync_from(b)
		_shown = _ratio
		_trail = _ratio
	_tracking = true
	_bar_on = true
	_defeated_t = -1.0


func _on_disengaged(b: Node3D) -> void:
	if b == _boss:
		_bar_on = false


func _on_health(b: Node3D, hp: float, max_hp: float) -> void:
	if _boss != null and b != _boss:
		return
	_boss = b
	_hp = hp
	_max_hp = maxf(max_hp, 1.0)
	var r := clampf(hp / _max_hp, 0.0, 1.0)
	if r < _ratio:
		_trail_hold = 0.5
		_hit_flash = 1.0
		_shake = 1.0
	_ratio = r
	_bar_on = true


func _on_defeated(b: Node3D, _pos: Vector3) -> void:
	if _boss != null and b != _boss:
		return
	_ratio = 0.0
	_hp = 0.0
	_trail_hold = 0.4
	_tracking = false
	_defeated_t = 0.0
	var pts := 5000
	var ds: Variant = b.get(&"defeat_score") if b else null
	if ds != null:
		pts = int(ds)
	_win_sub.text = "+%d ОЧКОВ  ·  ЗДОРОВЬЕ ВОССТАНОВЛЕНО  ·  БЕЗУМИЕ!" % pts
	if _win_tween:
		_win_tween.kill()
	_win_title.scale = Vector2(0.5, 0.5)
	_win_tween = create_tween()
	_win_tween.set_parallel(true)
	_win_tween.tween_property(_win_title, "modulate:a", 1.0, 0.25)
	_win_tween.tween_property(_win_title, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_win_tween.tween_property(_win_sub, "modulate:a", 1.0, 0.4).set_delay(0.3)
	_win_tween.chain().tween_interval(3.2)
	_win_tween.chain().tween_property(_win_title, "modulate:a", 0.0, 0.6)
	_win_tween.parallel().tween_property(_win_sub, "modulate:a", 0.0, 0.6)


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if get_tree().paused:
		return
	_t += delta
	_shown = lerpf(_shown, _ratio, clampf(delta * 9.0, 0.0, 1.0))
	if _trail_hold > 0.0:
		_trail_hold -= delta
	else:
		_trail = move_toward(_trail, _shown, delta * 0.4)
	_trail = maxf(_trail, _shown)
	_hit_flash = maxf(0.0, _hit_flash - delta * 4.0)
	_shake = maxf(0.0, _shake - delta * 5.0)
	var want_bar := _bar_on
	if _defeated_t >= 0.0:
		_defeated_t += delta
		want_bar = _defeated_t < 2.2
		if not want_bar:
			_bar_on = false
	_bar_alpha = move_toward(_bar_alpha, 1.0 if want_bar else 0.0, delta * 3.0)
	_update_indicator(delta)
	queue_redraw()


func _boss_valid() -> bool:
	if _boss == null or not is_instance_valid(_boss) or _boss.is_queued_for_deletion():
		return false
	return not (_boss.has_method("is_dead") and bool(_boss.call("is_dead")))


func _update_indicator(delta: float) -> void:
	var want := 0.0
	if _tracking and _boss_valid():
		var cam := get_viewport().get_camera_3d()
		if cam:
			var vp := size
			var bp := _boss.global_position
			var origin := player.global_position if player and is_instance_valid(player) else cam.global_position
			_ind_dist = origin.distance_to(bp)
			var behind := cam.is_position_behind(bp)
			var centre := vp * 0.5
			var d2 := Vector2.ZERO
			var on_screen := false
			if not behind:
				var sp := cam.unproject_position(bp)
				on_screen = Rect2(Vector2(40.0, 40.0), vp - Vector2(80.0, 80.0)).has_point(sp)
				d2 = sp - centre
			else:
				var local := cam.global_transform.affine_inverse() * bp
				d2 = Vector2(local.x, -local.y)
				if absf(d2.x) < 0.2 * absf(d2.y) or d2.length() < 0.001:
					d2 = Vector2(signf(local.x) if absf(local.x) > 0.001 else 0.0, 1.0)
			if d2.length() < 0.001:
				d2 = Vector2(0.0, -1.0)
			_ind_dir = d2.normalized()
			var inset := Rect2(Vector2(70.0 + safe_left, 170.0), Vector2(vp.x - 140.0 - safe_left - safe_right, vp.y - 170.0 - 190.0))
			_ind_pos = _ray_rect(centre, _ind_dir, inset)
			want = 0.0 if on_screen else 1.0
	_ind_alpha = move_toward(_ind_alpha, want, delta * 2.5)


static func _ray_rect(c: Vector2, d: Vector2, r: Rect2) -> Vector2:
	var t := INF
	if absf(d.x) > 0.0001:
		var tx := ((r.end.x if d.x > 0.0 else r.position.x) - c.x) / d.x
		if tx > 0.0:
			t = minf(t, tx)
	if absf(d.y) > 0.0001:
		var ty := ((r.end.y if d.y > 0.0 else r.position.y) - c.y) / d.y
		if ty > 0.0:
			t = minf(t, ty)
	if t == INF:
		return c
	return c + d * t


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if _bar_alpha > 0.001:
		_draw_bar()
	if _ind_alpha > 0.001:
		_draw_indicator()


func _draw_bar() -> void:
	var a := _bar_alpha
	var vp := size
	var w := minf(620.0, vp.x * 0.48)
	var h := 20.0
	var shake := Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * _shake * 4.0
	var slide := (1.0 - a) * -24.0
	var x := vp.x * 0.5 - w * 0.5
	var y := top_y + 30.0 + slide
	var r := Rect2(Vector2(x, y) + shake, Vector2(w, h))
	var font := UITheme.TITLE_FONT
	# Title + numbers.
	var title := "МЕГАЛОДОН"
	var tp := Vector2(x + 4.0, y - 7.0) + shake
	draw_string_outline(font, tp, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, 6, Color(0, 0, 0, 0.85 * a))
	var enraged := _ratio < 0.4 and _ratio > 0.0
	var tcol := Color(1.0, 0.36, 0.26, a) if not enraged else Color(1.0, 0.55 + 0.3 * sin(_t * 9.0), 0.2, a)
	draw_string(font, tp, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, tcol)
	_draw_jaw_icon(Vector2(x + 14.0 + font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x, y - 15.0) + shake, a)
	var num := "%d / %d" % [int(ceil(_hp)), int(_max_hp)]
	var nw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
	var np := Vector2(x + w - nw - 4.0, y - 7.0) + shake
	draw_string_outline(font, np, num, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 5, Color(0, 0, 0, 0.8 * a))
	draw_string(font, np, num, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 0.92, 0.88, a))
	# Frame.
	_frame_box.bg_color = Color(0.05, 0.0, 0.01, 0.78 * a)
	_frame_box.border_color = Color(1.0, 0.3, 0.2, 0.85 * a)
	draw_style_box(_frame_box, r.grow(3.0))
	# Damage trail, fill, sheen, ticks, flash.
	if _trail > _shown + 0.001:
		draw_rect(Rect2(r.position + Vector2(w * _shown, 0.0), Vector2(w * (_trail - _shown), h)), Color(1.0, 0.86, 0.55, 0.9 * a))
	if _shown > 0.001:
		var fw := w * _shown
		var top := Color(0.95, 0.16, 0.1, a)
		var bot := Color(0.55, 0.02, 0.03, a)
		if enraged:
			top = top.lerp(Color(1.0, 0.5, 0.1, a), 0.4 + 0.3 * sin(_t * 9.0))
		draw_rect(Rect2(r.position, Vector2(fw, h * 0.55)), top)
		draw_rect(Rect2(r.position + Vector2(0.0, h * 0.55), Vector2(fw, h * 0.45)), bot)
		draw_rect(Rect2(r.position + Vector2(0.0, 2.0), Vector2(fw, 2.0)), Color(1.0, 0.7, 0.6, 0.45 * a))
		if _hit_flash > 0.0:
			draw_rect(Rect2(r.position, Vector2(fw, h)), Color(1, 1, 1, 0.55 * _hit_flash * a))
	for i in range(1, 10):
		var tx := r.position.x + w * float(i) * 0.1
		draw_line(Vector2(tx, r.position.y + 2.0), Vector2(tx, r.end.y - 2.0), Color(0, 0, 0, 0.35 * a), 1.0)
	# 40 % rage marker.
	var mx := r.position.x + w * 0.4
	draw_line(Vector2(mx, r.position.y - 4.0), Vector2(mx, r.end.y + 4.0), Color(1.0, 0.8, 0.3, 0.7 * a), 2.0)


## Small open-jaw glyph next to the boss name.
func _draw_jaw_icon(p: Vector2, a: float) -> void:
	var c := Color(1.0, 0.92, 0.85, 0.9 * a)
	for i in 4:
		var x := p.x + float(i) * 7.0
		draw_colored_polygon(PackedVector2Array([Vector2(x, p.y), Vector2(x + 6.0, p.y), Vector2(x + 3.0, p.y + 7.0)]), c)
		draw_colored_polygon(PackedVector2Array([Vector2(x + 3.0, p.y + 16.0), Vector2(x + 9.0, p.y + 16.0), Vector2(x + 6.0, p.y + 9.0)]), c)


func _draw_indicator() -> void:
	var close := clampf(1.0 - (_ind_dist - 20.0) / 120.0, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(_t * lerpf(4.0, 13.0, close))
	var a := _ind_alpha * (0.7 + 0.3 * pulse)
	var red := Color(1.0, 0.14, 0.1, a)
	var dir := _ind_dir
	var side := Vector2(-dir.y, dir.x)
	var rad := 27.0 * (1.0 + 0.1 * pulse)
	var c := _ind_pos - dir * 10.0
	# Glow ring + dark disc.
	draw_circle(c, rad + 10.0 + 6.0 * pulse, Color(1.0, 0.1, 0.05, 0.18 * a))
	draw_circle(c, rad, Color(0.09, 0.0, 0.01, 0.75 * a))
	draw_arc(c, rad, 0.0, TAU, 40, red, 3.0, true)
	# Arrow head pointing at the boss.
	var tip := c + dir * (rad + 22.0 + 4.0 * pulse)
	var b0 := c + dir * (rad + 4.0) + side * 15.0
	var b1 := c + dir * (rad + 4.0) - side * 15.0
	draw_colored_polygon(PackedVector2Array([tip, b0, c + dir * (rad + 9.0), b1]), red)
	# Dorsal-fin icon inside the disc, cutting a wavy waterline.
	var fin := PackedVector2Array([
		c + Vector2(-13.0, 7.0), c + Vector2(-4.0, -3.0), c + Vector2(3.0, -15.0),
		c + Vector2(5.0, -6.0), c + Vector2(13.0, 7.0)])
	draw_colored_polygon(fin, Color(1.0, 0.85, 0.8, a))
	draw_line(c + Vector2(-18.0, 8.0), c + Vector2(18.0, 8.0), Color(0.55, 0.85, 1.0, 0.8 * a), 2.0)
	# Distance label under the disc.
	var font := UITheme.TITLE_FONT
	var txt := "%d м" % int(round(_ind_dist))
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var tp := c + Vector2(-tw * 0.5, rad + 24.0)
	if dir.y > 0.5:
		tp = c + Vector2(-tw * 0.5, -rad - 10.0)
	draw_string_outline(font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color(0, 0, 0, 0.85 * a))
	draw_string(font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1.0, 0.5, 0.42, _ind_alpha))
