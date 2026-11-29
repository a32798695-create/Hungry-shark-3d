extends Node3D
## Self-contained gameplay test: simple seabed from WorldInfo, flat water, dummy prey
## school + dummy damageable, the real shark / camera / HUD, and a scripted input timeline.
## Env: M2_PHASE = swim (default) | beach | frenzy | hud ; M2_LOG=1 prints state every 0.5 s.

const SharkScene = preload("res://player/shark.tscn")
const CameraScene = preload("res://player/shark_camera.tscn")
const HudScene = preload("res://ui/hud.tscn")


class DummySchool extends Node3D:
	var fish: Array[Vector3] = []
	var mm: MultiMeshInstance3D
	func _ready() -> void:
		add_to_group(&"edible")
		mm = MultiMeshInstance3D.new()
		var m := MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		var sm := SphereMesh.new()
		sm.radius = 0.25
		sm.height = 0.35
		m.mesh = sm
		m.instance_count = fish.size()
		mm.multimesh = m
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.8, 0.2)
		mm.material_override = mat
		add_child(mm)
		_refresh()
	func _refresh() -> void:
		mm.multimesh.instance_count = fish.size()
		for i in fish.size():
			mm.multimesh.set_instance_transform(i, Transform3D(Basis(), fish[i]))
	func edible_query(center: Vector3, radius: float) -> Array:
		var out: Array = []
		for i in fish.size():
			if fish[i].distance_to(center) <= radius:
				out.append({"provider": self, "id": i, "position": fish[i], "size": 0.4, "kind": &"fish"})
		return out
	func edible_consume(id: int, _eater: Node3D) -> Dictionary:
		if id < 0 or id >= fish.size() or fish[id].y < -900.0:
			return {}
		var p := fish[id]
		fish[id] = Vector3(0, -1000, 0)
		_refresh()
		return Edibles.make_result(&"fish", p)


class DummyTarget extends MeshInstance3D:
	var hp := 100.0
	func _ready() -> void:
		add_to_group(&"damageable")
		var bm := BoxMesh.new()
		bm.size = Vector3(1.5, 1.5, 1.5)
		mesh = bm
	func apply_damage(amount: float, _source: Node = null, _hit: Vector3 = Vector3.ZERO) -> void:
		hp -= amount
		print("[test] target damaged ", amount, " hp=", hp)
	func get_hit_radius() -> float:
		return 1.0


var shark: CharacterBody3D
var cam: Camera3D
var hud: CanvasLayer
var _t := 0.0
var _log_t := 0.0
var _phase := "swim"
var _log := false


func _ready() -> void:
	_phase = OS.get_environment("M2_PHASE")
	if _phase == "":
		_phase = "swim"
	_log = OS.get_environment("M2_LOG") == "1"
	_build_env()
	shark = SharkScene.instantiate()
	add_child(shark)
	shark.global_position = WorldInfo.PLAYER_SPAWN
	GameState.begin_run()
	GameState.player = shark
	cam = CameraScene.instantiate()
	add_child(cam)
	cam.call("set_target", shark)
	cam.make_current()
	hud = HudScene.instantiate()
	add_child(hud)
	hud.call("on_game_ready", {"player": shark})

	var school := DummySchool.new()
	for i in 40:
		school.fish.append(Vector3(randf_range(-3, 3), randf_range(-4.0, -1.5), randf_range(46, 58)))
	add_child(school)
	var target := DummyTarget.new()
	target.position = Vector3(0, -2.5, 64)
	add_child(target)

	if _phase == "beach":
		var x := 0.0
		var z := WorldInfo.get_shore_z(x) + 6.0
		shark.global_position = Vector3(x, -0.6, z)
		shark.set("_yaw", 0.0)  # face -Z (towards the beach)
	elif _phase == "hud":
		GameState.set_wanted(3, 3.4)
		GameSettings.show_fps = true
		EventBus.settings_changed.emit(&"show_fps")


func _build_env() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.2, 0.5, 0.85)
	sm.sky_horizon_color = Color(0.7, 0.85, 0.95)
	sky.sky_material = sm
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.1, 0.45, 0.6)
	env.fog_density = 0.01
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	# Seabed / beach grid from WorldInfo.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 2.0
	var nx := 70
	var nz := 90
	var x0 := -70.0
	var z0 := -60.0
	for iz in nz:
		for ix in nx:
			var xa := x0 + ix * step
			var za := z0 + iz * step
			var quad := [Vector2(xa, za), Vector2(xa + step, za), Vector2(xa, za + step), Vector2(xa + step, za + step)]
			var v: Array[Vector3] = []
			for q in quad:
				v.append(Vector3(q.x, WorldInfo.get_terrain_height(q.x, q.y), q.y))
			for idx in [0, 2, 1, 1, 2, 3]:
				st.add_vertex(v[idx])
	st.generate_normals()
	var ground := MeshInstance3D.new()
	ground.mesh = st.commit()
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.85, 0.76, 0.55)
	ground.material_override = gm
	add_child(ground)
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(300, 300)
	water.mesh = pm
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.1, 0.5, 0.65, 0.55)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	wm.roughness = 0.05
	water.material_override = wm
	water.position = Vector3(0, 0, 40)
	add_child(water)


func _physics_process(delta: float) -> void:
	_t += delta
	var v := Vector2.ZERO
	var boost := false
	match _phase:
		"swim", "hud":
			if _t < 2.0:
				v = Vector2(0.0, 0.15)
			elif _t < 3.0:
				v = Vector2(0.0, 0.0)
				if absf(_t - 2.2) < delta * 0.5:
					shark.call("request_bite")
			elif _t < 4.0:
				v = Vector2(0.0, -0.6)
			elif _t < 6.0:
				v = Vector2(0.0, 1.0)
				boost = true
			elif _t < 9.0:
				v = Vector2(0.6, 0.0)
			else:
				v = Vector2(-0.3, 0.1)
		"beach":
			if _t < 2.5:
				v = Vector2(0.0, 0.3)
				boost = true
			elif _t < 7.0:
				v = Vector2(0.0, 0.0)
			else:
				v = Vector2(0.0, -1.0)
		"frenzy":
			if absf(_t - 0.5) < delta * 0.5:
				shark.set("_frenzy_meter", 0.99)
				shark.call("_start_frenzy")
			v = Vector2(0.3, 0.1)
	shark.call("set_touch_vector", v)
	shark.call("set_boost_held", boost)
	if _log:
		_log_t -= delta
		if _log_t <= 0.0:
			_log_t = 0.5
			var p := shark.global_position
			print("[t=%.1f] state=%s pos=(%.1f, %.2f, %.1f) v=%.1f hp=%.0f hunger=%.0f stam=%.0f score=%d under=%s" % [
				_t, shark.call("get_state_name"), p.x, p.y, p.z, shark.velocity.length(), shark.get("hp"),
				shark.get("hunger"), shark.get("stamina"), GameState.score, shark.call("is_underwater")])
