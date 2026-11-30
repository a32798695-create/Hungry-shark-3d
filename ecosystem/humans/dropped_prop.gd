extends Node3D
## v1.1: a prop a panicking person lets go of (fishing rod, camera). Tumbles with
## gravity, splashes into the water, bobs for a moment, then sinks and frees itself.

var velocity := Vector3.ZERO
var spin := Vector3.ZERO
var floats: bool = true
var _in_water: bool = false
var _t: float = 0.0
var _water_t: float = 0.0


func _process(delta: float) -> void:
	_t += delta
	var p := global_position
	var wy := WorldInfo.get_water_height(p.x, p.z)
	if not _in_water:
		velocity.y -= 9.8 * delta
		p += velocity * delta
		rotation += spin * delta
		if p.y < wy:
			_in_water = true
			FX.splash(Vector3(p.x, wy, p.z), 0.3)
			Sfx.play(&"splash_small", p, -6.0, 1.3)
			velocity *= 0.15
	else:
		_water_t += delta
		velocity *= maxf(1.0 - 2.5 * delta, 0.0)
		var target_y := wy - 0.05 if (floats and _water_t < 5.0) else p.y - 0.6 * delta
		p.y = lerpf(p.y, target_y, clampf(delta * 3.0, 0.0, 1.0))
		p.x += velocity.x * delta
		p.z += velocity.z * delta
		rotation.x = lerp_angle(rotation.x, PI * 0.5 if floats else rotation.x, delta)
		if _water_t > 9.0 or p.y < wy - 4.0:
			queue_free()
	global_position = p
	if _t > 20.0:
		queue_free()
