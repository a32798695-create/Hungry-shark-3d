extends "res://boats/tests/test_env.gd"
## Fires every FX effect in sequence in front of the camera (above and below water).

var t := 0.0
var _step := 0
var _center := Vector3(0, 0, 120)


func _ready() -> void:
	build(_center)
	look(_center + Vector3(0, 4.5, 14), _center + Vector3(0, 0.5, 0))


func _process(delta: float) -> void:
	t += delta
	var steps := [
		[0.2, func(): FX.splash(_center + Vector3(-4, 0, 0), 1.0); FX.splash(_center + Vector3(3, 0, 0), 2.5)],
		[1.6, func(): FX.explosion(_center + Vector3(0, 0.6, 0), 1.2); FX.debris(_center + Vector3(0, 0.6, 0), 2.0, Color(0.55, 0.36, 0.2))],
		[3.0, func(): FX.blood(_center + Vector3(-3, 1.0, 0), 1.5); FX.bite_burst(_center + Vector3(3, 1.0, 0), 1.2); FX.shake(0.6, 0.5)],
		[3.4, func():
			for i in 8:
				FX.tracer(_center + Vector3(-12, 2.5, -4 + i), _center + Vector3(randf_range(-2, 2), 0.0, randf_range(-2, 2)))
				FX.bullet_impact(_center + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)), true)],
		[4.6, func():
			for i in 10:
				FX.wake(_center + Vector3(-8 + i * 1.5, 0, 2), Vector3(1, 0, 0), 1.2)
			FX.sand_puff(_center + Vector3(5, 1, 0), 1.0)
			FX.surface_patch(_center + Vector3(4, 0, -3), 3.0, 8.0, 2, 1.0)],
		[5.6, func(): look(_center + Vector3(0, -6, 10), _center + Vector3(0, -6, 0)); FX.bubbles(_center + Vector3(-2, -7, 0), 2.0); FX.blood(_center + Vector3(2, -6, 0), 2.0); FX.bite_burst(_center + Vector3(0, -5, 2), 1.0); FX.hit_stop(0.08)],
	]
	while _step < steps.size() and t >= float(steps[_step][0]):
		(steps[_step][1] as Callable).call()
		_step += 1
