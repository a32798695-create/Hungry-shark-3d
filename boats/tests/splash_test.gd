extends "res://boats/tests/test_env.gd"
## v1.1 splash fix check: the camera sits right behind a breaching point (like the
## shark camera during a breach) while FX.splash(…, 2.5) — the biggest size the
## player uses — fires every 2 s, plus a splashdown right under the lens. The view
## must never be covered: sparse faint mist, translucent sparkling droplets and
## near-camera fade on every billboard particle.

var t := 0.0
var _next := 0.3
var _n := 0
var _c := Vector3(0, 0, 120)


func _ready() -> void:
	build(_c)
	look(_c + Vector3(0, 1.1, 4.0), _c + Vector3(0, 1.4, -6.0))


func _process(delta: float) -> void:
	t += delta
	if t >= _next:
		_next += 2.0
		_n += 1
		var p := _c + Vector3(0, 0, -1.5) if _n % 2 == 1 else _c + Vector3(0.4, 0, 2.2)
		FX.splash(p, 2.5)
		Sfx.play(&"splash_big", p)
	if t > 8.5:
		print("TEST_DONE splashes=", _n)
		get_tree().quit()
