extends Node
## Visual effects service (autoload "FX"). OWNED BY MODULE 4 (boats/police/fx) —
## this is the agreed API; module 4 replaces the bodies with real effects.
## Every function is fire-and-forget and must be safe to call at any time
## (including from the main menu, with no camera, or while paused).
## Particle amounts must scale with GameSettings.get_q("particles").


## Water splash at the surface (breach, splashdown, people falling in, sinking boats).
func splash(_pos: Vector3, _size: float = 1.0) -> void:
	pass


## Rising air bubbles (underwater movement, bites, sinking objects).
func bubbles(_pos: Vector3, _amount: float = 1.0) -> void:
	pass


## Red cloud underwater / red spray above water when something is eaten.
func blood(_pos: Vector3, _amount: float = 1.0) -> void:
	pass


## Short white "chomp" burst + small chunks at the bite point.
func bite_burst(_pos: Vector3, _size: float = 1.0) -> void:
	pass


## Wood / fibreglass chunks (boat damage).
func debris(_pos: Vector3, _amount: float = 1.0, _color: Color = Color(0.5, 0.34, 0.2)) -> void:
	pass


## Fire + smoke burst (boat engine destroyed).
func explosion(_pos: Vector3, _size: float = 1.0) -> void:
	pass


## Bullet tracer line from muzzle to impact.
func tracer(_from: Vector3, _to: Vector3) -> void:
	pass


## Small spurt where a bullet hits (water column or spark).
func bullet_impact(_pos: Vector3, _on_water: bool = true) -> void:
	pass


## Foam wake on the water surface; call repeatedly (~10 Hz) while something moves at the surface.
func wake(_pos: Vector3, _direction: Vector3, _strength: float = 1.0) -> void:
	pass


## Sand puff (shark flopping on the beach, people running).
func sand_puff(_pos: Vector3, _amount: float = 1.0) -> void:
	pass


## Camera shake: adds trauma (0..1) that decays over `duration` seconds.
## Implemented on the current Camera3D via h_offset / v_offset only.
func shake(_trauma: float, _duration: float = 0.4) -> void:
	pass


## Brief slow-motion "hit stop" for heavy impacts.
func hit_stop(_duration: float = 0.05, _time_scale: float = 0.15) -> void:
	pass
