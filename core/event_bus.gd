extends Node
## Global signal bus (autoload "EventBus").
##
## Modules never reference each other directly for notifications — they emit and
## listen here. Emitting a signal that nobody listens to is always safe.
## See docs/ARCHITECTURE.md for who emits what.

# ------------------------------------------------------------------ game flow
signal game_started()
signal game_paused(paused: bool)
signal game_over(stats: Dictionary)
signal settings_changed(key: StringName)
signal quality_changed(level: int)

# ------------------------------------------------------------------ player
signal player_spawned(player: Node3D)
## Emitted by the player whenever HP / hunger / stamina change noticeably (or at ~10 Hz).
signal player_stats_changed(hp: float, max_hp: float, hunger: float, max_hunger: float, stamina: float, max_stamina: float)
signal player_damaged(amount: float, source: Node, hp: float, max_hp: float)
signal player_healed(amount: float, hp: float, max_hp: float)
signal player_died(cause: String)
## The player performed a bite / lunge. `hit` = something was eaten or damaged.
signal player_bite(position: Vector3, hit: bool)
signal player_boost_changed(active: bool)
## Shark left the water going up (breach). speed in m/s.
signal player_breached(position: Vector3, speed: float)
## Shark re-entered the water from the air / beach.
signal player_splashdown(position: Vector3, speed: float)
signal player_land_changed(on_land: bool)
signal player_underwater_changed(underwater: bool)

# ------------------------------------------------------------------ eating / score
## Emitted by GameState.register_kill() — do not emit directly.
signal prey_eaten(kind: StringName, position: Vector3, score: int)
signal score_changed(score: int)
signal combo_changed(combo: int, multiplier: float)
## 0..1 fill of the frenzy meter (fills with combo kills).
signal frenzy_progress(ratio: float)
signal frenzy_started(duration: float)
signal frenzy_ended()

# ------------------------------------------------------------------ ecosystem
signal human_panicked(position: Vector3)
signal enemy_shark_aggro(shark: Node3D)
signal enemy_shark_health_changed(shark: Node3D, hp: float, max_hp: float)
signal enemy_shark_killed(shark: Node3D, position: Vector3)

# ------------------------------------------------------------------ boats / police
signal boat_damaged(boat: Node3D, hp_ratio: float)
signal boat_sunk(boat: Node3D, position: Vector3, is_police: bool)
signal wanted_level_changed(level: int, heat: float)
signal police_shot(from: Vector3, to: Vector3, hit_player: bool)

# ------------------------------------------------------------------ fx / camera / hud
signal camera_shake_requested(trauma: float, duration: float)
## Big centered message on the HUD ("БЕЗУМИЕ!", "ПОЛИЦИЯ!").
signal show_message(text: String, color: Color, duration: float)
## Small popup text in the world ("+25") — HUD projects it to the screen.
signal floating_text(world_position: Vector3, text: String, color: Color)
