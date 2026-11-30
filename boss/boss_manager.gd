extends Node3D
## Megalodon spawner (v1.1, module A). Entry scene res://boss/boss_manager.tscn
## (instanced by main/game.gd, ctx key "boss"; on_game_ready(ctx) is optional).
##
## Rule: when the player crosses from the reef into the deep zone (WorldInfo.get_zone),
## roll `spawn_chance` (roll / spawn cooldowns, at most one boss alive). The boss appears in
## the open-ocean patrol band d = ZONE_REEF_END + band_min…band_max (the reef drop-off),
## ~spawn_distance metres away along the band, cruising at the surface so its dorsal fin is
## seen approaching. Sfx boss_alarm + EventBus.boss_spawned (the boss itself emits
## boss_engaged / boss_disengaged / boss_health_changed / boss_defeated). The boss is
## despawned when the player stays far away (and out of the fight) for `despawn_time`.
## Debug: force_spawn(at := Vector3.INF) -> Node3D.

const MegalodonScene = preload("res://boss/megalodon.tscn")

@export var enabled: bool = true
@export var spawn_chance: float = 0.3
## Seconds without a new boss after one was defeated (half of it after a despawn).
@export var spawn_cooldown: float = 150.0
## Seconds between two rolls (stops re-rolling while the player wobbles on the boundary).
@export var roll_cooldown: float = 25.0
@export var band_min: float = 20.0
@export var band_max: float = 30.0
@export var spawn_distance: float = 95.0
@export var min_spawn_distance: float = 60.0
@export var despawn_distance: float = 180.0
@export var despawn_time: float = 45.0

var player: Node3D
var boss: Node3D

var _rng := RandomNumberGenerator.new()
var _last_zone: StringName = &""
var _cooldown := 0.0
var _roll_cd := 0.0
var _far_t := 0.0
var _rolls := 0


func _ready() -> void:
	_rng.randomize()
	EventBus.player_spawned.connect(func(p: Node3D) -> void: player = p)
	EventBus.boss_defeated.connect(_on_boss_defeated)


func on_game_ready(ctx: Dictionary) -> void:
	var p: Variant = ctx.get("player")
	if p is Node3D:
		player = p


# ------------------------------------------------------------------ public

## Spawns the boss now (debug / tests). Returns the existing one if a boss is alive.
func force_spawn(at: Vector3 = Vector3.INF) -> Node3D:
	if is_boss_alive():
		return boss
	if not _player_ok():
		player = Edibles.get_player(get_tree())
	var pos := at
	var band := WorldInfo.ZONE_REEF_END + _rng.randf_range(band_min, band_max)
	if not at.is_finite():
		if not _player_ok():
			return null
		pos = _pick_spawn_point(band)
	else:
		band = WorldInfo.get_shore_distance(at.x, at.z)
	return _spawn(pos, band)


func get_boss() -> Node3D:
	return boss if boss and is_instance_valid(boss) else null


func is_boss_alive() -> bool:
	return boss != null and is_instance_valid(boss) and not boss.is_queued_for_deletion() \
		and not bool(boss.call("is_dead"))


func get_roll_count() -> int:
	return _rolls


# ------------------------------------------------------------------ loop

func _player_ok() -> bool:
	return player != null and is_instance_valid(player)


func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_roll_cd = maxf(0.0, _roll_cd - delta)
	if boss != null and not is_instance_valid(boss):
		boss = null
	if not _player_ok():
		player = Edibles.get_player(get_tree())
		if not _player_ok():
			return
	var zone := WorldInfo.get_zone(player.global_position)
	if _last_zone == &"reef" and zone == &"deep":
		_on_entered_deep()
	_last_zone = zone
	_update_despawn(delta, zone)


func _on_entered_deep() -> void:
	if not enabled or is_boss_alive() or _cooldown > 0.0 or _roll_cd > 0.0:
		return
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return
	_roll_cd = roll_cooldown
	_rolls += 1
	if _rng.randf() < spawn_chance:
		var band := WorldInfo.ZONE_REEF_END + _rng.randf_range(band_min, band_max)
		_spawn(_pick_spawn_point(band), band)


func _update_despawn(delta: float, zone: StringName) -> void:
	if not is_boss_alive():
		_far_t = 0.0
		return
	var fighting := bool(boss.call("is_engaged"))
	var far := player.global_position.distance_to(boss.global_position) > despawn_distance
	var ashore := zone == &"beach" or zone == &"shallows"
	if not fighting and (far or ashore):
		_far_t += delta * (1.0 if far else 0.5)
		if _far_t > despawn_time:
			boss.call("despawn")
			boss = null
			_far_t = 0.0
			_cooldown = spawn_cooldown * 0.5
	else:
		_far_t = 0.0


func _on_boss_defeated(b: Node3D, _pos: Vector3) -> void:
	if b == boss:
		_cooldown = spawn_cooldown


# ------------------------------------------------------------------ spawning

## A point on the patrol band (shore distance `band`) about spawn_distance from the player,
## along the drop-off so the fin approaches from the side.
func _pick_spawn_point(band: float) -> Vector3:
	var pp := player.global_position
	var y := WorldInfo.WATER_LEVEL - 2.0
	var best := Vector3.ZERO
	var best_score := -INF
	for attempt in 14:
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		var dist := spawn_distance * _rng.randf_range(0.9, 1.15)
		var x := pp.x + side * dist
		for k in 3:
			var z := WorldInfo.get_shore_z(x) + band
			var dz := z - pp.z
			var dx2 := dist * dist - dz * dz
			x = pp.x + side * (sqrt(dx2) if dx2 > 0.0 else dist * 0.5)
		x = clampf(x, WorldInfo.WORLD_MIN.x + 40.0, WorldInfo.WORLD_MAX.x - 40.0)
		var pos := Vector3(x, y, WorldInfo.get_shore_z(x) + band)
		pos.z = clampf(pos.z, WorldInfo.WORLD_MIN.y + 30.0, WorldInfo.WORLD_MAX.y - 30.0)
		var d := pos.distance_to(pp)
		var score := -absf(d - spawn_distance)
		if d < min_spawn_distance:
			score -= 200.0
		if WorldInfo.get_depth(pos.x, pos.z) < 20.0:
			score -= 300.0
		if WorldInfo.get_solid_distance(pos) < 20.0:
			score -= 400.0
		if score > best_score:
			best_score = score
			best = pos
	return best


func _spawn(pos: Vector3, band: float) -> Node3D:
	var b := MegalodonScene.instantiate() as Node3D
	add_child(b)
	b.global_position = pos
	var face := Vector3.FORWARD
	if _player_ok():
		face = player.global_position - pos
		b.call("setup", player, band, face)
	else:
		b.call("setup", null, band, face)
	boss = b
	_far_t = 0.0
	Sfx.play(&"boss_alarm")
	EventBus.boss_spawned.emit(b)
	return b
