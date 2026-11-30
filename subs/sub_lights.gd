extends RefCounted
## Local-light budget for the subs module (submarine searchlights + diver torches).
## Every owner registers its SpotLight3D; whoever ticks first in a frame re-evaluates
## (~6 Hz) which lights are enabled: nearest to the camera first (searchlights
## preferred), at most GameSettings "max_local_lights" in total and MAX_DIVER_LIGHTS
## diver torches, lights beyond "local_light_distance" culled, distance fade and
## shadows ("local_light_shadows") applied from the preset.

enum { KIND_SUB, KIND_DIVER }
const MAX_DIVER_LIGHTS := 2
const INTERVAL_MS := 160

static var _entries: Array = []      # [{ "light": Light3D, "kind": int, "want": bool }]
static var _last_frame: int = -1
static var _last_ms: int = -100000


static func register(light: Light3D, kind: int) -> void:
	if light == null:
		return
	for e in _entries:
		if e["light"] == light:
			return
	light.visible = false
	_entries.append({"light": light, "kind": kind, "want": true})
	_last_ms = -100000


static func unregister(light: Light3D) -> void:
	for i in range(_entries.size() - 1, -1, -1):
		var l: Variant = _entries[i]["light"]
		if not is_instance_valid(l) or l == light:
			_entries.remove_at(i)


## Owner-side switch (destroyed sub, torch off). The budget still decides visibility.
static func set_wanted(light: Light3D, want: bool) -> void:
	for e in _entries:
		if e["light"] == light:
			if bool(e["want"]) != want:
				e["want"] = want
				_last_ms = -100000
			return


static func enabled_count() -> int:
	var n := 0
	for e in _entries:
		var l: Variant = e["light"]
		if is_instance_valid(l) and (l as Light3D).visible:
			n += 1
	return n


static func tick(from: Node) -> void:
	var f := Engine.get_process_frames()
	if f == _last_frame:
		return
	_last_frame = f
	var now := Time.get_ticks_msec()
	if now - _last_ms < INTERVAL_MS:
		return
	_last_ms = now
	if from == null or not from.is_inside_tree():
		return
	var cam := from.get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam != null else Vector3.ZERO
	var budget := int(GameSettings.get_q("max_local_lights", 2))
	var dist := float(GameSettings.get_q("local_light_distance", 25.0))
	var shadows := bool(GameSettings.get_q("local_light_shadows", false))
	var cands: Array = []
	for i in range(_entries.size() - 1, -1, -1):
		var e: Dictionary = _entries[i]
		var lv: Variant = e["light"]
		if not is_instance_valid(lv):
			_entries.remove_at(i)
			continue
		var l := lv as Light3D
		if not l.is_inside_tree() or not bool(e["want"]):
			l.visible = false
			continue
		var d := l.global_position.distance_to(cam_pos)
		var reach := float(l.get("spot_range")) if l is SpotLight3D else 10.0
		if d > dist + reach * 0.6:
			l.visible = false
			continue
		var w := d * (0.55 if int(e["kind"]) == KIND_SUB else 1.0)
		cands.append([w, l, int(e["kind"])])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var on := 0
	var divers := 0
	for c in cands:
		var l2: Light3D = c[1]
		var is_diver := int(c[2]) == KIND_DIVER
		var ok := on < budget and (not is_diver or divers < MAX_DIVER_LIGHTS)
		l2.visible = ok
		if ok:
			on += 1
			if is_diver:
				divers += 1
			l2.shadow_enabled = shadows
			l2.distance_fade_enabled = true
			l2.distance_fade_begin = dist
			l2.distance_fade_length = maxf(dist * 0.25, 4.0)
			l2.distance_fade_shadow = dist * 0.6
