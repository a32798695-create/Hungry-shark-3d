extends Node3D
## Ecosystem test bench. Pick a view with a user argument:
##   godot --path . res://ecosystem/tests/test_ecosystem.tscn -- view=fish
## Views: fish, deep, humans, panic, shark, gulls, creatures, eco (default), contract.
## Builds its own minimal terrain / water / light so it works without the world module.

const FishSchool := preload("res://ecosystem/fish/fish_school.gd")
const Turtle := preload("res://ecosystem/creatures/turtle.gd")
const Ray := preload("res://ecosystem/creatures/ray.gd")
const Jellyfish := preload("res://ecosystem/creatures/jellyfish.gd")
const Crab := preload("res://ecosystem/creatures/crab.gd")
const HUMAN_SCENE := preload("res://ecosystem/humans/human.tscn")
const GULL_SCENE := preload("res://ecosystem/birds/seagull_flock.tscn")
const SHARK_SCENE := preload("res://ecosystem/sharks/enemy_shark.tscn")
const ECO_SCENE := preload("res://ecosystem/ecosystem.tscn")
const DummyPlayer := preload("res://ecosystem/tests/dummy_player.gd")

var view: String = "eco"
var cam: Camera3D
var env: Environment
var player: Node3D
var eco: Node
var _t: float = 0.0
var _frames: int = 0
var _cam_follow: Node3D
var _cam_offset := Vector3.ZERO
var _report_done := false
var _shark: Node3D
var _humans: Array = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("view="):
			view = a.substr(5)
	print("[eco-test] view=", view)
	_build_environment()
	match view:
		"fish":
			_setup_fish()
		"deep":
			_setup_deep()
		"humans":
			_setup_humans()
		"panic":
			_setup_panic()
		"shark":
			_setup_shark()
		"gulls":
			_setup_gulls()
		"creatures":
			_setup_creatures()
		"contract":
			_setup_contract()
		"gallery":
			_setup_gallery()
		"faces":
			_setup_faces()
		_:
			_setup_eco()


# ------------------------------------------------------------------ environment

func _build_environment() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	add_child(sun)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.2, 0.45, 0.85)
	sm.sky_horizon_color = Color(0.65, 0.8, 0.95)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	we.environment = env
	add_child(we)
	cam = Camera3D.new()
	cam.far = 400.0
	add_child(cam)
	cam.make_current()


func _underwater_env(deep: bool) -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.03, 0.08) if deep else Color(0.05, 0.35, 0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.05, 0.12, 0.2) if deep else Color(0.3, 0.6, 0.75)
	env.ambient_light_energy = 0.6 if deep else 1.0
	env.fog_enabled = true
	env.fog_light_color = env.background_color
	env.fog_density = 0.05 if deep else 0.03


func _build_terrain(center: Vector3, size: float, step: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := int(size / step)
	var x0 := center.x - size * 0.5
	var z0 := center.z - size * 0.5
	for i in n:
		for j in n:
			var quad := [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]
			var pts: Array[Vector3] = []
			for q in quad:
				var x: float = x0 + q.x * step
				var z: float = z0 + q.y * step
				pts.append(Vector3(x, WorldInfo.get_terrain_height(x, z), z))
			for idx in [0, 1, 2, 0, 2, 3]:
				var p: Vector3 = pts[idx]
				var h := p.y
				var c := Color(0.93, 0.85, 0.66)
				if h < 0.6:
					c = Color(0.78, 0.68, 0.5)
				if h < -3.0:
					c = Color(0.72, 0.66, 0.5)
				if h < -15.0:
					c = Color(0.35, 0.38, 0.33)
				st.set_color(c)
				st.set_normal(WorldInfo.get_terrain_normal(p.x, p.z))
				st.add_vertex(p)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)
	# water surface
	var w := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	w.mesh = pm
	w.position = Vector3(center.x, 0.0, center.z)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.1, 0.55, 0.7, 0.55)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	wm.roughness = 0.05
	wm.metallic = 0.2
	w.material_override = wm
	add_child(w)


func _spawn_player(pos: Vector3, mode: StringName = &"static") -> Node3D:
	var p := DummyPlayer.new()
	p.path_mode = mode
	add_child(p)
	p.global_position = pos
	player = p
	return p


func _look(from: Vector3, at: Vector3) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP)


# ------------------------------------------------------------------ views

func _setup_fish() -> void:
	var c := Vector3(0, -6, 80)
	_build_terrain(c, 160.0, 3.0)
	_underwater_env(false)
	_spawn_player(Vector3(0, -6, 200))
	var which := "all"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("species="):
			which = a.substr(8)
	var specs := [[&"sardine", Vector3(-2, -4.5, 70), 26], [&"bandfin", Vector3(2.5, -5.5, 71), 12],
		[&"snapper", Vector3(-0.5, -7, 73), 8], [&"grouper", Vector3(3, -7.5, 74), 2], [&"barramundi", Vector3(-3.5, -6.5, 72), 4]]
	if which != "all":
		specs = [[StringName(which), Vector3(0, -5.5, 70), 6]]
	for s in specs:
		var school := FishSchool.new()
		school.setup(s[0], s[1], s[2], 1234)
		add_child(school)
	_look(Vector3(0, -5, 63), Vector3(0, -5.8, 71))


func _setup_deep() -> void:
	var c := Vector3(0, -50, 330)
	_build_terrain(c, 120.0, 4.0)
	_underwater_env(true)
	_spawn_player(Vector3(0, -40, 480))
	for s in [[&"lanternfish", Vector3(0, -44, 330), 22], [&"anglerfish", Vector3(2, -47, 334), 2]]:
		var school := FishSchool.new()
		school.setup(s[0], s[1], s[2], 77)
		add_child(school)
	_look(Vector3(0, -43, 320), Vector3(1, -45.5, 332))


func _setup_humans() -> void:
	var x := 0.0
	var shore := WorldInfo.get_shore_z(x)
	var base_z := shore - 18.0
	_build_terrain(Vector3(0, 0, shore - 10.0), 80.0, 1.5)
	var lineup := [
		[&"beach", &"stand"], [&"beach", &"walk"], [&"beach", &"stand"], [&"swimmer", &"stand"],
		[&"sailor", &"stand"], [&"police", &"aim"], [&"police", &"stand"], [&"beach", &"sit"],
	]
	for i in lineup.size():
		var h := HUMAN_SCENE.instantiate() as Node3D
		h.set("outfit", lineup[i][0])
		h.set("initial_mode", lineup[i][1])
		h.set("appearance_seed", 100 + i * 17)
		h.set("allow_panic", false)
		if lineup[i][1] == &"sit":
			h.set("sit_on_ground", true)
		add_child(h)
		var px := -5.6 + i * 1.6
		var pz := base_z
		h.global_position = Vector3(px, WorldInfo.get_terrain_height(px, pz), pz)
		h.rotation.y = PI if lineup[i][1] != &"aim" else PI - 0.6
		if lineup[i][1] == &"walk":
			h.set("home", h.global_position)
		_humans.append(h)
	var sb := HUMAN_SCENE.instantiate() as Node3D
	sb.set("initial_mode", &"sunbathe")
	sb.set("appearance_seed", 999)
	add_child(sb)
	sb.global_position = Vector3(-1.5, WorldInfo.get_terrain_height(-1.5, base_z - 3.5), base_z - 3.5)
	sb.rotation.y = PI * 0.5
	var ground_y := WorldInfo.get_terrain_height(0, base_z)
	_look(Vector3(0.2, ground_y + 1.6, base_z + 6.2), Vector3(0.2, ground_y + 0.85, base_z - 1.0))


func _setup_panic() -> void:
	var shore := WorldInfo.get_shore_z(0.0)
	_build_terrain(Vector3(0, 0, shore), 120.0, 2.0)
	eco = ECO_SCENE.instantiate()
	eco.set("spawn_sharks", false)
	eco.set("focus_point", Vector3(0, 0, shore))
	add_child(eco)
	var p := _spawn_player(Vector3(0, -0.5, shore + 45.0), &"approach")
	p.set("line_target", Vector3(0, -0.4, shore + 4.0))
	p.set("speed", 7.0)
	_look(Vector3(18, 9, shore + 28.0), Vector3(0, 1, shore - 10.0))


func _setup_shark() -> void:
	var c := Vector3(0, -20, 200)
	_build_terrain(c, 140.0, 4.0)
	_underwater_env(false)
	env.fog_density = 0.018
	var p := _spawn_player(Vector3(0, -15, 200), &"circle")
	p.set("path_center", Vector3(0, -15, 200))
	p.set("path_radius", 3.0)
	p.set("speed", 2.0)
	_shark = SHARK_SCENE.instantiate() as Node3D
	_shark.set("species", &"tiger")
	_shark.set("body_length", 4.5)
	add_child(_shark)
	_shark.global_position = Vector3(6, -14, 190)
	_look(Vector3(-4, -11, 214), Vector3(2, -15, 196))


func _setup_gulls() -> void:
	var shore := WorldInfo.get_shore_z(0.0)
	_build_terrain(Vector3(0, 0, shore + 20.0), 140.0, 3.0)
	var f := GULL_SCENE.instantiate() as Node3D
	f.set("radius", 9.0)
	f.set("count", 8)
	f.set("min_height", 3.0)
	f.set("max_height", 7.0)
	add_child(f)
	f.global_position = Vector3(0, 0, shore + 25.0)
	_look(Vector3(0, 3.0, shore + 2.0), Vector3(0, 5.0, shore + 25.0))


func _setup_creatures() -> void:
	var c := Vector3(0, -6, 60)
	_build_terrain(c, 120.0, 3.0)
	_underwater_env(false)
	env.fog_density = 0.02
	_spawn_player(Vector3(0, -6, 220))
	var floor_at := func(x: float, z: float) -> float: return WorldInfo.get_terrain_height(x, z)
	var t := Turtle.new()
	add_child(t)
	t.global_position = Vector3(-2.5, -4.5, 62)
	var r := Ray.new()
	r.set("variant", &"stingray")
	add_child(r)
	r.global_position = Vector3(1.5, floor_at.call(1.5, 60.0) + 0.1, 60)
	var m := Ray.new()
	m.set("variant", &"manta")
	add_child(m)
	m.global_position = Vector3(4, -3.0, 70)
	for i in 3:
		var j := Jellyfish.new()
		add_child(j)
		j.global_position = Vector3(-5 + i * 2.5, -2.5 - i * 0.4, 66 + i)
	for i in 3:
		var cr := Crab.new()
		add_child(cr)
		var cx := -1.0 + i * 0.9
		cr.global_position = Vector3(cx, floor_at.call(cx, 57.0), 57.0 + i * 0.3)
	var cam_floor: float = floor_at.call(0.0, 52.0)
	_look(Vector3(0, maxf(cam_floor + 2.0, -4.0), 51), Vector3(0, -4.2, 62))


func _setup_eco() -> void:
	var shore := WorldInfo.get_shore_z(0.0)
	_build_terrain(Vector3(0, -5, 60), 240.0, 4.0)
	var p := _spawn_player(Vector3(0, -3, 60), &"circle")
	p.set("path_center", Vector3(0, -3, 60))
	p.set("path_radius", 25.0)
	p.set("speed", 6.0)
	eco = ECO_SCENE.instantiate()
	add_child(eco)
	_look(Vector3(0, 30, shore - 40.0), Vector3(0, -2, 50))


func _setup_gallery() -> void:
	const FishSpecies := preload("res://ecosystem/fish/fish_species.gd")
	_underwater_env(false)
	env.fog_density = 0.005
	env.ambient_light_color = Color(0.6, 0.75, 0.85)
	var ids := [&"sardine", &"bandfin", &"snapper", &"grouper", &"barramundi", &"lanternfish", &"anglerfish"]
	for i in ids.size():
		var mi := MeshInstance3D.new()
		mi.mesh = FishSpecies.get_mesh(ids[i])
		mi.material_override = FishSpecies.make_material(ids[i])
		add_child(mi)
		var length := float(FishSpecies.get_spec(ids[i])["length"])
		var col := i % 4
		var row := i / 4
		mi.global_position = Vector3(-2.4 + col * 1.6, -3.0 - row * 1.1, 60.0)
		mi.scale = Vector3.ONE * clampf(1.1 / length, 0.8, 3.5)
		mi.rotation.y = -PI * 0.5
	_look(Vector3(0, -3.4, 63.2), Vector3(0, -3.55, 60.0))


func _setup_faces() -> void:
	var shore := WorldInfo.get_shore_z(0.0)
	var z := shore - 18.0
	_build_terrain(Vector3(0, 0, z), 40.0, 1.0)
	var outfits := [&"beach", &"beach", &"swimmer", &"sailor", &"police"]
	for i in outfits.size():
		var h := HUMAN_SCENE.instantiate() as Node3D
		h.set("outfit", outfits[i])
		h.set("initial_mode", &"stand")
		h.set("appearance_seed", 31 + i * 7)
		h.set("allow_panic", false)
		add_child(h)
		var px := -1.6 + i * 0.8
		h.global_position = Vector3(px, WorldInfo.get_terrain_height(px, z), z)
		h.rotation.y = PI
	var gy := WorldInfo.get_terrain_height(0.0, z)
	_look(Vector3(0, gy + 1.45, z + 2.9), Vector3(0, gy + 1.15, z))


func _setup_contract() -> void:
	_setup_eco()


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	_t += delta
	_frames += 1
	match view:
		"shark":
			if is_instance_valid(_shark):
				var sp: Vector3 = _shark.global_position
				var side: Vector3 = _shark.global_transform.basis.x
				side.y = 0.0
				var want := sp + side.normalized() * 8.5 + Vector3(0, 1.5, 0)
				cam.global_position = want if _frames < 3 else cam.global_position.lerp(want, clampf(delta * 3.0, 0.0, 1.0))
				cam.look_at(sp + Vector3(0, 0.6, 0), Vector3.UP)
				if _frames == 30:
					_shark.call("apply_damage", 60.0, player, _shark.global_position)
		"deep":
			var schools := get_tree().get_nodes_in_group(&"fish_school")
			if not schools.is_empty():
				var c: Vector3 = schools[0].call("get_center")
				cam.global_position = c + Vector3(0.5, 0.8, 6.5)
				cam.look_at(c, Vector3.UP)
		"panic":
			if is_instance_valid(player):
				cam.look_at(player.global_position.lerp(Vector3(0, 1, WorldInfo.get_shore_z(0.0) - 8.0), 0.6), Vector3.UP)
		"contract":
			if _frames % 10 == 0 and is_instance_valid(player):
				var res: Dictionary = player.call("try_bite", 6.0)
				if not res.is_empty():
					for k in ["kind", "hp", "hunger", "score", "position"]:
						if not res.has(k):
							push_error("contract: result missing key %s" % k)
					print("[eco-test] ate ", res["kind"], " +", res["score"])
	if not _report_done and _t > (9.0 if view == "panic" else 4.0):
		_report_done = true
		_report()


func _report() -> void:
	var counts := {}
	for g in ["edible", "damageable", "human", "fish_school", "enemy_shark", "bird"]:
		counts[g] = get_tree().get_nodes_in_group(g).size()
	print("[eco-test] groups: ", counts)
	var panicking := 0
	for h in get_tree().get_nodes_in_group(&"human"):
		if h.has_method("is_panicking") and h.is_panicking():
			panicking += 1
	print("[eco-test] panicking humans: ", panicking)
	if eco and eco.has_method("get_stats"):
		print("[eco-test] stats: ", eco.call("get_stats"))
	if player:
		print("[eco-test] player hp: ", player.get("hp"), " eaten: ", (player.get("eaten") as Array).size())
	if view == "shark" and is_instance_valid(_shark):
		print("[eco-test] shark state=", _shark.get("state"), " hp=", _shark.get("hp"))
