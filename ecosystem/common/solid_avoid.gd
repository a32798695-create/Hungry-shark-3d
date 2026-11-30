extends RefCounted
## Steering helpers around WorldInfo solids (cave rock, see WorldInfo.register_solid).
## WorldInfo.get_solid_distance() is INF (and almost free) away from every solid, so callers
## can use these per frame; the gradient (4 extra lookups) is only computed near rock.
##   const SolidAvoid := preload("res://ecosystem/common/solid_avoid.gd")

## Unit vector pointing away from the nearest rock surface at `p` (d0 = distance at p).
static func gradient(p: Vector3, d0: float, e: float = 0.5) -> Vector3:
	var gx := _d(p + Vector3(e, 0, 0), d0, e) - _d(p - Vector3(e, 0, 0), d0, e)
	var gy := _d(p + Vector3(0, e, 0), d0, e) - _d(p - Vector3(0, e, 0), d0, e)
	var gz := _d(p + Vector3(0, 0, e), d0, e) - _d(p - Vector3(0, 0, e), d0, e)
	var g := Vector3(gx, gy, gz)
	return g.normalized() if g.length_squared() > 1e-10 else Vector3.UP


static func _d(p: Vector3, d0: float, e: float) -> float:
	var d := WorldInfo.get_solid_distance(p)
	return d if d < 1e9 else d0 + e


## Repulsion (direction × 0..2 strength) when closer than `clearance` to rock, else ZERO.
static func repulsion(p: Vector3, clearance: float) -> Vector3:
	var d := WorldInfo.get_solid_distance(p)
	if d >= clearance:
		return Vector3.ZERO
	return gradient(p, d) * clampf((clearance - d) / maxf(clearance, 0.01), 0.0, 2.0)


## Hard constraint: returns `p` moved out of the rock so it is at least `min_dist` away.
static func resolve(p: Vector3, min_dist: float) -> Vector3:
	var d := WorldInfo.get_solid_distance(p)
	if d >= min_dist:
		return p
	return p + gradient(p, d) * (min_dist - d)


## Removes the part of velocity `v` that points into the rock at `p` (slides along walls).
static func slide(p: Vector3, v: Vector3, clearance: float) -> Vector3:
	var d := WorldInfo.get_solid_distance(p)
	if d >= clearance:
		return v
	var g := gradient(p, d)
	var vn := v.dot(g)
	return v - g * vn if vn < 0.0 else v


static func is_free(p: Vector3, margin: float) -> bool:
	return WorldInfo.get_solid_distance(p) > margin
