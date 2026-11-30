extends "res://boats/tests/test_env.gd"
## Waterline test (v1.1 boat-height fix): spawns every surface hull type (anchored
## and cruising), runs ~60 s of waves, and logs per type the max error between the
## hull's design waterline and WorldInfo.get_water_height:
##   heave = |hull origin y - mean water height over a dense 5x3 footprint grid|
##   point = max |waterline point y - water height| over bow / stern / sides
##          (includes the unavoidable mismatch of a rigid hull on a curved wave)
## Measured in _process, i.e. with the wave time the frame is rendered with.
## A few rams / bites in the middle check that impulses only tilt temporarily.
## Run headless:  godot --headless --fixed-fps 60 --quit-after 3800 res://boats/tests/waterline_test.tscn

const BOAT_SCENE := preload("res://boats/boat.tscn")
const Builder := preload("res://boats/scripts/boat_builder.gd")
const Dummy := preload("res://boats/tests/dummy_player.gd")
const Waves := preload("res://boats/scripts/wave_sampler.gd")
const DURATION := 60.0

var t := 0.0
var _c := Vector3(0, 0, 260)
var _boats: Array = []          # {node, type, heave_max, point_max, heave_sum, n, spawn_err}
var _player: CharacterBody3D
var _done := false
var _kicked := false
var _sampler_err := 0.0


func _ready() -> void:
	build(_c)
	_player = Dummy.new()
	add_child(_player)
	_player.global_position = _c + Vector3(0, -30, -80)
	var i := 0
	for type in Builder.SPECS.keys():
		for k in 2:
			var b := BOAT_SCENE.instantiate() as RigidBody3D
			b.set("boat_type", type)
			b.set("ai_enabled", k == 1)
			b.set("anchored", k == 0)
			var p := _c + Vector3(-60.0 + float(i) * 22.0, 0.0, -30.0 + float(k) * 45.0)
			b.position = Vector3(p.x, 0.0, p.z)
			b.rotation.y = 0.4 + float(i)
			add_child(b)
			_boats.append({"node": b, "type": type, "heave_max": 0.0, "point_max": 0.0, "heave_sum": 0.0,
				"n": 0, "spawn_err": -1.0, "ai": k == 1})
		i += 1
	look(_c + Vector3(0, 18, -70), _c)


func _process(delta: float) -> void:
	if _done:
		return
	t += delta
	if t > 20.0 and not _kicked:
		_kicked = true
		for d in _boats:
			var b: RigidBody3D = d["node"]
			if is_instance_valid(b) and not b.is_dead():
				b.apply_impulse(Vector3(0.0, -1.5, 0.6) * b.mass, Vector3(0.6, 0.5, -1.0))
	for d in _boats:
		var b: RigidBody3D = d["node"]
		if not is_instance_valid(b) or b.is_dead():
			continue
		var e := _errors(b)
		if float(d["spawn_err"]) < 0.0:
			d["spawn_err"] = e.x
		# Skip the 5 s after the impulse (temporary tilt is allowed there).
		if t > 1.0 and not (t > 20.0 and t < 25.0):
			d["heave_max"] = maxf(float(d["heave_max"]), e.x)
			d["point_max"] = maxf(float(d["point_max"]), e.y)
			d["heave_sum"] = float(d["heave_sum"]) + e.x
			d["n"] = int(d["n"]) + 1
	if t >= DURATION:
		_done = true
		_report()


## x = heave error, y = max waterline point error (metres).
func _errors(b: RigidBody3D) -> Vector2:
	var sp: Dictionary = b.get("spec")
	var L: float = float(sp.get("length", 6.0))
	var B: float = float(sp.get("beam", 2.0))
	var xf := b.global_transform
	var yb := Basis(Vector3.UP, atan2(xf.basis.z.x, xf.basis.z.z))
	var mean_w := 0.0
	var n := 0
	for iz in 5:
		for ix in 3:
			var lp := Vector3((float(ix) - 1.0) * 0.4 * B, 0.0, (float(iz) - 2.0) * 0.21 * L)
			var p := xf.origin + yb * lp
			mean_w += WorldInfo.get_water_height(p.x, p.z)
			n += 1
	mean_w /= float(n)
	var worst := 0.0
	var pts := [Vector3(0, 0, -L * 0.42), Vector3(0, 0, L * 0.45), Vector3(B * 0.45, 0, 0), Vector3(-B * 0.45, 0, 0),
		Vector3(B * 0.4, 0, L * 0.3), Vector3(-B * 0.4, 0, -L * 0.3)]
	for lp in pts:
		var p: Vector3 = xf * (lp as Vector3)
		worst = maxf(worst, absf(p.y - WorldInfo.get_water_height(p.x, p.z)))
	# Sanity: the fast boat wave sampler must equal WorldInfo's wave function.
	var sx := xf.origin.x + 3.7
	var sz := xf.origin.z - 1.3
	var ws := Waves.height(sx, sz, WorldInfo.time) - WorldInfo.get_water_height(sx, sz)
	_sampler_err = maxf(_sampler_err, absf(ws))
	return Vector2(absf(xf.origin.y - mean_w), worst)


func _report() -> void:
	var per_type := {}
	for d in _boats:
		var key := "%s%s" % [d["type"], " (cruise)" if d["ai"] else " (anchored)"]
		var n := maxi(int(d["n"]), 1)
		print("WATERLINE %-22s spawn=%.3f m  heave_max=%.3f m  heave_mean=%.3f m  point_max=%.3f m  alive=%s" % [
			key, float(d["spawn_err"]), float(d["heave_max"]), float(d["heave_sum"]) / float(n), float(d["point_max"]),
			str(is_instance_valid(d["node"]) and not (d["node"] as RigidBody3D).is_dead())])
		var ty: String = str(d["type"])
		per_type[ty] = maxf(float(per_type.get(ty, 0.0)), float(d["heave_max"]))
	for ty in per_type:
		print("WATERLINE_MAX %s heave_max=%.3f m" % [ty, float(per_type[ty])])
	print("WATERLINE sampler_vs_WorldInfo max_diff=%.6f m" % _sampler_err)
	print("WATERLINE_DONE t=%.1f" % t)
	get_tree().quit()
