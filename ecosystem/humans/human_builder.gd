extends RefCounted
## Builds the procedural human: a Skeleton3D with 11 bones and one rigidly-skinned
## mesh (one draw call per person). Geometry is cached per body/hair/hat variant;
## colours and clothing coverage are per-instance shader uniforms.

const MeshBuilder := preload("res://ecosystem/common/mesh_builder.gd")
const HUMAN_SHADER := preload("res://ecosystem/humans/human.gdshader")

enum { B_HIPS, B_CHEST, B_HEAD, B_UARM_L, B_FARM_L, B_UARM_R, B_FARM_R, B_THIGH_L, B_SHIN_L, B_THIGH_R, B_SHIN_R }
const BONE_NAMES := ["hips", "chest", "head", "upper_arm_l", "forearm_l", "upper_arm_r", "forearm_r",
	"thigh_l", "shin_l", "thigh_r", "shin_r"]
const BONE_PARENTS := [-1, 0, 1, 1, 3, 1, 5, 0, 7, 0, 9]

# Zones (UV2.x) — must match human.gdshader
enum { Z_SKIN, Z_EYES, Z_HAIR, Z_HAT, Z_GLASSES, Z_CHEST, Z_ABDOMEN, Z_PELVIS, Z_UARM, Z_FARM, Z_HAND,
	Z_THIGH_UP, Z_THIGH_LOW, Z_SHIN, Z_FOOT, Z_ACCENT, Z_PISTOL, Z_LIPS, Z_SHOULDERS }

## Coverage masks (bit = 1 << zone)
const M_BIKINI_TOP := 1 << Z_CHEST
const M_TANK := (1 << Z_CHEST) | (1 << Z_ABDOMEN) | (1 << Z_SHOULDERS)
const M_TSHIRT := M_TANK | (1 << Z_UARM)
const M_LONGSLEEVE := M_TSHIRT | (1 << Z_FARM)
const M_ONEPIECE_TOP := (1 << Z_CHEST) | (1 << Z_ABDOMEN)
const M_BIKINI_BOTTOM := 1 << Z_PELVIS
const M_TRUNKS := (1 << Z_PELVIS) | (1 << Z_THIGH_UP)
const M_SHORTS := M_TRUNKS | (1 << Z_THIGH_LOW)
const M_TROUSERS := M_SHORTS | (1 << Z_SHIN) | (1 << Z_FOOT)

const HAIR_NONE := 0
const HAIR_SHORT := 1
const HAIR_LONG := 2
const HAIR_BUN := 3
const HAIR_PONY := 4
const HAIR_CURLY := 5

const HAT_NONE := 0
const HAT_SUN := 1
const HAT_CAP := 2
const HAT_POLICE := 3
const HAT_SAILOR := 4
const HAT_SWIMCAP := 5
const HAT_BEANIE := 6   # v1.1 fisherman knit cap

## v1.1 extra gear geometry (part of the mesh cache key).
const GEAR_NONE := 0
const GEAR_FISHERMAN := 1   # rubber boots + bib-overall straps
const GEAR_SCIENTIST := 2   # lab coat tails + collar + badge / pen

static var _mesh_cache: Dictionary = {}
static var _material: ShaderMaterial


static func get_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = HUMAN_SHADER
	return _material


## Bone rest offsets (relative to parent) for a 1.75 m adult.
static func bone_offsets(female: bool) -> Array:
	var sh := 0.17 if female else 0.195
	return [
		Vector3(0, 0.95, 0),        # hips (relative to skeleton origin = feet)
		Vector3(0, 0.22, 0),        # chest
		Vector3(0, 0.33, 0),        # head (neck base)
		Vector3(-sh, 0.26, 0),      # upper arm L
		Vector3(0, -0.29, 0),       # forearm L
		Vector3(sh, 0.26, 0),       # upper arm R
		Vector3(0, -0.29, 0),       # forearm R
		Vector3(-0.095, -0.04, 0),  # thigh L
		Vector3(0, -0.43, 0),       # shin L
		Vector3(0.095, -0.04, 0),   # thigh R
		Vector3(0, -0.43, 0),       # shin R
	]


static func create_skeleton(female: bool) -> Skeleton3D:
	var sk := Skeleton3D.new()
	var offs := bone_offsets(female)
	for i in BONE_NAMES.size():
		sk.add_bone(BONE_NAMES[i])
		var idx := sk.get_bone_count() - 1
		if BONE_PARENTS[i] >= 0:
			sk.set_bone_parent(idx, BONE_PARENTS[i])
		sk.set_bone_rest(idx, Transform3D(Basis(), offs[i]))
	sk.reset_bone_poses()
	return sk


## Geometry key → cached ArrayMesh.
static func get_mesh(female: bool, hair: int, hat: int, glasses: bool, police: bool, gear: int = GEAR_NONE) -> ArrayMesh:
	var key := "%d_%d_%d_%d_%d_%d" % [int(female), hair, hat, int(glasses), int(police), gear]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m := _build(female, hair, hat, glasses, police, gear)
	_mesh_cache[key] = m
	return m


static func _global_rest(female: bool) -> Array:
	var offs := bone_offsets(female)
	var g: Array = []
	for i in offs.size():
		var p: int = BONE_PARENTS[i]
		if p >= 0:
			g.append((g[p] as Vector3) + (offs[i] as Vector3))
		else:
			g.append(offs[i])
	return g


static func _build(female: bool, hair: int, hat: int, glasses: bool, police: bool, gear: int = GEAR_NONE) -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.use_bones = true
	mb.use_uv2 = true
	var g := _global_rest(female)
	var w := Color.WHITE
	var fx := 0.9 if female else 1.0 # limb thickness factor
	var I := Basis()

	# ---------------- pelvis (hips bone)
	mb.bone = B_HIPS
	var hipw := 0.18 if female else 0.165
	_zone_loft(mb, Vector3.ZERO, [
		[0.835, 0.06, 0.05, Z_PELVIS],
		[0.87, hipw * 0.8, 0.095, Z_PELVIS],
		[0.91, hipw * 0.95, 0.108, Z_PELVIS],
		[0.95, hipw, 0.112, Z_PELVIS],
		[1.04, 0.14 if female else 0.15, 0.1, Z_PELVIS],
		[1.07, 0.135 if female else 0.148, 0.098, Z_ABDOMEN],
	], 14, true, false)

	# ---------------- torso (chest bone)
	mb.bone = B_CHEST
	var chest_w := 0.155 if female else 0.178
	var sh_w := 0.165 if female else 0.2
	_zone_loft(mb, Vector3.ZERO, [
		[1.02, 0.14 if female else 0.15, 0.1, Z_ABDOMEN],
		[1.12, 0.142 if female else 0.155, 0.105, Z_ABDOMEN],
		[1.18, chest_w * 0.98, 0.11, Z_ABDOMEN],
		[1.18, chest_w * 0.98, 0.11, Z_CHEST],
		[1.25, chest_w, 0.118, Z_CHEST],
		[1.32, chest_w * 1.02, 0.12, Z_CHEST],
		[1.32, chest_w * 1.02, 0.12, Z_SHOULDERS],
		[1.39, sh_w, 0.112, Z_SHOULDERS],
		[1.44, sh_w * 0.9, 0.1, Z_SHOULDERS],
		[1.475, sh_w * 0.55, 0.075, Z_SHOULDERS],
		[1.495, 0.06, 0.055, Z_SHOULDERS],
	], 14, false, true)
	if female:
		mb.part = Z_CHEST
		for s in [-1.0, 1.0]:
			mb.ellipsoid(Transform3D(I, Vector3(s * 0.052, 1.262, -0.08)), Vector3(0.052, 0.05, 0.045), w, 6, 10)
	if police:
		mb.part = Z_ACCENT
		mb.box(Transform3D(I, Vector3(-0.075, 1.3, -0.122)), Vector3(0.045, 0.055, 0.012), w)
		mb.bone = B_HIPS
		mb.part = Z_PISTOL
		_zone_loft(mb, Vector3.ZERO, [[1.0, 0.158, 0.108, Z_PISTOL], [1.045, 0.152, 0.104, Z_PISTOL]], 14, false, false)
		mb.part = Z_ACCENT
		mb.box(Transform3D(I, Vector3(0, 1.022, -0.108)), Vector3(0.05, 0.035, 0.012), w)
		mb.bone = B_CHEST

	# ---------------- head (head bone)
	mb.bone = B_HEAD
	var hc := Vector3(0, 1.645, 0)
	_zone_loft(mb, Vector3.ZERO, [[1.45, 0.055, 0.052, Z_SKIN], [1.58, 0.05, 0.05, Z_SKIN]], 10, false, false)
	mb.part = Z_SKIN
	mb.ellipsoid(Transform3D(I, hc), Vector3(0.09, 0.113, 0.103), w, 10, 14)
	mb.ellipsoid(Transform3D(I, hc + Vector3(0, -0.055, -0.035)), Vector3(0.06, 0.05, 0.06), w, 6, 10) # jaw
	mb.ellipsoid(Transform3D(I, hc + Vector3(0, -0.012, -0.1)), Vector3(0.015, 0.026, 0.024), w, 5, 8) # nose
	for s in [-1.0, 1.0]:
		mb.ellipsoid(Transform3D(I, hc + Vector3(s * 0.09, 0.0, 0.005)), Vector3(0.014, 0.028, 0.02), w, 4, 6) # ear
	mb.part = Z_EYES
	for s in [-1.0, 1.0]:
		mb.ellipsoid(Transform3D(I, hc + Vector3(s * 0.034, 0.02, -0.088)), Vector3(0.014, 0.012, 0.01), w, 4, 6)
	mb.part = Z_LIPS
	mb.ellipsoid(Transform3D(I, hc + Vector3(0, -0.06, -0.092)), Vector3(0.024, 0.008, 0.01), w, 4, 6)
	mb.part = Z_HAIR
	for s in [-1.0, 1.0]:
		mb.ellipsoid(Transform3D(I, hc + Vector3(s * 0.035, 0.045, -0.094)), Vector3(0.022, 0.006, 0.007), w, 3, 6) # brows
	match hair:
		HAIR_SHORT:
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.025, 0.012)), Vector3(0.097, 0.1, 0.106), w, 8, 12)
		HAIR_LONG:
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.025, 0.012)), Vector3(0.099, 0.102, 0.108), w, 8, 12)
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, -0.11, 0.06)), Vector3(0.1, 0.17, 0.055), w, 8, 12)
		HAIR_BUN:
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.025, 0.012)), Vector3(0.097, 0.1, 0.106), w, 8, 12)
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.11, 0.07)), Vector3(0.052, 0.05, 0.052), w, 6, 8)
		HAIR_PONY:
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.025, 0.012)), Vector3(0.097, 0.1, 0.106), w, 8, 12)
			mb.ellipsoid(Transform3D(Basis(Vector3.RIGHT, 0.5), hc + Vector3(0, -0.04, 0.13)), Vector3(0.035, 0.1, 0.035), w, 6, 8)
		HAIR_CURLY:
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.045, 0.015)), Vector3(0.122, 0.118, 0.125), w, 8, 12)
			for k in 7:
				var a := float(k) / 7.0 * TAU
				mb.ellipsoid(Transform3D(I, hc + Vector3(cos(a) * 0.1, 0.07 + sin(a * 2.0) * 0.02, sin(a) * 0.1 + 0.015)), Vector3.ONE * 0.045, w, 4, 6)
	mb.part = Z_HAT
	match hat:
		HAT_SUN:
			mb.cylinder(Transform3D(I, hc + Vector3(0, 0.07, 0.005)), 0.09, 0.106, 0.09, w, 14, true)
			mb.ring(Transform3D(I, hc + Vector3(0, 0.07, 0.005)), 0.1, 0.23, 0.01, w, 20)
		HAT_CAP:
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.05, 0.005)), Vector3(0.104, 0.085, 0.112), w, 8, 12)
			mb.box(Transform3D(Basis(Vector3.RIGHT, 0.12), hc + Vector3(0, 0.055, -0.15)), Vector3(0.15, 0.012, 0.1), w)
		HAT_POLICE:
			mb.cylinder(Transform3D(I, hc + Vector3(0, 0.045, 0.0)), 0.06, 0.106, 0.112, w, 14, false)
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.11, 0.0)), Vector3(0.128, 0.028, 0.132), w, 6, 14)
			mb.part = Z_PISTOL
			mb.box(Transform3D(Basis(Vector3.RIGHT, 0.25), hc + Vector3(0, 0.045, -0.13)), Vector3(0.15, 0.01, 0.07), w)
			mb.part = Z_ACCENT
			mb.box(Transform3D(I, hc + Vector3(0, 0.085, -0.112)), Vector3(0.03, 0.03, 0.01), w)
		HAT_SAILOR:
			mb.cylinder(Transform3D(I, hc + Vector3(0, 0.055, 0.0)), 0.065, 0.104, 0.106, w, 14, true)
			mb.ring(Transform3D(I, hc + Vector3(0, 0.055, 0.0)), 0.1, 0.13, 0.03, w, 16)
		HAT_SWIMCAP:
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.03, 0.01)), Vector3(0.1, 0.103, 0.109), w, 8, 12)
		HAT_BEANIE:
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.05, 0.008)), Vector3(0.106, 0.1, 0.114), w, 8, 12)
			mb.cylinder(Transform3D(I, hc + Vector3(0, 0.022, 0.008)), 0.05, 0.112, 0.11, w, 14, false)
			mb.ellipsoid(Transform3D(I, hc + Vector3(0, 0.15, 0.01)), Vector3(0.028, 0.022, 0.028), w, 4, 6)
	if glasses:
		mb.part = Z_GLASSES
		for s in [-1.0, 1.0]:
			mb.ellipsoid(Transform3D(I, hc + Vector3(s * 0.036, 0.02, -0.1)), Vector3(0.03, 0.02, 0.008), w, 4, 8)
		mb.box(Transform3D(I, hc + Vector3(0, 0.025, -0.104)), Vector3(0.03, 0.006, 0.006), w)

	# ---------------- arms
	for side in [-1.0, 1.0]:
		var ua: int = B_UARM_L if side < 0.0 else B_UARM_R
		var fa: int = B_FARM_L if side < 0.0 else B_FARM_R
		var sp: Vector3 = g[ua]
		var ep: Vector3 = g[fa]
		mb.bone = ua
		mb.part = Z_UARM
		mb.ellipsoid(Transform3D(I, sp + Vector3(-side * 0.008, -0.03, 0)), Vector3(0.056, 0.055, 0.058) * fx, w, 6, 10)
		_zone_loft(mb, Vector3(sp.x, 0, sp.z), [
			[sp.y - 0.02, 0.055 * fx, 0.054 * fx, Z_UARM],
			[sp.y - 0.15, 0.052 * fx, 0.05 * fx, Z_UARM],
			[ep.y + 0.01, 0.043 * fx, 0.043 * fx, Z_UARM],
		], 9, false, false)
		mb.bone = fa
		mb.part = Z_FARM
		mb.ellipsoid(Transform3D(I, ep), Vector3.ONE * 0.042 * fx, w, 5, 8)
		_zone_loft(mb, Vector3(ep.x, 0, ep.z), [
			[ep.y, 0.043 * fx, 0.043 * fx, Z_FARM],
			[ep.y - 0.1, 0.042 * fx, 0.039 * fx, Z_FARM],
			[ep.y - 0.24, 0.031 * fx, 0.028 * fx, Z_FARM],
		], 9, false, true)
		mb.part = Z_HAND
		mb.ellipsoid(Transform3D(I, ep + Vector3(0, -0.31, -0.005)), Vector3(0.026, 0.06, 0.045) * fx, w, 6, 8)
		mb.ellipsoid(Transform3D(Basis(Vector3.FORWARD, side * 0.5), ep + Vector3(side * 0.006, -0.275, -0.04)), Vector3(0.012, 0.03, 0.012), w, 4, 6)
		if police and side > 0.0:
			mb.part = Z_PISTOL
			mb.box(Transform3D(I, ep + Vector3(0, -0.39, -0.025)), Vector3(0.028, 0.16, 0.04), w)
			mb.box(Transform3D(I, ep + Vector3(0, -0.33, 0.01)), Vector3(0.026, 0.035, 0.06), w)

	# ---------------- legs
	for side in [-1.0, 1.0]:
		var th: int = B_THIGH_L if side < 0.0 else B_THIGH_R
		var sh: int = B_SHIN_L if side < 0.0 else B_SHIN_R
		var hp: Vector3 = g[th]
		var kp: Vector3 = g[sh]
		var thick := 1.08 if female else 1.0
		mb.bone = th
		_zone_loft(mb, Vector3(hp.x, 0, hp.z), [
			[hp.y + 0.03, 0.09 * thick, 0.09 * thick, Z_THIGH_UP],
			[hp.y - 0.12, 0.083 * thick, 0.083 * thick, Z_THIGH_UP],
			[hp.y - 0.12, 0.083 * thick, 0.083 * thick, Z_THIGH_LOW],
			[kp.y + 0.03, 0.058, 0.058, Z_THIGH_LOW],
		], 10, true, false)
		mb.bone = sh
		mb.part = Z_SHIN
		mb.ellipsoid(Transform3D(I, kp), Vector3.ONE * 0.056, w, 5, 8)
		_zone_loft(mb, Vector3(kp.x, 0, kp.z), [
			[kp.y, 0.056, 0.056, Z_SHIN],
			[kp.y - 0.11, 0.06 * fx, 0.062 * fx, Z_SHIN],
			[kp.y - 0.38, 0.034, 0.034, Z_SHIN],
		], 9, false, true)
		mb.part = Z_FOOT
		mb.ellipsoid(Transform3D(I, Vector3(kp.x, 0.035, -0.04)), Vector3(0.043, 0.036, 0.115), w, 6, 10)

	if gear == GEAR_FISHERMAN:
		_fisherman_gear(mb, g, female)
	elif gear == GEAR_SCIENTIST:
		_scientist_gear(mb, g, female)

	var mesh := mb.commit()
	return mesh


## Rubber boots (shoe colour, up to below the knee) + bib straps (bottom colour).
static func _fisherman_gear(mb: MeshBuilder, g: Array, female: bool) -> void:
	var w := Color.WHITE
	var I := Basis()
	for side in [-1.0, 1.0]:
		var sh: int = B_SHIN_L if side < 0.0 else B_SHIN_R
		var kp: Vector3 = g[sh]
		mb.bone = sh
		mb.part = Z_FOOT
		mb.loft(Transform3D(I, Vector3(kp.x, 0, kp.z)), [
			[0.03, 0.05, 0.05, w], [kp.y - 0.38, 0.05, 0.052, w], [kp.y - 0.2, 0.066, 0.066, w],
			[kp.y - 0.1, 0.072, 0.072, w], [kp.y - 0.09, 0.064, 0.064, w]], 10, true, false)
		mb.ellipsoid(Transform3D(I, Vector3(kp.x, 0.045, -0.05)), Vector3(0.052, 0.045, 0.13), w, 6, 10)
		# straps over the shoulders (bottom colour → Z_PELVIS zone)
		mb.bone = B_CHEST
		mb.part = Z_PELVIS
		var sx: float = side * (0.07 if female else 0.08)
		mb.box(Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(sx, 1.34, -0.116)), Vector3(0.035, 0.26, 0.012), w)
		mb.box(Transform3D(Basis(Vector3.RIGHT, -0.1), Vector3(sx, 1.33, 0.118)), Vector3(0.035, 0.28, 0.012), w)
		mb.box(Transform3D(I, Vector3(sx, 1.47, 0.0)), Vector3(0.036, 0.012, 0.2), w)
	# bib pocket + buckles
	mb.part = Z_ACCENT
	mb.box(Transform3D(I, Vector3(0, 1.22, -0.124)), Vector3(0.1, 0.07, 0.01), w)


## Lab coat: tails around the hips (top colour), collar, badge and a pen.
static func _scientist_gear(mb: MeshBuilder, g: Array, female: bool) -> void:
	var w := Color.WHITE
	var I := Basis()
	mb.bone = B_HIPS
	var hw := 0.19 if female else 0.18
	mb.part = Z_ABDOMEN
	mb.loft(Transform3D(I, Vector3.ZERO), [
		[0.66, hw * 1.18, 0.15, w], [0.8, hw * 1.12, 0.14, w], [0.95, hw * 1.04, 0.13, w],
		[1.06, hw * 0.92, 0.12, w]], 14, false, false)
	mb.bone = B_CHEST
	for side in [-1.0, 1.0]:
		mb.box(Transform3D(Basis(Vector3.FORWARD, side * 0.35), Vector3(side * 0.06, 1.46, -0.085)), Vector3(0.07, 0.06, 0.02), w)
	mb.part = Z_ACCENT
	mb.box(Transform3D(I, Vector3(-0.08, 1.27, -0.125)), Vector3(0.05, 0.07, 0.008), w)
	mb.part = Z_PISTOL
	mb.box(Transform3D(I, Vector3(0.085, 1.3, -0.122)), Vector3(0.01, 0.08, 0.01), w)


## Loft whose rings carry a zone id instead of a colour: [y, rx, rz, zone].
static func _zone_loft(mb: MeshBuilder, offset: Vector3, rings: Array, segs: int, cap_bottom: bool, cap_top: bool) -> void:
	# Split into runs of equal zone so each run gets its own part id.
	var run: Array = []
	var cur_zone: int = int(rings[0][3])
	for r in rings:
		var z: int = int(r[3])
		if z != cur_zone and run.size() > 0:
			_emit_run(mb, offset, run, cur_zone, segs, cap_bottom and run[0] == rings[0], false)
			run = [run[run.size() - 1].duplicate()]
			run[0][3] = z
			cur_zone = z
		run.append(r)
	if run.size() > 1:
		_emit_run(mb, offset, run, cur_zone, segs, cap_bottom and run[0] == rings[0], cap_top)


static func _emit_run(mb: MeshBuilder, offset: Vector3, run: Array, zone: int, segs: int, cap_b: bool, cap_t: bool) -> void:
	mb.part = zone
	var lr: Array = []
	for r in run:
		lr.append([float(r[0]), float(r[1]), float(r[2]), Color.WHITE])
	var start := mb.verts.size()
	mb.loft(Transform3D(Basis(), offset), lr, segs, cap_b, cap_t)
	# store rest-height in UV.y (used for stripes)
	for i in range(start, mb.verts.size()):
		mb.uvs[i] = Vector2(mb.uvs[i].x, mb.verts[i].y)
