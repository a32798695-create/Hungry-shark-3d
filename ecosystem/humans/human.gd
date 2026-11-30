extends Node3D
## Procedural person: beach-goer, swimmer, sailor or police officer.
## v1.1 outfits: &"fisherman" (rubber bib overalls, boots, cap / beanie) and
## &"scientist" (white lab coat, glasses, badge).
## v1.1 modes (boat crews, the owner controls the transform):
##   &"fish"   holding a rod with a line into the water (bobber), occasional tug
##   &"photo"  camera raised to the face (get_prop_point() = lens position)
##   &"crank"  yanking an outboard starter cord
##   &"scared" flailing / hands on the head on deck (does not run)
##   drop_prop() lets the rod / camera fall into the water.
## Groups: "human", "edible" (kind &"human" or &"police").
## See docs/ARCHITECTURE.md → Human for the public API. Faces -Z, origin at the feet.

const HB := preload("res://ecosystem/humans/human_builder.gd")
const DroppedProp := preload("res://ecosystem/humans/dropped_prop.gd")
const BOAT_MODES: Array[StringName] = [&"stand", &"aim", &"fish", &"photo", &"crank", &"scared"]

const WALK_SPEED := 1.25
const RUN_SPEED := 4.6
const SWIM_SPEED := 0.8
const PANIC_SWIM_SPEED := 1.9
const PANIC_RADIUS := 24.0
const PANIC_SPREAD_RADIUS := 20.0
const SKIN_TONES := [
	Color(0.98, 0.84, 0.72), Color(0.93, 0.76, 0.62), Color(0.86, 0.66, 0.5), Color(0.76, 0.56, 0.4),
	Color(0.62, 0.43, 0.3), Color(0.48, 0.32, 0.22), Color(0.36, 0.24, 0.16), Color(0.95, 0.8, 0.68),
]
const HAIR_COLORS := [
	Color(0.07, 0.05, 0.04), Color(0.22, 0.13, 0.07), Color(0.38, 0.24, 0.12), Color(0.85, 0.7, 0.4),
	Color(0.62, 0.26, 0.1), Color(0.7, 0.7, 0.7), Color(0.95, 0.88, 0.62),
]
const BRIGHT := [
	Color(0.95, 0.2, 0.25), Color(1.0, 0.55, 0.1), Color(1.0, 0.85, 0.15), Color(0.2, 0.75, 0.35),
	Color(0.1, 0.65, 0.85), Color(0.2, 0.3, 0.85), Color(0.65, 0.25, 0.8), Color(1.0, 0.45, 0.65),
	Color(0.1, 0.1, 0.12), Color(0.95, 0.95, 0.95), Color(0.0, 0.55, 0.55),
]

@export var outfit: StringName = &"beach"
@export var initial_mode: StringName = &"walk"
## False → never panics (also implied by mode &"menu").
@export var allow_panic: bool = true
## In &"sit" mode: true = sitting on the sand, false = on a bench / boat seat.
@export var sit_on_ground: bool = false
## 0 = random appearance.
@export var appearance_seed: int = 0

var mode: StringName = &""
var edible: bool = true
var dead: bool = false
## Wander anchor for walk / swim.
var home: Vector3 = Vector3.ZERO
var female: bool = false

var _rng := RandomNumberGenerator.new()
var _skel: Skeleton3D
var _mesh: MeshInstance3D
var _towel: MeshInstance3D
var _scale: float = 1.0
var _cur_rot: Array[Vector3] = []
var _cur_hips := Vector3(0, 0.95, 0)
var _phase: float = 0.0
var _t: float = 0.0
var _speed: float = 0.0
var _target := Vector3.ZERO
var _has_target: bool = false
var _idle_timer: float = 0.0
var _panic: bool = false
var _panic_timer: float = 0.0
var _calm_timer: float = 0.0
var _swim_to_shore: bool = false
var _overboard_timer: float = 0.0
var _player: Node3D
var _check_timer: float = 0.0
var _grab_node: Node3D
var _grab_time: float = 0.0
var _aim_pitch: float = 0.0
var _recoil: float = 0.0
var _variant: int = 0
var _dust_timer: float = 0.0
var _lod_skip: int = 1
var _frame: int = 0
var _anim_accum: float = 0.0
var _lie_arms_up: bool = false
var _lie_knee: bool = false
var _sit_knees_up: bool = false
var _fidget: float = 0.0
var _gear: int = 0
var _rod: Node3D
var _rod_tip: Node3D
var _line: MeshInstance3D
var _bobber: MeshInstance3D
var _camera_prop: Node3D
var _tug: float = 0.0
var _tug_timer: float = 2.0


func _ready() -> void:
	if appearance_seed != 0:
		_rng.seed = appearance_seed
	else:
		_rng.randomize()
	add_to_group(&"human")
	_build_body()
	for i in HB.BONE_NAMES.size():
		_cur_rot.append(Vector3.ZERO)
	home = global_position
	_phase = _rng.randf() * TAU
	_check_timer = _rng.randf() * 0.4
	if not EventBus.human_panicked.is_connected(_on_human_panicked):
		EventBus.human_panicked.connect(_on_human_panicked)
	set_edible(edible)
	set_mode(initial_mode)


func _exit_tree() -> void:
	if EventBus.human_panicked.is_connected(_on_human_panicked):
		EventBus.human_panicked.disconnect(_on_human_panicked)


# ------------------------------------------------------------------ public API

func set_mode(new_mode: StringName) -> void:
	if dead:
		return
	mode = new_mode
	_has_target = false
	_idle_timer = 0.0
	_swim_to_shore = false
	if _towel:
		_towel.visible = mode == &"sunbathe" or (mode == &"sit" and sit_on_ground)
	if mode == &"fish":
		_ensure_rod()
	elif mode == &"photo":
		_ensure_camera()
	if _rod:
		_rod.visible = mode == &"fish"
	if _line:
		_line.visible = mode == &"fish"
		_bobber.visible = mode == &"fish"
	if _camera_prop:
		_camera_prop.visible = mode == &"photo"
	match mode:
		&"panic":
			_panic = true
			_panic_timer = _rng.randf_range(9.0, 14.0)
		&"overboard":
			_overboard_timer = _rng.randf_range(2.0, 3.5)
			_panic = true
			FX.splash(global_position + Vector3(0, 0.3, 0), 0.6)
			Sfx.play(&"splash_small", global_position)
		&"sunbathe":
			_lie_arms_up = _rng.randf() < 0.5
			_lie_knee = _rng.randf() < 0.4
			_snap_to_ground()
		&"sit":
			_sit_knees_up = _rng.randf() < 0.5
			if sit_on_ground:
				_snap_to_ground()
		&"walk", &"menu":
			_panic = false
		&"swim":
			_panic = false
	if mode == &"menu":
		allow_panic = false


func set_edible(enabled: bool) -> void:
	edible = enabled
	if enabled and not dead:
		if not is_in_group(Edibles.GROUP_EDIBLE):
			add_to_group(Edibles.GROUP_EDIBLE)
	elif is_in_group(Edibles.GROUP_EDIBLE):
		remove_from_group(Edibles.GROUP_EDIBLE)


func get_kind() -> StringName:
	return &"police" if outfit == &"police" else &"human"


## Turns the person (yaw only) toward a world position and pitches the aiming arm.
func aim_at(world_pos: Vector3) -> void:
	var d := world_pos - global_position
	var flat := Vector2(d.x, d.z)
	if flat.length() > 0.01:
		var yaw := atan2(-d.x, -d.z)
		global_rotation = Vector3(0, yaw, 0)
	_aim_pitch = clampf(atan2(d.y - 1.4 * _scale, maxf(flat.length(), 0.1)), -1.2, 0.8)


## Optional: kick the arm up after a shot.
func play_shoot_recoil() -> void:
	_recoil = 1.0


func is_panicking() -> bool:
	return _panic


func is_dead() -> bool:
	return dead


## World position of the body centre (hips).
func get_body_center() -> Vector3:
	if _skel == null:
		return global_position + Vector3(0, 0.9, 0)
	return _skel.global_transform * _skel.get_bone_global_pose(HB.B_HIPS).origin


## v1.1: world position of the held prop (camera lens / rod tip), or the head.
func get_prop_point() -> Vector3:
	if _camera_prop and _camera_prop.visible:
		return _camera_prop.global_position + _camera_prop.global_transform.basis.z * -0.06
	if _rod_tip and _rod and _rod.visible:
		return _rod_tip.global_position
	return global_position + Vector3(0, 1.65 * _scale, 0)


func has_prop() -> bool:
	return (_rod != null and _rod.visible) or (_camera_prop != null and _camera_prop.visible)


## v1.1: lets go of the rod / camera: it tumbles into the water and sinks.
func drop_prop() -> void:
	if _rod and _rod.visible:
		_throw_away(_rod, true)
		_rod = null
		_rod_tip = null
	if _line:
		_line.queue_free()
		_bobber.queue_free()
		_line = null
		_bobber = null
	if _camera_prop and _camera_prop.visible:
		_throw_away(_camera_prop, false)
		_camera_prop = null


func _throw_away(prop: Node3D, floats: bool) -> void:
	if not is_inside_tree():
		prop.queue_free()
		return
	var parent: Node = get_tree().current_scene
	if parent == null:
		parent = get_tree().root
	var d := DroppedProp.new()
	d.floats = floats
	parent.add_child(d)
	d.global_transform = prop.global_transform
	prop.reparent(d, true)
	var fwd := -global_transform.basis.z
	d.velocity = fwd * _rng.randf_range(1.0, 2.5) + Vector3.UP * _rng.randf_range(0.8, 2.0)
	d.spin = Vector3(_rng.randf_range(-4.0, 4.0), _rng.randf_range(-2.0, 2.0), _rng.randf_range(-4.0, 4.0))


func _prop_material(c: Color, rough: float = 0.5, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _ensure_rod() -> void:
	if _rod != null or _skel == null:
		return
	var att := BoneAttachment3D.new()
	att.bone_name = "forearm_r"
	_skel.add_child(att)
	_rod = Node3D.new()
	_rod.name = "Rod"
	att.add_child(_rod)
	# Hand position in forearm space; the rod points forward and up when the forearm is level.
	_rod.position = Vector3(0, -0.31, -0.01)
	var y := Vector3(0, -0.77, -0.64).normalized()
	var x := Vector3.RIGHT
	var z := x.cross(y).normalized()
	_rod.basis = Basis(y.cross(z), y, z)
	var blank := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.005
	cm.bottom_radius = 0.014
	cm.height = 2.5
	cm.radial_segments = 6
	cm.rings = 1
	cm.material = _prop_material(Color(0.08, 0.09, 0.1), 0.35)
	blank.mesh = cm
	blank.position = Vector3(0, 1.1, 0)
	blank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rod.add_child(blank)
	var grip := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.02
	gm.bottom_radius = 0.022
	gm.height = 0.34
	gm.radial_segments = 8
	gm.material = _prop_material(Color(0.55, 0.38, 0.22), 0.9)
	grip.mesh = gm
	grip.position = Vector3(0, -0.05, 0)
	_rod.add_child(grip)
	var reel := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.035
	rm.bottom_radius = 0.035
	rm.height = 0.04
	rm.radial_segments = 10
	rm.material = _prop_material(Color(0.75, 0.76, 0.78), 0.3, 0.8)
	reel.mesh = rm
	reel.position = Vector3(0.0, 0.12, 0.04)
	reel.rotation = Vector3(0, 0, PI * 0.5)
	_rod.add_child(reel)
	_rod_tip = Node3D.new()
	_rod_tip.position = Vector3(0, 2.34, 0)
	_rod.add_child(_rod_tip)
	_line = MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.0035
	lm.bottom_radius = 0.0035
	lm.height = 1.0
	lm.radial_segments = 3
	lm.rings = 1
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.9, 0.92, 0.95, 0.7)
	lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.material = lmat
	_line.mesh = lm
	_line.top_level = true
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_line)
	_bobber = MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.045
	bm.height = 0.11
	bm.radial_segments = 8
	bm.rings = 4
	bm.material = _prop_material(Color(0.95, 0.15, 0.1), 0.4)
	_bobber.mesh = bm
	_bobber.top_level = true
	add_child(_bobber)


func _ensure_camera() -> void:
	if _camera_prop != null or _skel == null:
		return
	var att := BoneAttachment3D.new()
	att.bone_name = "head"
	_skel.add_child(att)
	_camera_prop = Node3D.new()
	_camera_prop.name = "PhotoCamera"
	att.add_child(_camera_prop)
	_camera_prop.position = Vector3(0, 0.15, -0.19)
	var body := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = Vector3(0.14, 0.09, 0.07)
	bx.material = _prop_material(Color(0.07, 0.07, 0.08), 0.4)
	body.mesh = bx
	_camera_prop.add_child(body)
	var lens := MeshInstance3D.new()
	var lc := CylinderMesh.new()
	lc.top_radius = 0.032
	lc.bottom_radius = 0.036
	lc.height = 0.09
	lc.radial_segments = 12
	lc.material = _prop_material(Color(0.12, 0.12, 0.13), 0.25, 0.6)
	lens.mesh = lc
	lens.rotation = Vector3(PI * 0.5, 0, 0)
	lens.position = Vector3(0.01, -0.005, -0.075)
	_camera_prop.add_child(lens)
	var flash := MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(0.05, 0.03, 0.02)
	fb.material = _prop_material(Color(0.85, 0.85, 0.8), 0.2)
	flash.mesh = fb
	flash.position = Vector3(-0.04, 0.06, -0.01)
	_camera_prop.add_child(flash)


func _update_line(delta: float) -> void:
	if _line == null or not _line.visible or _rod_tip == null:
		return
	var tip := _rod_tip.global_position
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var wp := tip + fwd * 0.9 + Vector3(sin(_t * 0.7 + _phase) * 0.15, 0.0, 0.0)
	var wy := WorldInfo.get_water_height(wp.x, wp.z)
	wp.y = wy - 0.02 - _tug * 0.12
	_bobber.global_position = wp + Vector3(0, 0.03, 0)
	var d := wp - tip
	var length := d.length()
	if length < 0.05:
		return
	var yv := d / length
	var xv := yv.cross(Vector3.FORWARD if absf(yv.z) < 0.9 else Vector3.RIGHT).normalized()
	var zv := xv.cross(yv).normalized()
	_line.global_transform = Transform3D(Basis(xv, yv * length, zv), tip + d * 0.5)


# ------------------------------------------------------------------ appearance

func _build_body() -> void:
	var police := outfit == &"police"
	var sailor := outfit == &"sailor"
	var fisher := outfit == &"fisherman"
	var scientist := outfit == &"scientist"
	female = _rng.randf() < (0.25 if (police or sailor or fisher) else 0.5)
	var hair := HB.HAIR_SHORT
	if female:
		hair = [HB.HAIR_LONG, HB.HAIR_BUN, HB.HAIR_PONY, HB.HAIR_CURLY, HB.HAIR_SHORT][_rng.randi() % 5]
	else:
		hair = [HB.HAIR_SHORT, HB.HAIR_SHORT, HB.HAIR_NONE, HB.HAIR_CURLY][_rng.randi() % 4]
	var hat := HB.HAT_NONE
	var glasses := false
	match outfit:
		&"police":
			hat = HB.HAT_POLICE
			glasses = _rng.randf() < 0.35
			if hair == HB.HAIR_LONG:
				hair = HB.HAIR_BUN
		&"sailor":
			hat = HB.HAT_SAILOR if _rng.randf() < 0.7 else HB.HAT_CAP
			glasses = _rng.randf() < 0.3
		&"swimmer":
			hat = HB.HAT_SWIMCAP if _rng.randf() < 0.35 else HB.HAT_NONE
		&"fisherman":
			var rh := _rng.randf()
			hat = HB.HAT_BEANIE if rh < 0.5 else (HB.HAT_CAP if rh < 0.88 else HB.HAT_NONE)
			glasses = _rng.randf() < 0.15
			_gear = HB.GEAR_FISHERMAN
		&"scientist":
			hat = HB.HAT_CAP if _rng.randf() < 0.15 else HB.HAT_NONE
			glasses = true
			_gear = HB.GEAR_SCIENTIST
		_:
			var r := _rng.randf()
			hat = HB.HAT_SUN if r < 0.18 else (HB.HAT_CAP if r < 0.33 else HB.HAT_NONE)
			glasses = _rng.randf() < 0.4
	if hat == HB.HAT_SWIMCAP or hat == HB.HAT_POLICE or hat == HB.HAT_SAILOR or hat == HB.HAT_BEANIE:
		if hair == HB.HAIR_CURLY or hair == HB.HAIR_LONG:
			hair = HB.HAIR_SHORT

	_skel = HB.create_skeleton(female)
	_scale = _rng.randf_range(0.92, 1.07) * (0.95 if female else 1.0)
	_skel.scale = Vector3.ONE * _scale
	add_child(_skel)
	_mesh = MeshInstance3D.new()
	_mesh.mesh = HB.get_mesh(female, hair, hat, glasses, police, _gear)
	_mesh.material_override = HB.get_material()
	_mesh.visibility_range_end = 170.0
	_mesh.visibility_range_end_margin = 10.0
	_skel.add_child(_mesh)
	_mesh.skin = _skel.create_skin_from_rest_transforms()

	var skin: Color = SKIN_TONES[_rng.randi() % SKIN_TONES.size()]
	var hair_c: Color = HAIR_COLORS[_rng.randi() % HAIR_COLORS.size()]
	var top_c: Color = BRIGHT[_rng.randi() % BRIGHT.size()]
	var bot_c: Color = BRIGHT[_rng.randi() % BRIGHT.size()]
	var hat_c: Color = [Color(0.95, 0.88, 0.65), Color(0.95, 0.95, 0.95), top_c, Color(0.9, 0.3, 0.2)][_rng.randi() % 4]
	var top_mask := 0
	var bot_mask := HB.M_TRUNKS
	var top_pat := 0.0
	var bot_pat := 0.0
	var accent := Color(0.95, 0.78, 0.2)
	var shoe := Color(0.08, 0.08, 0.1)
	match outfit:
		&"fisherman":
			top_c = [Color(0.12, 0.16, 0.3), Color(0.42, 0.42, 0.44), Color(0.55, 0.12, 0.1), Color(0.18, 0.3, 0.2)][_rng.randi() % 4] as Color
			top_pat = 1.0 if _rng.randf() < 0.25 else 0.0
			bot_c = [Color(0.96, 0.72, 0.08), Color(0.95, 0.42, 0.08), Color(0.24, 0.38, 0.2), Color(0.1, 0.18, 0.35)][_rng.randi() % 4] as Color
			hat_c = [Color(0.75, 0.12, 0.1), Color(0.1, 0.14, 0.3), Color(0.95, 0.45, 0.1), Color(0.35, 0.35, 0.37)][_rng.randi() % 4] as Color
			shoe = [Color(0.07, 0.17, 0.09), Color(0.05, 0.05, 0.05), Color(0.12, 0.1, 0.06)][_rng.randi() % 3] as Color
			accent = bot_c.darkened(0.35)
			top_mask = (1 << HB.Z_UARM) | (1 << HB.Z_FARM) | (1 << HB.Z_SHOULDERS)
			bot_mask = HB.M_TROUSERS | (1 << HB.Z_CHEST) | (1 << HB.Z_ABDOMEN)
		&"scientist":
			top_c = Color(0.94, 0.95, 0.96)
			bot_c = [Color(0.2, 0.22, 0.26), Color(0.16, 0.24, 0.42), Color(0.55, 0.5, 0.38)][_rng.randi() % 3] as Color
			hat_c = Color(0.1, 0.3, 0.55)
			accent = Color(0.15, 0.45, 0.85)
			shoe = Color(0.12, 0.1, 0.09)
			top_mask = HB.M_LONGSLEEVE
			bot_mask = HB.M_TROUSERS
		&"police":
			var navy := Color(0.08, 0.13, 0.32)
			top_c = Color(0.42, 0.6, 0.85) if _rng.randf() < 0.5 else navy
			bot_c = navy
			hat_c = navy
			top_mask = HB.M_LONGSLEEVE if _rng.randf() < 0.5 else HB.M_TSHIRT
			bot_mask = HB.M_TROUSERS
		&"sailor":
			top_c = Color(0.12, 0.18, 0.45)
			top_pat = 1.0
			bot_c = [Color(0.1, 0.14, 0.35), Color(0.92, 0.9, 0.82)][_rng.randi() % 2]
			hat_c = Color(0.97, 0.97, 0.97)
			top_mask = HB.M_TSHIRT
			bot_mask = HB.M_SHORTS
		&"swimmer":
			if female:
				top_mask = HB.M_ONEPIECE_TOP if _rng.randf() < 0.5 else HB.M_BIKINI_TOP
				bot_mask = HB.M_BIKINI_BOTTOM
				if top_mask == HB.M_ONEPIECE_TOP:
					bot_c = top_c
			else:
				bot_mask = HB.M_TRUNKS
			hat_c = top_c
		_:
			if female:
				var r2 := _rng.randf()
				if r2 < 0.45:
					top_mask = HB.M_BIKINI_TOP
					bot_mask = HB.M_BIKINI_BOTTOM
				elif r2 < 0.7:
					top_mask = HB.M_ONEPIECE_TOP
					bot_mask = HB.M_BIKINI_BOTTOM
					bot_c = top_c
				else:
					top_mask = HB.M_TANK if _rng.randf() < 0.5 else HB.M_TSHIRT
					bot_mask = HB.M_SHORTS
			else:
				var r3 := _rng.randf()
				if r3 < 0.5:
					bot_mask = HB.M_TRUNKS if _rng.randf() < 0.5 else HB.M_SHORTS
				else:
					top_mask = HB.M_TSHIRT if _rng.randf() < 0.6 else HB.M_TANK
					bot_mask = HB.M_SHORTS
			var pr := _rng.randf()
			top_pat = 0.0 if pr < 0.6 else (1.0 if pr < 0.75 else (2.0 if pr < 0.88 else 3.0))
			bot_pat = 3.0 if _rng.randf() < 0.2 else 0.0
	_mesh.set_instance_shader_parameter(&"skin_color", skin)
	_mesh.set_instance_shader_parameter(&"hair_color", hair_c)
	_mesh.set_instance_shader_parameter(&"top_color", top_c)
	_mesh.set_instance_shader_parameter(&"bottom_color", bot_c)
	_mesh.set_instance_shader_parameter(&"hat_color", hat_c)
	_mesh.set_instance_shader_parameter(&"accent_color", accent)
	_mesh.set_instance_shader_parameter(&"shoe_color", shoe)
	_mesh.set_instance_shader_parameter(&"top_mask", float(top_mask))
	_mesh.set_instance_shader_parameter(&"bottom_mask", float(bot_mask))
	_mesh.set_instance_shader_parameter(&"top_pattern", top_pat)
	_mesh.set_instance_shader_parameter(&"bottom_pattern", bot_pat)

	# beach towel (sunbathing / sitting on the sand)
	_towel = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.85, 1.95)
	_towel.mesh = pm
	var tm := StandardMaterial3D.new()
	var tex := GradientTexture2D.new()
	var grad := Gradient.new()
	var c1: Color = BRIGHT[_rng.randi() % BRIGHT.size()]
	var c2: Color = Color(0.97, 0.97, 0.95)
	grad.offsets = PackedFloat32Array([0.0, 0.2, 0.2, 0.4, 0.4, 0.6, 0.6, 0.8, 0.8, 1.0])
	grad.colors = PackedColorArray([c1, c1, c2, c2, c1, c1, c2, c2, c1, c1])
	tex.gradient = grad
	tex.width = 64
	tex.height = 4
	tm.albedo_texture = tex
	tm.roughness = 0.95
	_towel.material_override = tm
	_towel.position = Vector3(0, 0.02, -0.1)
	_towel.visible = false
	_towel.visibility_range_end = 120.0
	_towel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_towel)


func _snap_to_ground() -> void:
	if not is_inside_tree():
		return
	var p := global_position
	p.y = WorldInfo.get_terrain_height(p.x, p.z)
	global_position = p


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if _skel == null:
		return
	_t += delta
	_frame += 1
	if dead:
		if _grab_node != null:
			_update_grabbed(delta)
		return
	_update_lod()
	_think(delta)
	if mode == &"fish":
		_tug_timer -= delta
		if _tug_timer <= 0.0:
			_tug_timer = _rng.randf_range(2.5, 7.0)
			_tug = 1.0
		_tug = maxf(_tug - delta * 2.5, 0.0)
		_update_line(delta)
	_anim_accum += delta
	if _frame % _lod_skip == 0:
		_animate(minf(_anim_accum, 0.25))
		_anim_accum = 0.0


func _update_lod() -> void:
	if _frame % 20 != 0:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		_lod_skip = 1
		return
	var d := cam.global_position.distance_to(global_position)
	_lod_skip = 1 if d < 45.0 else (3 if d < 100.0 else 8)


func _think(delta: float) -> void:
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = 0.3
		_check_for_shark()
	match mode:
		&"walk", &"menu":
			_do_walk(delta)
		&"panic":
			_do_panic(delta)
		&"swim":
			_do_swim(delta)
		&"overboard":
			_do_overboard(delta)
		&"sunbathe", &"sit":
			_fidget += delta
		_:
			pass # stand / aim / sit on boats: owner controls the transform
	_recoil = maxf(_recoil - delta * 6.0, 0.0)


func _check_for_shark() -> void:
	if not allow_panic or _panic or mode == &"menu" or BOAT_MODES.has(mode):
		return
	if not is_inside_tree():
		return
	if not is_instance_valid(_player):
		_player = Edibles.get_player(get_tree())
		if _player == null:
			return
	var pp := _player.global_position
	var dist := pp.distance_to(global_position)
	if dist > PANIC_RADIUS * 1.5:
		return
	var visible_shark := pp.y > WorldInfo.WATER_LEVEL - 2.6
	if _player.has_method("is_airborne") and _player.is_airborne():
		visible_shark = true
	if _player.has_method("is_on_land") and _player.is_on_land():
		visible_shark = true
	var radius := PANIC_RADIUS * (1.4 if pp.y > WorldInfo.WATER_LEVEL else 1.0)
	if visible_shark and dist < radius:
		_start_panic(true)


func _start_panic(scream: bool) -> void:
	if _panic or dead or not allow_panic:
		return
	if BOAT_MODES.has(mode) or (mode == &"sit" and not sit_on_ground):
		return # on a boat — the boat module decides
	var in_water := WorldInfo.get_depth(global_position.x, global_position.z) > 0.9 or mode == &"swim"
	if scream:
		Sfx.play(&"scream", global_position + Vector3(0, 1.5, 0), 0.0, _rng.randf_range(0.85, 1.25))
	EventBus.human_panicked.emit(global_position)
	if in_water:
		mode = &"swim"
		_panic = true
		_swim_to_shore = true
		_has_target = false
	else:
		set_mode(&"panic")


func _on_human_panicked(pos: Vector3) -> void:
	if _panic or dead or not allow_panic or mode == &"menu":
		return
	if not is_inside_tree() or pos.distance_to(global_position) > PANIC_SPREAD_RADIUS or pos.distance_to(global_position) < 0.01:
		return
	var delay := _rng.randf_range(0.25, 0.9)
	var scream := _rng.randf() < 0.45
	get_tree().create_timer(delay).timeout.connect(_delayed_panic.bind(scream))


func _delayed_panic(scream: bool) -> void:
	if not dead and is_inside_tree():
		_start_panic(scream)


# ------------------------------------------------------------------ movement modes

func _do_walk(delta: float) -> void:
	if not _has_target:
		_idle_timer -= delta
		_speed = move_toward(_speed, 0.0, delta * 3.0)
		if _idle_timer <= 0.0:
			_choose_walk_target()
		return
	var to := _target - global_position
	to.y = 0.0
	if to.length() < 0.6:
		_has_target = false
		_idle_timer = _rng.randf_range(2.0, 7.0)
		return
	_speed = move_toward(_speed, WALK_SPEED, delta * 2.0)
	_move_on_ground(to.normalized(), _speed, delta)
	if WorldInfo.get_depth(global_position.x, global_position.z) > 1.0:
		home = global_position
		set_mode(&"swim")


func _choose_walk_target() -> void:
	var x := clampf(home.x + _rng.randf_range(-35.0, 35.0), WorldInfo.WORLD_MIN.x + 10.0, WorldInfo.WORLD_MAX.x - 10.0)
	var d := _rng.randf_range(-55.0, -6.0)
	if mode != &"menu" and _rng.randf() < 0.12:
		d = _rng.randf_range(6.0, 16.0) # go for a swim
	_target = Vector3(x, 0, WorldInfo.get_shore_z(x) + d)
	_has_target = true


func _move_on_ground(dir: Vector3, speed: float, delta: float) -> void:
	var p := global_position + dir * speed * delta
	p = WorldInfo.clamp_to_world(p)
	p.y = WorldInfo.get_terrain_height(p.x, p.z)
	global_position = p
	var yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 7.0, 0.0, 1.0))
	rotation.x = 0.0
	rotation.z = 0.0


func _do_panic(delta: float) -> void:
	_panic_timer -= delta
	if not _has_target:
		var away_x := 0.0
		if is_instance_valid(_player):
			away_x = signf(global_position.x - _player.global_position.x) * _rng.randf_range(4.0, 14.0)
		var x := clampf(global_position.x + away_x + _rng.randf_range(-6.0, 6.0), WorldInfo.WORLD_MIN.x + 5.0, WorldInfo.WORLD_MAX.x - 5.0)
		_target = Vector3(x, 0, WorldInfo.get_shore_z(x) + _rng.randf_range(-80.0, -48.0))
		_has_target = true
		_calm_timer = 0.0
	var to := _target - global_position
	to.y = 0.0
	if to.length() > 1.0 and _panic_timer > 0.0:
		_speed = move_toward(_speed, RUN_SPEED, delta * 8.0)
		_move_on_ground(to.normalized(), _speed, delta)
		_dust_timer -= delta
		if _dust_timer <= 0.0:
			_dust_timer = 0.35
			if WorldInfo.get_depth(global_position.x, global_position.z) < 0.0:
				FX.sand_puff(global_position, 0.25)
			else:
				FX.splash(global_position + Vector3(0, 0.1, 0), 0.25)
	else:
		_speed = move_toward(_speed, 0.0, delta * 6.0)
		_calm_timer += delta
		# look back at the sea, then calm down
		if is_instance_valid(_player):
			var d2 := _player.global_position - global_position
			rotation.y = lerp_angle(rotation.y, atan2(-d2.x, -d2.z), clampf(delta * 3.0, 0.0, 1.0))
		if _calm_timer > 6.0:
			_panic = false
			home = global_position
			set_mode(&"walk")


func _do_swim(delta: float) -> void:
	var p := global_position
	if _swim_to_shore:
		var sx := p.x
		_target = Vector3(sx, 0, WorldInfo.get_shore_z(sx) - 3.0)
		_has_target = true
	elif not _has_target or Vector2(p.x - _target.x, p.z - _target.z).length() < 1.0:
		var t := WorldInfo.random_water_point_near(home, 10.0, _rng, 0.5, 0.0)
		var tx := t.x
		var tz := clampf(t.z, WorldInfo.get_shore_z(tx) + 4.0, WorldInfo.get_shore_z(tx) + 32.0)
		_target = Vector3(tx, 0, tz)
		_has_target = true
	var to := _target - p
	to.y = 0.0
	var spd := PANIC_SWIM_SPEED if _swim_to_shore else SWIM_SPEED
	_speed = move_toward(_speed, spd, delta * 2.0)
	var dir := to.normalized() if to.length() > 0.01 else Vector3.FORWARD
	p += dir * _speed * delta
	p = WorldInfo.clamp_to_world(p)
	var depth := WorldInfo.get_depth(p.x, p.z)
	var water_y := WorldInfo.get_water_height(p.x, p.z)
	p.y = lerpf(p.y, water_y - 0.12, clampf(delta * 4.0, 0.0, 1.0))
	global_position = p
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 4.0, 0.0, 1.0))
	if depth < 0.85:
		# reached standing depth
		var g := p
		g.y = WorldInfo.get_terrain_height(p.x, p.z)
		global_position = g
		if _swim_to_shore or _panic:
			_swim_to_shore = false
			set_mode(&"panic")
		else:
			home = Vector3(p.x, 0, WorldInfo.get_shore_z(p.x) - 20.0)
			set_mode(&"walk")


func _do_overboard(delta: float) -> void:
	var p := global_position
	var water_y := WorldInfo.get_water_height(p.x, p.z)
	p.y = lerpf(p.y, water_y - 1.32 * _scale, clampf(delta * 3.0, 0.0, 1.0))
	global_position = p
	rotation.x = 0.0
	rotation.z = 0.0
	_overboard_timer -= delta
	if _overboard_timer <= 0.0:
		mode = &"swim"
		_swim_to_shore = true
		_has_target = false


func _update_grabbed(delta: float) -> void:
	_grab_time += delta
	if not is_instance_valid(_grab_node) or _grab_time > 1.6:
		var p := get_body_center()
		FX.blood(p, 1.2)
		_grab_node = null
		queue_free()
		return
	var hips_local := _skel.get_bone_global_pose(HB.B_HIPS).origin * _scale
	var b := _grab_node.global_transform.basis.orthonormalized() * Basis(Vector3.UP, PI * 0.5)
	global_transform = Transform3D(b, _grab_node.global_position - b * hips_local)
	_animate_struggle(delta)
	if fmod(_grab_time, 0.4) < delta:
		FX.blood(get_body_center(), 0.4)


# ------------------------------------------------------------------ edible contract

func edible_query(center: Vector3, radius: float) -> Array:
	if dead or not edible:
		return []
	var c := get_body_center()
	if c.distance_to(center) <= radius + 0.35:
		return [{"provider": self, "id": 0, "position": c, "size": float(Edibles.nutrition(get_kind())["size"]), "kind": get_kind()}]
	return []


func edible_consume(_id: int, eater: Node3D) -> Dictionary:
	if dead or not edible:
		return {}
	var c := get_body_center()
	var res := Edibles.make_result(get_kind(), c)
	dead = true
	remove_from_group(Edibles.GROUP_EDIBLE)
	remove_from_group(&"human")
	Sfx.play(&"scream", c, 2.0, _rng.randf_range(1.0, 1.3))
	FX.blood(c, 1.0)
	if _towel:
		_towel.visible = false
	var mouth: Node3D = null
	if is_instance_valid(eater) and eater.has_method("get_mouth_node"):
		mouth = eater.get_mouth_node() as Node3D
	if mouth != null:
		_grab_node = mouth
		_grab_time = 0.0
	else:
		queue_free()
	return res


# ------------------------------------------------------------------ animation

func _animate(delta: float) -> void:
	var tgt: Array[Vector3] = []
	for i in HB.BONE_NAMES.size():
		tgt.append(Vector3.ZERO)
	var hips := Vector3(0, 0.95, 0)
	var t := _t
	match mode:
		&"walk", &"menu", &"panic":
			if _speed > 0.1:
				var running := _speed > 2.5
				_phase += delta * _speed * (2.6 if running else 3.6)
				var ph := _phase
				var amp := 0.85 if running else 0.48
				tgt[HB.B_THIGH_L].x = sin(ph) * amp
				tgt[HB.B_THIGH_R].x = -sin(ph) * amp
				tgt[HB.B_SHIN_L].x = -maxf(0.0, cos(ph)) * (1.4 if running else 0.75) - 0.05
				tgt[HB.B_SHIN_R].x = -maxf(0.0, -cos(ph)) * (1.4 if running else 0.75) - 0.05
				hips.y = 0.95 - 0.02 + absf(cos(ph)) * (0.05 if running else 0.025)
				tgt[HB.B_HIPS].y = -sin(ph) * 0.08
				tgt[HB.B_CHEST].y = sin(ph) * 0.14
				tgt[HB.B_CHEST].x = -0.22 if running else -0.03
				if _panic and running:
					# arms up, flailing
					var f := t * 14.0
					tgt[HB.B_UARM_L] = Vector3(0.4 + sin(f) * 0.4, 0, -2.5 + sin(f * 1.1) * 0.25)
					tgt[HB.B_UARM_R] = Vector3(0.4 + cos(f) * 0.4, 0, 2.5 + cos(f * 0.9) * 0.25)
					tgt[HB.B_FARM_L].x = 0.6 + sin(f * 1.3) * 0.4
					tgt[HB.B_FARM_R].x = 0.6 + cos(f * 1.2) * 0.4
					tgt[HB.B_HEAD].x = 0.2
				else:
					tgt[HB.B_UARM_L] = Vector3(-sin(ph) * amp * 0.8, 0, -0.08)
					tgt[HB.B_UARM_R] = Vector3(sin(ph) * amp * 0.8, 0, 0.08)
					tgt[HB.B_FARM_L].x = 0.25 + (0.9 if running else 0.1)
					tgt[HB.B_FARM_R].x = 0.25 + (0.9 if running else 0.1)
			else:
				_idle_pose(tgt, t)
				if _panic:
					# terrified: hands to the head
					tgt[HB.B_UARM_L] = Vector3(1.4, 0, -0.9)
					tgt[HB.B_UARM_R] = Vector3(1.4, 0, 0.9)
					tgt[HB.B_FARM_L].x = 2.0
					tgt[HB.B_FARM_R].x = 2.0
				hips.y = 0.95 + sin(t * 1.6) * 0.004
		&"swim":
			var stroke := 6.0 if _swim_to_shore else 3.2
			_phase += delta * stroke
			var ph2 := _phase
			hips = Vector3(0, 0.05, 0)
			tgt[HB.B_HIPS].x = -PI * 0.5 + 0.12
			tgt[HB.B_HIPS].z = sin(ph2) * 0.15
			tgt[HB.B_UARM_L] = Vector3(fposmod(ph2, TAU), 0, -0.25)
			tgt[HB.B_UARM_R] = Vector3(fposmod(ph2 + PI, TAU), 0, 0.25)
			tgt[HB.B_FARM_L].x = 0.3
			tgt[HB.B_FARM_R].x = 0.3
			tgt[HB.B_THIGH_L].x = sin(ph2 * 2.3) * 0.3
			tgt[HB.B_THIGH_R].x = -sin(ph2 * 2.3) * 0.3
			tgt[HB.B_SHIN_L].x = -0.15
			tgt[HB.B_SHIN_R].x = -0.15
			tgt[HB.B_HEAD] = Vector3(0.7, sin(ph2 * 0.5) * 0.5, 0)
		&"overboard":
			_flail_pose(tgt, t, 1.0)
			hips = Vector3(0, 0.95, 0)
		&"sunbathe":
			hips = Vector3(0, 0.11, 0)
			tgt[HB.B_HIPS].x = PI * 0.5
			tgt[HB.B_HEAD].x = -0.25
			if _lie_arms_up:
				tgt[HB.B_UARM_L] = Vector3(2.85, 0, -0.45)
				tgt[HB.B_UARM_R] = Vector3(2.85, 0, 0.45)
				tgt[HB.B_FARM_L].x = 1.9
				tgt[HB.B_FARM_R].x = 1.9
			else:
				tgt[HB.B_UARM_L] = Vector3(0.05, 0, -0.2)
				tgt[HB.B_UARM_R] = Vector3(0.05, 0, 0.2)
			if _lie_knee:
				var k := 0.6 + sin(t * 0.4) * 0.15
				tgt[HB.B_THIGH_R].x = k
				tgt[HB.B_SHIN_R].x = -k * 2.0
			tgt[HB.B_THIGH_L].z = -0.06
			tgt[HB.B_THIGH_R].z = 0.06
			tgt[HB.B_CHEST].x = sin(t * 1.3) * 0.015
			# occasional fidget: lift a foot
			tgt[HB.B_THIGH_L].x = maxf(0.0, sin(_fidget * 0.3) - 0.9) * 3.0
		&"sit":
			if sit_on_ground:
				hips = Vector3(0, 0.13, 0)
				if _sit_knees_up:
					tgt[HB.B_THIGH_L].x = 0.9
					tgt[HB.B_THIGH_R].x = 0.9
					tgt[HB.B_SHIN_L].x = -1.7
					tgt[HB.B_SHIN_R].x = -1.7
					tgt[HB.B_UARM_L] = Vector3(0.9, 0, 0.15)
					tgt[HB.B_UARM_R] = Vector3(0.9, 0, -0.15)
					tgt[HB.B_FARM_L].x = 0.9
					tgt[HB.B_FARM_R].x = 0.9
				else:
					tgt[HB.B_THIGH_L].x = 1.45
					tgt[HB.B_THIGH_R].x = 1.45
					tgt[HB.B_SHIN_L].x = -0.15
					tgt[HB.B_SHIN_R].x = -0.15
					tgt[HB.B_UARM_L] = Vector3(-0.55, 0, -0.3)
					tgt[HB.B_UARM_R] = Vector3(-0.55, 0, 0.3)
					tgt[HB.B_CHEST].x = 0.18
			else:
				hips = Vector3(0, 0.5, 0)
				tgt[HB.B_THIGH_L].x = 1.5
				tgt[HB.B_THIGH_R].x = 1.5
				tgt[HB.B_SHIN_L].x = -1.5
				tgt[HB.B_SHIN_R].x = -1.5
				tgt[HB.B_UARM_L] = Vector3(0.35, 0, -0.05)
				tgt[HB.B_UARM_R] = Vector3(0.35, 0, 0.05)
				tgt[HB.B_FARM_L].x = 0.9
				tgt[HB.B_FARM_R].x = 0.9
			tgt[HB.B_HEAD].y = sin(t * 0.3 + _phase) * 0.4
		&"fish":
			_idle_pose(tgt, t)
			var tug := _tug * _tug
			tgt[HB.B_UARM_R] = Vector3(0.85 + tug * 0.45, 0, 0.12)
			tgt[HB.B_FARM_R].x = 0.65 + tug * 0.2
			tgt[HB.B_UARM_L] = Vector3(0.75 + tug * 0.35, 0, -0.42)
			tgt[HB.B_FARM_L].x = 0.95
			tgt[HB.B_CHEST].x = 0.08 - tug * 0.1
			tgt[HB.B_HEAD].x = 0.3
			tgt[HB.B_THIGH_L].x = 0.12
			tgt[HB.B_SHIN_L].x = -0.12
		&"photo":
			_idle_pose(tgt, t)
			tgt[HB.B_UARM_R] = Vector3(1.05, 0, 0.55)
			tgt[HB.B_FARM_R].x = 1.75
			tgt[HB.B_UARM_L] = Vector3(1.05, 0, -0.55)
			tgt[HB.B_FARM_L].x = 1.75
			tgt[HB.B_HEAD] = Vector3(-0.05, 0, 0)
			tgt[HB.B_CHEST].x = -0.05
		&"crank":
			# yank the starter cord: quick pull back, slow return
			var cyc := fmod(t * 0.95 + _phase, 1.0)
			var pull := smoothstep(0.0, 0.18, cyc) * (1.0 - smoothstep(0.35, 1.0, cyc))
			tgt[HB.B_CHEST].x = 0.45 - pull * 0.3
			tgt[HB.B_CHEST].y = -pull * 0.35
			tgt[HB.B_UARM_R] = Vector3(0.9 - pull * 1.6, 0, 0.15 + pull * 0.35)
			tgt[HB.B_FARM_R].x = 0.3 + pull * 0.9
			tgt[HB.B_UARM_L] = Vector3(0.6, 0, -0.25)
			tgt[HB.B_FARM_L].x = 0.6
			tgt[HB.B_THIGH_L].x = 0.35
			tgt[HB.B_SHIN_L].x = -0.5
			tgt[HB.B_THIGH_R].x = -0.15
			tgt[HB.B_HEAD].x = 0.35
			hips.y = 0.9
		&"scared":
			_flail_pose(tgt, t, 1.3)
			tgt[HB.B_THIGH_L].x = 0.1 + 0.15 * sin(t * 9.0)
			tgt[HB.B_THIGH_R].x = 0.1 - 0.15 * sin(t * 9.0)
			tgt[HB.B_SHIN_L].x = -0.2
			tgt[HB.B_SHIN_R].x = -0.2
			tgt[HB.B_HEAD].y = sin(t * 2.3 + _phase) * 0.6
			hips.y = 0.95 + absf(sin(t * 6.0)) * 0.05
		&"aim":
			_idle_pose(tgt, t)
			var kick := _recoil * 0.35
			tgt[HB.B_UARM_R] = Vector3(1.5 + _aim_pitch + kick, 0, -0.08)
			tgt[HB.B_FARM_R].x = 0.05
			tgt[HB.B_UARM_L] = Vector3(1.35 + _aim_pitch + kick, 0, 0.42)
			tgt[HB.B_FARM_L].x = 0.3
			tgt[HB.B_HEAD].x = -_aim_pitch * 0.5
			tgt[HB.B_THIGH_L].x = 0.15
			tgt[HB.B_SHIN_L].x = -0.15
			tgt[HB.B_THIGH_R].x = -0.15
		_:
			_idle_pose(tgt, t)
	_apply_pose(tgt, hips, delta)


func _idle_pose(tgt: Array[Vector3], t: float) -> void:
	var br := sin(t * 1.7 + _phase) * 0.02
	tgt[HB.B_CHEST].x = br
	tgt[HB.B_UARM_L] = Vector3(br, 0, -0.1)
	tgt[HB.B_UARM_R] = Vector3(-br, 0, 0.1)
	tgt[HB.B_FARM_L].x = 0.15
	tgt[HB.B_FARM_R].x = 0.15
	tgt[HB.B_HEAD].y = sin(t * 0.35 + _phase) * 0.35
	tgt[HB.B_HIPS].z = sin(t * 0.5 + _phase) * 0.02


func _flail_pose(tgt: Array[Vector3], t: float, intensity: float) -> void:
	var f := t * 9.0 * intensity
	tgt[HB.B_UARM_L] = Vector3(0.5 * sin(f * 1.2), 0, -1.9 - 0.6 * sin(f))
	tgt[HB.B_UARM_R] = Vector3(0.5 * cos(f * 1.1), 0, 1.9 + 0.6 * sin(f + 1.3))
	tgt[HB.B_FARM_L].x = 0.6 + 0.5 * sin(f * 1.4)
	tgt[HB.B_FARM_R].x = 0.6 + 0.5 * cos(f * 1.3)
	tgt[HB.B_THIGH_L].x = 0.6 + 0.4 * sin(f * 0.8)
	tgt[HB.B_THIGH_R].x = 0.6 + 0.4 * sin(f * 0.8 + PI)
	tgt[HB.B_SHIN_L].x = -0.9 - 0.4 * cos(f * 0.8)
	tgt[HB.B_SHIN_R].x = -0.9 - 0.4 * cos(f * 0.8 + PI)
	tgt[HB.B_HEAD].x = 0.35 + 0.1 * sin(f * 0.7)
	tgt[HB.B_CHEST].z = 0.08 * sin(f * 0.5)


func _animate_struggle(delta: float) -> void:
	var tgt: Array[Vector3] = []
	for i in HB.BONE_NAMES.size():
		tgt.append(Vector3.ZERO)
	_flail_pose(tgt, _t, 1.8)
	tgt[HB.B_HIPS].x = -0.6
	_apply_pose(tgt, Vector3(0, 0.95, 0), delta)


func _apply_pose(tgt: Array[Vector3], hips: Vector3, delta: float) -> void:
	var k := clampf(delta * 10.0, 0.0, 1.0)
	for i in tgt.size():
		var cur: Vector3 = _cur_rot[i]
		var want: Vector3 = tgt[i]
		# wrap-aware blend for the continuously rotating swim stroke
		var blended := Vector3(
			cur.x + wrapf(want.x - cur.x, -PI, PI) * k,
			cur.y + wrapf(want.y - cur.y, -PI, PI) * k,
			cur.z + wrapf(want.z - cur.z, -PI, PI) * k)
		_cur_rot[i] = blended
		_skel.set_bone_pose_rotation(i, Quaternion.from_euler(blended))
	_cur_hips = _cur_hips.lerp(hips, k)
	_skel.set_bone_pose_position(HB.B_HIPS, _cur_hips)
