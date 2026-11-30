extends RefCounted
## Static layout of the underwater caves (pure data + cheap 2D queries).
## Shared by the caves module (res://caves/cave_system.gd builds the rock from it) and the
## world module (landmarks, decoration exclusion), so it must stay free of scene state.
##
## Every point is written as P(x, d, y): x and y are world metres, d is the shore distance
## (WorldInfo.get_shore_distance) so the caves follow the depth profile of the seabed.
##
## Cave definition keys:
##   id, name (Russian, shown by the HUD), mesa {cx, cd, rx, rd, top, sx, sd, round}
##   (an extruded rock plateau with a rounded footprint), mass_ell [[c, r]], mass_cap [[a, b, ra, rb]],
##   carve_ell / carve_tube (tunnels & chambers), add_cap (columns added back after carving),
##   noise_amp, carve_noise, entrances [{key, name, pos}], lights [[pos, color]], fauna [{...}],
##   path (fly-through camera path), shafts (fake light shafts through skylights).

const VERSION := 3
## Radius (m) around each entrance kept free of seabed decoration.
const ENTRANCE_CLEARING := 9.0


static func P(x: float, d: float, y: float) -> Vector3:
	return Vector3(x, y, WorldInfo.get_shore_z(x) + d)


static var _defs: Array = []
static var _boxes: Array = []


static func get_defs() -> Array:
	if not _defs.is_empty():
		return _defs
	_defs = [_firefly(), _cathedral(), _moon()]
	return _defs


# ------------------------------------------------------------------ A: reef drop-off cave

static func _firefly() -> Dictionary:
	var violet := Color(0.72, 0.38, 1.0)
	var cyan := Color(0.2, 0.92, 1.0)
	var green := Color(0.35, 1.0, 0.55)
	var amber := Color(1.0, 0.62, 0.22)
	return {
		"id": &"firefly", "name": "Грот Светлячков", "seed": 11,
		"mesa": {"cx": 40.0, "cd": 173.0, "rx": 36.0, "rd": 31.0, "top": -8.8, "sx": 0.0, "sd": -0.105, "round": 3.0},
		"mass_ell": [
			[P(26, 150, -8.0), Vector3(11, 3.2, 8)],
			[P(50, 152, -8.2), Vector3(13, 3.4, 9)],
			[P(35, 146, -7.2), Vector3(9, 2.4, 6)],
			[P(38, 176, -10.5), Vector3(15, 4, 12)],
			[P(62, 182, -12.0), Vector3(10, 4, 10)],
		],
		"mass_cap": [
			[P(20, 196, -14), P(18, 200, -48), 5.0, 6.5],
			[P(61, 198, -16), P(64, 203, -50), 5.0, 6.5],
			[P(8, 170, -13), P(4, 172, -40), 4.0, 6.0],
		],
		"carve_tube": [
			[[P(34, 128, -13.8), 5.0], [P(35, 143, -13.8), 4.4], [P(37, 152, -15.4), 4.6], [P(40, 160, -18.5), 5.0]],
			[[P(46, 176, -25.5), 5.0], [P(50, 187, -31.0), 4.8], [P(53, 197, -36.5), 5.2], [P(55, 214, -40.0), 6.0]],
		],
		"carve_ell": [
			[P(42, 168, -21.0), Vector3(14, 7.5, 12)],
			[P(29, 164, -17.5), Vector3(6.5, 4.5, 6)],
		],
		"add_cap": [
			[P(47, 166, -32), P(47, 166, -12), 1.5],
		],
		"noise_amp": 2.0, "carve_noise": 0.9,
		"entrances": [
			{"key": "cave_firefly_reef", "name": "Грот Светлячков — вход с рифа", "pos": P(34, 136, -13.8)},
			{"key": "cave_firefly_deep", "name": "Грот Светлячков — выход в бездну", "pos": P(54, 206, -38.5)},
		],
		"main": P(42, 168, -21.0),
		"lights": [
			[P(34, 162, -22), violet], [P(51, 170, -25), cyan], [P(44, 172, -14.5), Color(0.4, 0.72, 1.0)],
			[P(26, 164, -19), green], [P(49, 186, -35), cyan], [P(54, 200, -41), amber], [P(38, 151, -17.5), green],
		],
		"threads": [P(42, 168, -21.0), P(38, 157, -16.0), P(30, 164, -17.5)],
		"fauna": [
			{"type": &"school", "species": &"ghostfin", "count": 11, "pos": P(42, 168, -21.0), "radius": 7.0},
			{"type": &"school", "species": &"anglerfish", "count": 1, "pos": P(50, 188, -32.0), "radius": 4.0},
			{"type": &"giant_jelly", "pos": P(44, 168, -17.0), "radius": 4.0},
			{"type": &"giant_jelly", "pos": P(57, 222, -33.0), "radius": 10.0},
		],
		"path": [P(33, 112, -10.5), P(34, 128, -13.0), P(35, 143, -13.8), P(37, 152, -15.4), P(40, 161, -18.5),
			P(43, 168, -20.5), P(46, 176, -25.0), P(50, 187, -31.0), P(53, 197, -36.5), P(56, 214, -40.0), P(58, 232, -40.0)],
		"shafts": [],
	}


# ------------------------------------------------------------------ B: deep massif with a through-tunnel

static func _cathedral() -> Dictionary:
	var violet := Color(0.7, 0.35, 1.0)
	var cyan := Color(0.25, 0.9, 1.0)
	var teal := Color(0.2, 1.0, 0.8)
	var gold := Color(1.0, 0.74, 0.28)
	return {
		"id": &"cathedral", "name": "Чёрный Собор", "seed": 23,
		"mesa": {"cx": -40.0, "cd": 290.0, "rx": 30.0, "rd": 21.0, "top": -40.0, "sx": 0.0, "sd": 0.0, "round": 4.0},
		"mass_ell": [
			[P(-38, 290, -40), Vector3(18, 9, 14)],
			[P(-62, 296, -50), Vector3(8, 10, 7)],
			[P(-18, 282, -52), Vector3(8, 9, 7)],
		],
		"mass_cap": [
			[P(-52, 282, -42), P(-49, 285, -20), 9.0, 3.5],
			[P(-25, 298, -42), P(-28, 295, -26), 8.0, 3.0],
		],
		"carve_tube": [
			[[P(-84, 292, -51), 6.0], [P(-66, 291, -50), 5.6], [P(-52, 290, -49), 6.0], [P(-38, 290, -47.5), 6.5]],
			[[P(-38, 290, -47.5), 6.5], [P(-24, 289, -49), 5.8], [P(-10, 288, -50.5), 5.6], [P(8, 287, -52), 6.2]],
			# hidden side passage → secret grotto → narrow crack on the north wall
			[[P(-40, 285, -48.5), 3.1], [P(-47, 282, -47.5), 2.7], [P(-52, 280, -46.5), 3.0]],
			[[P(-52, 280, -46.5), 3.0], [P(-55, 276, -45.0), 2.5], [P(-58, 271, -43.5), 2.4], [P(-61, 264, -42.0), 2.8]],
		],
		"carve_ell": [
			[P(-38, 290, -47.0), Vector3(14, 8.5, 10)],
			[P(-52.5, 280, -46.5), Vector3(5.5, 4.2, 5)],
		],
		"add_cap": [
			[P(-33, 293, -60), P(-33, 293, -36), 1.6],
			[P(-44, 287.5, -60), P(-44, 287.5, -36), 1.8],
		],
		"noise_amp": 2.2, "carve_noise": 1.0,
		"entrances": [
			{"key": "cave_cathedral_west", "name": "Чёрный Собор — западные врата", "pos": P(-72, 291.5, -50.5)},
			{"key": "cave_cathedral_east", "name": "Чёрный Собор — восточные врата", "pos": P(-6, 288, -50.5)},
			{"key": "cave_cathedral_secret", "name": "Тайник Собора", "pos": P(-60, 267, -42.5)},
		],
		"main": P(-38, 290, -47.0),
		"lights": [
			[P(-30, 296, -51), violet], [P(-46, 284, -53), cyan], [P(-38, 290, -39), Color(0.5, 0.75, 1.0)],
			[P(-36, 297, -44), teal], [P(-62, 291, -55), Color(0.4, 1.0, 0.5)], [P(-14, 288, -55.5), cyan],
			[P(-53, 280, -50.5), gold],
		],
		"threads": [P(-38, 290, -45.0), P(-60, 291, -48.0)],
		"treasure": P(-52.5, 280, -46.5),
		"fauna": [
			{"type": &"school", "species": &"anglerfish", "count": 2, "pos": P(-38, 290, -50.0), "radius": 8.0},
			{"type": &"school", "species": &"emberfin", "count": 12, "pos": P(-52.5, 280, -46.5), "radius": 2.5},
			{"type": &"giant_jelly", "pos": P(-36, 291, -43.0), "radius": 6.0},
			{"type": &"giant_jelly", "pos": P(14, 287, -44.0), "radius": 10.0},
			{"type": &"school", "species": &"ghostfin", "count": 9, "pos": P(-64, 291, -50.0), "radius": 5.0},
		],
		"path": [P(-104, 293, -50), P(-84, 292, -51), P(-66, 291, -50), P(-52, 290, -49), P(-38, 290, -47.5),
			P(-24, 289, -49), P(-10, 288, -50.5), P(8, 287, -52), P(26, 286, -50)],
		"secret_path": [P(-36, 291, -48), P(-41, 285, -48.5), P(-47, 282, -47.5), P(-52, 280, -46.5),
			P(-55, 276, -45), P(-58, 271, -43.5), P(-61, 264, -42), P(-64, 254, -40)],
		"shafts": [],
	}


# ------------------------------------------------------------------ C: small reef grotto with a skylight

static func _moon() -> Dictionary:
	return {
		"id": &"moon", "name": "Лунный Грот", "seed": 37,
		"mesa": {"cx": -140.0, "cd": 128.0, "rx": 18.0, "rd": 13.0, "top": -7.2, "sx": 0.0, "sd": 0.0, "round": 3.0},
		"mass_ell": [
			[P(-140, 128, -6.8), Vector3(12, 2.8, 9)],
			[P(-150, 133, -8.0), Vector3(7, 2.5, 5)],
		],
		"mass_cap": [],
		"carve_tube": [
			[[P(-164, 125.5, -11.8), 3.9], [P(-150, 127, -12.0), 3.6], [P(-140, 128, -12.0), 4.0]],
			[[P(-140, 128, -12.0), 4.0], [P(-130, 129.5, -12.0), 3.4], [P(-116, 131, -11.8), 3.7]],
			[[P(-141, 126.5, -9.5), 1.6], [P(-141.5, 125.5, -1.5), 2.1]],
		],
		"carve_ell": [
			[P(-140, 128, -12.0), Vector3(8.5, 4.5, 7)],
		],
		"add_cap": [],
		"noise_amp": 1.4, "carve_noise": 0.6,
		"entrances": [
			{"key": "cave_moon_west", "name": "Лунный Грот — западный вход", "pos": P(-158, 126.5, -12.0)},
			{"key": "cave_moon_east", "name": "Лунный Грот — восточный вход", "pos": P(-122, 131, -12.0)},
		],
		"main": P(-140, 128, -12.0),
		"lights": [
			[P(-135, 131.5, -13.5), Color(0.3, 0.6, 1.0)], [P(-145, 125, -13.5), Color(0.75, 0.4, 1.0)],
		],
		"threads": [],
		"fauna": [
			{"type": &"school", "species": &"ghostfin", "count": 8, "pos": P(-140, 128, -11.5), "radius": 3.5},
		],
		"path": [P(-182, 124, -11.5), P(-164, 125.5, -11.8), P(-150, 127, -12), P(-140, 128, -12),
			P(-130, 129.5, -12), P(-116, 131, -11.8), P(-100, 133, -11.5)],
		"shafts": [[P(-141.5, 125.5, -2.5), P(-140.5, 127.5, -14.0), 1.5, 3.2]],
	}


# ------------------------------------------------------------------ shared queries

## Named cave entrances (merged into world.get_landmarks()).
static func get_landmarks() -> Dictionary:
	var out := {}
	for def in get_defs():
		for e in (def["entrances"] as Array):
			out[e["key"]] = e["pos"]
	return out


## 2D signed distance (metres, negative inside) from (x, z) to the nearest cave footprint
## (or entrance clearing).
## The world decorator skips seabed props where this is < margin.
static func footprint_distance(x: float, z: float) -> float:
	if _boxes.is_empty():
		for def in get_defs():
			var m: Dictionary = def["mesa"]
			var cx := float(m["cx"])
			var r := maxf(float(m["rx"]), float(m["rd"])) + 25.0
			var cz := WorldInfo.get_shore_z(cx) + float(m["cd"])
			_boxes.append(Rect2(cx - r, cz - r, r * 2.0, r * 2.0))
	var best := INF
	var defs := get_defs()
	for i in defs.size():
		if not (_boxes[i] as Rect2).has_point(Vector2(x, z)):
			continue
		var m: Dictionary = defs[i]["mesa"]
		var d := z - WorldInfo.get_shore_z(x)
		var qx := (x - float(m["cx"])) / float(m["rx"])
		var qz := (d - float(m["cd"])) / float(m["rd"])
		best = minf(best, (sqrt(qx * qx + qz * qz) - 1.0) * minf(float(m["rx"]), float(m["rd"])))
		# keep a clearing in front of every entrance so the mouths stay visible
		for e in (defs[i]["entrances"] as Array):
			var ep: Vector3 = e["pos"]
			best = minf(best, Vector2(x - ep.x, z - ep.z).length() - ENTRANCE_CLEARING)
	return best
