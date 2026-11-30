extends Node3D
## Underwater caves (res://caves/cave_system.tscn, instanced by main/game.gd right after the world).
##
## Builds every cave of res://caves/cave_layout.gd at load: the rock distance fields are sampled on
## a WorkerThreadPool, meshed with surface nets (resolution from GameSettings "cave_detail"),
## given trimesh collision on physics layer 1, decorated (stalactites, crystals, glow threads,
## plants) and registered with WorldInfo.register_solid() so NPCs can steer around the rock.
##
## Every frame it measures how deep the camera is inside a cave (path distance to open water,
## precomputed as an "exposure" field) → smoothed WorldInfo.cave_darkness (the world module dims
## sun / ambient / fog / god rays / caustics from it), emits EventBus.cave_entered / cave_exited,
## runs the cave_ambient loop and assigns a small budget of distance-faded OmniLights to the
## nearest crystal clusters (everything else glows through emission only).
##
## Public API:
##   get_caves() -> Array[Dictionary]      # {id, name, center, aabb, entrances: [{key, name, pos}]}
##   get_current_cave_name() -> String     # "" when not inside a cave
##   get_darkness() -> float               # same as WorldInfo.cave_darkness
##   get_solid_distance(pos) -> float      # distance to cave rock (INF far away)
##   get_landmarks() -> Dictionary         # cave entrances
##   get_build_ms() -> float
##   on_game_ready(ctx)

const CaveLayout := preload("res://caves/cave_layout.gd")
const CaveShape := preload("res://caves/cave_shape.gd")
const CaveDecor := preload("res://caves/cave_decor.gd")
const CaveFauna := preload("res://caves/cave_fauna.gd")
const ROCK_SHADER := preload("res://caves/shaders/cave_rock.gdshader")
const WorldMaterials := preload("res://world/materials/world_materials.gd")

## Cells per mesh chunk (x and z); chunks keep per-mesh light counts low and cull well.
const CHUNK_CELLS := 22
const DARK_RATE := 2.4
const ENTER_DARK := 0.5
const EXIT_DARK := 0.22
const AMBIENT_ON := 95.0
const AMBIENT_OFF := 120.0
const LIGHT_FADE_TIME := 0.45

@export var build_on_ready := true
## < 0 → GameSettings.get_q("cave_detail").
@export var cave_detail_override := -1.0
@export var spawn_fauna := true
@export var build_decor := true

var caves: Array = []           # CaveShape
var darkness: float = 0.0
var current_cave: int = -1
var player: Node3D
var fauna: Node
var timings := {}

var _rock_mat: ShaderMaterial
var _rock_inst_mat: ShaderMaterial
var _jobs: Array = []
var _mesh_jobs: Array = []
var _mesh_results: Array = []
var _mesh_mutex := Mutex.new()
var _decor_groups: Array = []
var _anchors: Array = []        # {"pos", "color", "cave"}
var _lights: Array = []         # {"light": OmniLight3D, "anchor": int, "fade": float}
var _light_timer: float = 0.0
var _ambient: Array = []        # per cave: AudioStreamPlayer3D or null
var _ambient_nodes: Array = []
var _rock_nodes: Array = []
var _built := false
var _build_ms: float = 0.0


func _ready() -> void:
	# Runs before the world (priority 0) so the world reads this frame's darkness.
	process_priority = -10
	if build_on_ready:
		build()
	EventBus.quality_changed.connect(_on_quality_changed)


func on_game_ready(ctx: Dictionary) -> void:
	var p: Variant = ctx.get("player")
	if p is Node3D:
		player = p
		if fauna:
			fauna.set("player", p)


func _exit_tree() -> void:
	for s in caves:
		WorldInfo.unregister_solid(_solid_id(s))
	WorldInfo.cave_darkness = 0.0


# =================================================================== build

func build() -> void:
	if _built:
		return
	var t0 := Time.get_ticks_usec()
	var detail := cave_detail_override if cave_detail_override >= 0.0 else float(GameSettings.get_q("cave_detail", 0.85))
	detail = clampf(detail, 0.0, 1.0)
	var cell := lerpf(2.0, 1.0, detail)
	for def in CaveLayout.get_defs():
		var s := CaveShape.new()
		s.setup(def, cell)
		caves.append(s)
	# 1. distance grids — one job per z slice of every cave
	_jobs.clear()
	var nodes := 0
	for ci in caves.size():
		var s: RefCounted = caves[ci]
		nodes += int(s.node_count())
		for k in int(s.nz):
			_jobs.append(Vector2i(ci, k))
	var task := WorkerThreadPool.add_group_task(_slab_job, _jobs.size(), -1, true, "cave sdf")
	WorkerThreadPool.wait_for_group_task_completion(task)
	for s in caves:
		s.finish_grid()
		s.built = true
	var t1 := Time.get_ticks_usec()
	# 2. exposure fields
	task = WorkerThreadPool.add_group_task(_exposure_job, caves.size(), -1, true, "cave light")
	WorkerThreadPool.wait_for_group_task_completion(task)
	var t2 := Time.get_ticks_usec()
	# 3. surface nets, one job per chunk
	_mesh_jobs.clear()
	for ci in caves.size():
		var s2: RefCounted = caves[ci]
		var cx := 0
		while cx < int(s2.nx) - 1:
			var cz := 0
			while cz < int(s2.nz) - 1:
				_mesh_jobs.append([ci, cx, cx + CHUNK_CELLS, cz, cz + CHUNK_CELLS])
				cz += CHUNK_CELLS
			cx += CHUNK_CELLS
	_mesh_results.resize(_mesh_jobs.size())
	task = WorkerThreadPool.add_group_task(_mesh_job, _mesh_jobs.size(), -1, true, "cave mesh")
	WorkerThreadPool.wait_for_group_task_completion(task)
	var t3 := Time.get_ticks_usec()
	# 4. scene nodes
	_make_materials()
	var tris := _build_rock_nodes()
	var t4 := Time.get_ticks_usec()
	# 5. decoration, lights, sound anchors
	var stats := {}
	if build_decor:
		var particles := float(GameSettings.get_q("particles", 1.0))
		for s3 in caves:
			var dec := CaveDecor.new()
			var holder := Node3D.new()
			holder.name = "Decor_%s" % s3.id
			add_child(holder)
			dec.build(s3, holder, _rock_inst_mat, detail, particles)
			_decor_groups.append_array(dec.groups)
			_anchors.append_array(dec.light_anchors)
			stats[s3.id] = dec.stats
	else:
		for s4 in caves:
			for a in (s4.def["lights"] as Array):
				_anchors.append({"pos": a[0], "color": a[1], "cave": s4.id})
	_build_lights()
	for s5 in caves:
		var n := Node3D.new()
		n.name = "Ambience_%s" % s5.id
		add_child(n)
		n.global_position = s5.def["main"]
		_ambient_nodes.append(n)
		_ambient.append(null)
		WorldInfo.register_solid(_solid_id(s5), s5.aabb, s5.sample)
	if spawn_fauna:
		fauna = CaveFauna.new()
		fauna.name = "CaveFauna"
		fauna.set("caves", caves)
		fauna.set("player", player)
		add_child(fauna)
	var t5 := Time.get_ticks_usec()
	_build_ms = (t5 - t0) / 1000.0
	timings = {"sdf": (t1 - t0) / 1000.0, "light": (t2 - t1) / 1000.0, "mesh": (t3 - t2) / 1000.0,
		"nodes": (t4 - t3) / 1000.0, "decor": (t5 - t4) / 1000.0, "total": _build_ms,
		"cell": cell, "grid_nodes": nodes, "triangles": tris}
	print("[caves] %d caves, cell %.2f m, %d grid nodes, %d tris | sdf %.0f ms, light %.0f ms, mesh %.0f ms, nodes %.0f ms, decor %.0f ms → total %.0f ms" % [
		caves.size(), cell, nodes, tris, timings["sdf"], timings["light"], timings["mesh"], timings["nodes"], timings["decor"], _build_ms])
	if not stats.is_empty():
		print("[caves] decor: ", stats)
	_built = true


func _slab_job(index: int) -> void:
	var j: Vector2i = _jobs[index]
	(caves[j.x] as RefCounted).call("sample_slab", j.y)


func _exposure_job(index: int) -> void:
	(caves[index] as RefCounted).call("compute_exposure")


func _mesh_job(index: int) -> void:
	var j: Array = _mesh_jobs[index]
	var res: Dictionary = (caves[int(j[0])] as RefCounted).call("mesh_chunk", int(j[1]), int(j[2]), int(j[3]), int(j[4]))
	_mesh_mutex.lock()
	_mesh_results[index] = res
	_mesh_mutex.unlock()


static func _solid_id(s: RefCounted) -> StringName:
	return StringName("cave_%s" % s.id)


func _make_materials() -> void:
	var nrm := NoiseTexture2D.new()
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_ADD
	n.frequency = 0.035
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 3
	n.seed = 404
	nrm.width = 256
	nrm.height = 256
	nrm.seamless = true
	nrm.as_normal_map = true
	nrm.bump_strength = 9.0
	nrm.generate_mipmaps = true
	nrm.noise = n
	_rock_mat = ShaderMaterial.new()
	_rock_mat.shader = ROCK_SHADER
	_rock_mat.set_shader_parameter("detail_noise", WorldMaterials.detail_noise())
	_rock_mat.set_shader_parameter("rock_normal", nrm)
	_rock_mat.set_shader_parameter("caustics_tex", WorldMaterials.caustics_texture())
	_rock_mat.set_shader_parameter("caustics_strength", 1.0 if bool(GameSettings.get_q("caustics", true)) else 0.0)
	_rock_inst_mat = _rock_mat.duplicate() as ShaderMaterial
	_rock_inst_mat.set_shader_parameter("instanced", true)


func _build_rock_nodes() -> int:
	var tris := 0
	var shadows := bool(GameSettings.get_q("shadows", true))
	var bodies: Array = []
	for ci in caves.size():
		var holder := Node3D.new()
		holder.name = "Rock_%s" % (caves[ci] as RefCounted).get("id")
		add_child(holder)
		var body := StaticBody3D.new()
		body.name = "Collision"
		body.collision_layer = 1
		body.collision_mask = 0
		holder.add_child(body)
		_rock_nodes.append(holder)
		bodies.append(body)
	for i in _mesh_jobs.size():
		var res: Dictionary = _mesh_results[i]
		var idx: PackedInt32Array = res.get("indices", PackedInt32Array())
		if idx.is_empty():
			continue
		var ci := int(_mesh_jobs[i][0])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = res["verts"]
		arr[Mesh.ARRAY_NORMAL] = res["normals"]
		arr[Mesh.ARRAY_TEX_UV2] = res["uv2"]
		arr[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.name = "Chunk_%d" % i
		mi.mesh = mesh
		mi.material_override = _rock_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(_rock_nodes[ci] as Node3D).add_child(mi)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(res["faces"])
		var cs := CollisionShape3D.new()
		cs.shape = shape
		(bodies[ci] as StaticBody3D).add_child(cs)
		tris += idx.size() / 3
	_mesh_results.clear()
	return tris


# =================================================================== lights

func _build_lights() -> void:
	for l in _lights:
		(l["light"] as Node).queue_free()
	_lights.clear()
	var budget := int(GameSettings.get_q("max_local_lights", 4))
	var dist := float(GameSettings.get_q("local_light_distance", 35.0))
	var shadows := bool(GameSettings.get_q("local_light_shadows", false))
	for i in mini(budget, _anchors.size()):
		var l := OmniLight3D.new()
		l.name = "CaveLight_%d" % i
		l.omni_range = 13.0
		l.omni_attenuation = 1.3
		l.light_energy = 0.0
		l.light_specular = 0.25
		l.distance_fade_enabled = true
		l.distance_fade_begin = dist
		l.distance_fade_length = maxf(6.0, dist * 0.3)
		# omni shadows are expensive: only the two nearest lights on presets that allow them
		l.shadow_enabled = shadows and i < 2
		l.visible = false
		add_child(l)
		_lights.append({"light": l, "anchor": -1, "fade": 0.0})


func _update_lights(cam: Vector3, delta: float) -> void:
	if _lights.is_empty():
		return
	_light_timer -= delta
	var fade_step := delta / LIGHT_FADE_TIME
	if _light_timer <= 0.0:
		_light_timer = 0.25
		var limit := float(GameSettings.get_q("local_light_distance", 35.0)) * 1.3 + 8.0
		var order: Array = []
		for ai in _anchors.size():
			var d := cam.distance_to(_anchors[ai]["pos"] as Vector3)
			if d < limit:
				order.append([d, ai])
		order.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		var wanted: Array = []
		for k in mini(order.size(), _lights.size()):
			wanted.append(int(order[k][1]))
		for slot in _lights:
			slot["want"] = int(slot["anchor"]) in wanted
		for ai2 in wanted:
			var taken := false
			for slot in _lights:
				if int(slot["anchor"]) == ai2:
					taken = true
			if taken:
				continue
			for slot in _lights:
				if not bool(slot["want"]) and float(slot["fade"]) <= 0.001:
					slot["anchor"] = ai2
					slot["want"] = true
					var a: Dictionary = _anchors[ai2]
					var l: OmniLight3D = slot["light"]
					l.global_position = a["pos"]
					l.light_color = a["color"]
					break
	for slot in _lights:
		var l2: OmniLight3D = slot["light"]
		var target := 1.0 if bool(slot.get("want", false)) and int(slot["anchor"]) >= 0 else 0.0
		var f := move_toward(float(slot["fade"]), target, fade_step)
		slot["fade"] = f
		l2.visible = f > 0.001
		l2.light_energy = 2.2 * f * (0.92 + 0.08 * sin(Time.get_ticks_msec() * 0.002 + float(slot["anchor"])))
		if f <= 0.001 and target <= 0.0:
			slot["anchor"] = -1


func _on_quality_changed(_level: int) -> void:
	_build_lights()
	var detail := float(GameSettings.get_q("cave_detail", 0.85))
	for g in _decor_groups:
		var mm: MultiMesh = g["mm"]
		mm.visible_instance_count = int(ceil(int(g["count"]) * clampf(maxf(detail, float(g["min"])), 0.0, 1.0)))
	var shadows := bool(GameSettings.get_q("shadows", true))
	for holder in _rock_nodes:
		for c in (holder as Node).get_children():
			if c is MeshInstance3D:
				(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _rock_mat:
		var cv := 1.0 if bool(GameSettings.get_q("caustics", true)) else 0.0
		_rock_mat.set_shader_parameter("caustics_strength", cv)
		_rock_inst_mat.set_shader_parameter("caustics_strength", cv)


# =================================================================== per frame: darkness, events, sound

func _process(delta: float) -> void:
	if not _built:
		return
	var cam_node := get_viewport().get_camera_3d()
	if cam_node == null:
		return
	var cam := cam_node.global_position
	var target := 0.0
	var best := -1
	for ci in caves.size():
		var s: RefCounted = caves[ci]
		if not (s.aabb as AABB).has_point(cam):
			continue
		var e: float = s.exposure_at(cam)
		var dk := clampf((1.0 - e) * 1.08 - 0.04, 0.0, 1.0)
		if dk > target:
			target = dk
			best = ci
	darkness += (target - darkness) * (1.0 - exp(-delta * DARK_RATE))
	if absf(darkness - target) < 0.002:
		darkness = target
	WorldInfo.cave_darkness = darkness
	RenderingServer.global_shader_parameter_set(&"cave_darkness", darkness)
	# enter / exit events (hysteresis)
	if current_cave < 0:
		if best >= 0 and darkness > ENTER_DARK:
			current_cave = best
			EventBus.cave_entered.emit(String((caves[best] as RefCounted).get("display_name")))
	else:
		var inside := ((caves[current_cave] as RefCounted).get("aabb") as AABB).has_point(cam)
		if not inside or darkness < EXIT_DARK:
			EventBus.cave_exited.emit(String((caves[current_cave] as RefCounted).get("display_name")))
			current_cave = -1
	_update_ambience(cam)
	_update_lights(cam, delta)


func _update_ambience(cam: Vector3) -> void:
	for ci in caves.size():
		var n: Node3D = _ambient_nodes[ci]
		var d := cam.distance_to(n.global_position)
		var p: Variant = _ambient[ci]
		if p != null and not is_instance_valid(p):
			p = null
			_ambient[ci] = null
		if p == null and d < AMBIENT_ON:
			_ambient[ci] = Sfx.play_attached(&"cave_ambient", n, 0.0, 0.9 + 0.08 * ci)
		elif p != null and d > AMBIENT_OFF:
			Sfx.stop_attached(p as AudioStreamPlayer3D)
			_ambient[ci] = null
		elif p != null and is_instance_valid(p):
			# louder and closer-sounding once inside
			(p as AudioStreamPlayer3D).volume_db = -6.0 + darkness * 4.0 if ci == current_cave else -6.0


# =================================================================== API

func get_caves() -> Array:
	var out: Array = []
	for s in caves:
		out.append({"id": s.id, "name": s.display_name, "center": s.def["main"], "aabb": s.aabb,
			"entrances": (s.def["entrances"] as Array).duplicate(true)})
	return out


func get_current_cave_name() -> String:
	return String((caves[current_cave] as RefCounted).get("display_name")) if current_cave >= 0 else ""


func get_darkness() -> float:
	return darkness


func get_solid_distance(pos: Vector3) -> float:
	var best := INF
	for s in caves:
		if (s.aabb as AABB).grow(2.0).has_point(pos):
			best = minf(best, float(s.sample(pos)))
	return best


func get_landmarks() -> Dictionary:
	return CaveLayout.get_landmarks()


func get_build_ms() -> float:
	return _build_ms


func is_built() -> bool:
	return _built
