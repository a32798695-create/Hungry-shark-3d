extends RefCounted
## Fast copy of WorldInfo.get_water_height(x, z, t) for the boat surface solver
## (constants precomputed once from WorldInfo.WAVES; same formula, same
## attenuation). waterline_test.gd checks it against WorldInfo every run.

static var _ready_done: bool = false
static var _dx := PackedFloat32Array()
static var _dz := PackedFloat32Array()
static var _k := PackedFloat32Array()
static var _om := PackedFloat32Array()
static var _amp := PackedFloat32Array()


static func _setup() -> void:
	_ready_done = true
	for w in WorldInfo.WAVES:
		var dir := Vector2(float(w[0]), float(w[1])).normalized()
		var k: float = TAU / float(w[3])
		_dx.append(dir.x)
		_dz.append(dir.y)
		_k.append(k)
		_om.append(sqrt(9.8 * k) * float(w[4]))
		_amp.append(float(w[2]))


## Absolute water surface y at (x, z) for wave time t.
static func height(x: float, z: float, t: float) -> float:
	if not _ready_done:
		_setup()
	var h := 0.0
	for i in _k.size():
		h += _amp[i] * sin(_k[i] * (_dx[i] * x + _dz[i] * z) - _om[i] * t)
	var shore := 7.0 * sin(x * 0.018) + 3.5 * sin(x * 0.047 + 1.3) + 1.5 * sin(x * 0.11 + 0.4)
	var att := clampf((z - shore + 4.0) / 50.0, 0.3, 1.0)
	return WorldInfo.WATER_LEVEL + h * att
