extends Node3D
## World module test: builds res://world/world.tscn and flies a camera through it.
## Interactive: WASD/arrows + Q/E (down/up) + mouse drag to look, Shift = fast.
## Command line (after "--"):  --shot=<name>  static view for screenshots
##   names: beach, shore, surf, shallows, reef, deep, wreck, plane, under_surface, overview, pier, tour
##   --quality=0..3   --nodecor

const SHOTS := {
	# name: [position, look_at target]
	"overview": [Vector3(-40, 45, 140), Vector3(0, 0, -20)],
	"beach": [Vector3(20, 3.0, 30), Vector3(-5, 2.0, -40)],
	"shore": [Vector3(-30, 1.6, 6), Vector3(10, 1.0, -30)],
	"surf": [Vector3(5, 1.2, 18), Vector3(80, 0.0, 30)],
	"seaward": [Vector3(0, 2.0, 20), Vector3(30, 0.0, 200)],
	"shallows": [Vector3(0, -2.5, 30), Vector3(10, -4.0, 70)],
	"reef": [Vector3(-40, -9.0, 100), Vector3(-20, -14.0, 140)],
	"deep": [Vector3(60, -40.0, 230), Vector3(80, -55.0, 280)],
	"wreck": [Vector3(-80, -8.0, 105), Vector3(-60, -16.0, 135)],
	"plane": [Vector3(70, -38.0, 230), Vector3(90, -55.0, 265)],
	"under_surface": [Vector3(0, -4.0, 60), Vector3(10, 2.0, 90)],
	"pier": [Vector3(30, 4.0, 40), Vector3(60, 0.5, 0)],
	"seabed_close": [Vector3(5, -3.0, 50), Vector3(5, -9.0, 62)],
	"top_down": [Vector3(5, 25.0, 61), Vector3(5, -9.0, 62)],
}

var cam: Camera3D
var yaw := 0.0
var pitch := 0.0
var tour := false
var tour_t := 0.0
var dragging := false
var _hide: PackedStringArray = []
var _world: Node


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var shot := "shallows"
	var nodecor := false
	for a in args:
		if a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--quality="):
			GameSettings.quality = int(a.substr(10))
		elif a == "--nodecor":
			nodecor = true
		elif a.begins_with("--hide="):
			_hide = a.substr(7).split(",")
	var world: Node = (load("res://world/world.tscn") as PackedScene).instantiate()
	if nodecor:
		world.build_decor = false
	add_child(world)
	_world = world
	for h in _hide:
		var n := world.find_child(h, true, false)
		if n == null:
			n = get_tree().root.find_child(h, true, false)
		if n:
			n.set_script(null) if false else null
			if n is Node3D:
				(n as Node3D).visible = false
			elif n is CanvasLayer:
				(n as CanvasLayer).visible = false
			n.process_mode = Node.PROCESS_MODE_DISABLED
	cam = Camera3D.new()
	cam.far = float(GameSettings.get_q("view_distance", 300.0))
	cam.fov = 70.0
	add_child(cam)
	cam.make_current()
	if shot == "tour":
		tour = true
	elif SHOTS.has(shot):
		var s: Array = SHOTS[shot]
		cam.global_position = s[0]
		cam.look_at(s[1], Vector3.UP)
		yaw = cam.rotation.y
		pitch = cam.rotation.x


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		dragging = (event as InputEventMouseButton).pressed
	elif event is InputEventMouseMotion and dragging:
		var mm := event as InputEventMouseMotion
		yaw -= mm.relative.x * 0.005
		pitch = clampf(pitch - mm.relative.y * 0.005, -1.4, 1.4)


func _process(delta: float) -> void:
	if tour:
		_tour(delta)
		return
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.z -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.z += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1
	if Input.is_key_pressed(KEY_E):
		move.y += 1
	if Input.is_key_pressed(KEY_Q):
		move.y -= 1
	cam.rotation = Vector3(pitch, yaw, 0)
	var speed := 40.0 if Input.is_key_pressed(KEY_SHIFT) else 10.0
	cam.global_position += cam.global_transform.basis * move * speed * delta


func _tour(delta: float) -> void:
	tour_t += delta
	var pts: Array = [
		[Vector3(-20, 4, 10), Vector3(0, 1, -40)],
		[Vector3(0, 2, 30), Vector3(30, 0, 120)],
		[Vector3(10, -3, 45), Vector3(20, -5, 90)],
		[Vector3(-30, -10, 100), Vector3(-50, -15, 140)],
		[Vector3(40, -35, 220), Vector3(80, -55, 270)],
	]
	var seg := tour_t / 6.0
	var i := clampi(int(seg), 0, pts.size() - 2)
	var f := clampf(seg - i, 0.0, 1.0)
	f = f * f * (3.0 - 2.0 * f)
	var a: Array = pts[i]
	var b: Array = pts[i + 1]
	cam.global_position = (a[0] as Vector3).lerp(b[0], f)
	var tgt := (a[1] as Vector3).lerp(b[1], f)
	cam.look_at(tgt, Vector3.UP)
