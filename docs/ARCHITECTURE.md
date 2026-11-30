# Apex Bite — architecture & module contracts

Godot **4.3+**, renderer **Mobile** (Vulkan), Android **landscape** (sensor landscape),
base resolution 1280×720, stretch `canvas_items` / `expand`. All UI text is Russian.
Everything visual is generated procedurally (`SurfaceTool` / `ArrayMesh`, shaders,
`NoiseTexture2D`, `GradientTexture`), except the CC0 model
`res://assets/models/downloaded/barramundi_fish.glb` (Khronos sample, CC0) and the OFL fonts in
`res://assets/fonts/` (`RussoOne-Regular.ttf` = display/title font, `Rubik-Variable.ttf` = UI font,
already the project-wide default font, supports Cyrillic).

## Folder ownership (strict — never write outside your folders)

| Folder | Owner |
|---|---|
| `core/`, `main/`, `docs/`, `project.godot`, `export_presets.cfg`, `assets/` | integrator (lead) |
| `world/` | Module 1 — world, water, graphics presets, main-menu 3D scene |
| `player/`, `ui/` | Module 2 — shark controller, animation, stats, camera, HUD, menus |
| `ecosystem/` | Module 3 — fish (boids), turtles, rays, deep fish, birds, humans, enemy sharks |
| `boats/`, `fx/` | Module 4 — boats, sinking, wanted system, police, particles, camera shake |

Inside your folder use any sub-structure (`scripts/`, `shaders/`, `tests/`…). Test scenes go in
`<module>/tests/`. **Do not edit `core/`, `main/` or `project.godot`.** If you need something there,
say so in your final report. Do not run git commands that change state (commit/checkout/stash).

## Autoloads (defined in project.godot, in this order)

| Name | File | Purpose |
|---|---|---|
| `EventBus` | `core/event_bus.gd` | all cross-module signals (read the file) |
| `GameSettings` | `core/game_settings.gd` | quality presets (`get_q(key)`), volumes, joystick sensitivity, `vibrate()` |
| `WorldInfo` | `core/world_info.gd` | shoreline, terrain height, depth zones, waves, spawn helpers |
| `GameState` | `core/game_state.gd` | score, kills, wanted mirror, pause, scene flow, game over |
| `Sfx` | `core/sfx.gd` | procedural sounds: `Sfx.play(&"bite", pos)` |
| `FX` | `fx/fx.gd` | visual effects API (module 4 implements) |

`class_name Edibles` (`core/edibles.gd`) — edible / damageable contracts + nutrition table.

## World layout (see WorldInfo)

* Water surface y = 0 (+ waves). Land is towards **−Z**, open ocean towards **+Z**.
* `d = WorldInfo.get_shore_distance(x, z)`: `d < -1.5` beach, `< 45` shallows (0..−6 m),
  `< 165` reef/shelf (−6..−25 m, corals, wrecks), beyond = deep ocean (−45..−75 m, dark).
* Playable rectangle `WORLD_MIN (-320,-130)` .. `WORLD_MAX (320,520)` (x,z). Player spawns at
  `WorldInfo.PLAYER_SPAWN` (in the shallows, facing +Z by default).
* `WorldInfo.get_terrain_height(x,z)` is THE terrain. Module 1 builds the visible mesh and collision
  from it (it may add purely visual micro-detail in shaders, never change the shape).
* Waves: `WorldInfo.get_wave_height(x,z)` / `get_water_height(x,z)`; the shader version is
  `res://core/shaders/waves.gdshaderinc` (`#include` it; it declares `global uniform float wave_time`).

## Physics layers

1 `world` (terrain, static props) · 2 `player` · 3 `npc` · 4 `boats` · 5 `debris` · 6 `triggers`.
The player's CharacterBody3D collides with layer 1 only; boats detect the shark with their own
Area3D (mask 2). NPCs mostly move kinematically using WorldInfo (no physics needed).

## Groups

`player` · `edible` · `damageable` · `human` · `fish_school` · `enemy_shark` · `boat` ·
`police_boat` · `bird`.

## Game composition

`res://main/game.tscn` (`main/game.gd`) instances, in order:

| Path | Root type | Owner |
|---|---|---|
| `res://world/world.tscn` | Node3D | M1 |
| `res://player/shark.tscn` | CharacterBody3D (group `player`) | M2 |
| `res://player/shark_camera.tscn` | Camera3D with `set_target(node)` | M2 |
| `res://ecosystem/ecosystem.tscn` | Node3D | M3 |
| `res://boats/boat_manager.tscn` | Node3D | M4 |
| `res://ui/hud.tscn` | CanvasLayer (process_mode ALWAYS for pause menu) | M2 |

Then calls `on_game_ready(ctx: Dictionary)` on each root that has it
(`ctx` keys: game, world, player, camera, ecosystem, boats, hud), then emits
`EventBus.player_spawned(player)` and `EventBus.game_started()`.

`res://main/main_menu.tscn` instances `res://world/menu/menu_scene.tscn` (M1: live 3D beach with
its own Camera3D, WorldEnvironment, NPCs, background shark) and `res://ui/main_menu_ui.tscn`
(M2: Control, UI strictly on the LEFT: big stylised title, «ИГРАТЬ», «НАСТРОЙКИ»).
The menu UI calls `GameState.start_game()`.

Missing module scenes are skipped with a warning, so every module must also work on its own via
its test scene.

**Build node trees in code** (`_ready()` creating nodes) and keep `.tscn` files minimal
(root node + script). Hand-written `.tscn` files must use `format=3` and be valid.

## Cross-module APIs (implement exactly; callers must tolerate a missing module)

### Player — `res://player/shark.gd` (M2), CharacterBody3D, group `player`
```gdscript
var max_hp := 300.0
var hp: float
func apply_damage(amount: float, source: Node = null, hit_position := Vector3.ZERO) -> void  # ignored in frenzy
func heal(amount: float) -> void
func apply_knockback(impulse: Vector3) -> void
func is_dead() -> bool
func is_underwater() -> bool       # body centre below the local wave surface
func is_airborne() -> bool         # above water, not on land (breach / jump)
func is_on_land() -> bool          # resting / flopping on the beach
func is_frenzy() -> bool
func get_bite_size() -> float      # max Edibles size it can swallow (≈ 2.2 for a 4.5 m shark)
func get_bite_damage() -> float
func get_body_length() -> float
func get_mouth_node() -> Node3D    # Marker3D at the mouth, follows the jaw (prey attaches here)
func get_forward() -> Vector3      # unit vector the head points to
# + `velocity` (CharacterBody3D)
```

### Shark visual — `res://player/shark_visual.tscn` / `shark_visual.gd` (M2), Node3D
Reused by enemy sharks (M3) and the menu scene (M1). Faces −Z (Godot forward). Origin at body centre.
```gdscript
@export var species: StringName = &"great_white"   # &"great_white", &"tiger", &"hammerhead", &"mako"
@export var body_length: float = 4.5                # metres, rebuilds mesh when changed before _ready
func set_swim(speed_ratio: float) -> void           # 0 idle … 1 cruise … 2 boost: tail beat freq/amp
func set_turn(turn: float) -> void                  # -1..1 lateral body bend
func set_mouth_open(amount: float) -> void          # 0..1
func play_bite() -> void                            # fast snap
func flash_damage() -> void                         # brief red/white flash
func set_tint(color: Color) -> void                 # optional body tint (enemy variants)
```

### Human — `res://ecosystem/humans/human.tscn` (M3), Node3D root with `human.gd`, groups `human`, `edible`
Used by M3 (beach), M1 (menu scene, no gameplay) and M4 (boat passengers, police officers).
```gdscript
@export var outfit: StringName = &"beach"   # &"beach", &"swimmer", &"sailor", &"police"
@export var initial_mode: StringName = &"walk"
func set_mode(mode: StringName) -> void
#   &"walk" (stroll on sand), &"sunbathe" (lying on towel), &"sit" (static, on lounger / in boat),
#   &"stand" (static, e.g. police on deck), &"aim" (police pointing a pistol),
#   &"swim" (surface swimming), &"overboard" (just fell in water: splashes, swims to shore / flails),
#   &"panic" (run away from the shark, screaming), &"menu" (ambient, never panics)
func set_edible(enabled: bool) -> void   # passengers on a boat are not edible until overboard
func get_kind() -> StringName            # &"police" for outfit police, else &"human"
```
Edible kind `&"human"` / `&"police"`. When consumed on land/air while the eater has
`get_mouth_node()`, the human attaches to the mouth, struggles ~1.5 s, then disappears with
`FX.blood`. M4 reparents humans freely (`reparent()` keeps global transform).

### Enemy shark — `res://ecosystem/sharks/enemy_shark.tscn` (M3), groups `enemy_shark`, `damageable`
Implements `apply_damage`, `get_hit_radius`, `is_dead`. Has a floating HP bar. Attacks the player via
`player.apply_damage()`. On death emits `EventBus.enemy_shark_killed`, floats as a carcass that joins
group `edible` (kind `&"shark"`) until eaten.

### Boats — `res://boats/boat.tscn` (M4), RigidBody3D, groups `boat`, `damageable` (+`police_boat`)
Buoyancy from `WorldInfo.get_water_height`, hull HP, heel/tilt, sinking. The shark damages boats by
biting (`apply_damage` via `Edibles.find_damageables`) and by ramming (the boat's Area3D detects the
player body moving fast, especially when airborne). Emits `boat_damaged`, `boat_sunk`.

### Wanted system (M4) — inside `boat_manager`
Listens to `EventBus.prey_eaten` (kinds human/police) and `boat_sunk`; heat decays over time;
level 0–5 → `GameState.set_wanted(level, heat)` (which emits `wanted_level_changed`). Spawns police
boats by level; police shoot with tracers (`FX.tracer`, `Sfx.play(&"gunshot")`,
`EventBus.police_shot`) and call `player.apply_damage()`.

### FX (M4) — `FX` autoload, see `fx/fx.gd` for the API. Camera shake works by changing ONLY
`Camera3D.h_offset` / `v_offset` of `get_viewport().get_camera_3d()`; the shark camera (M2) must
never write those two properties. Anyone may call `FX.shake()` or emit `EventBus.camera_shake_requested`.

### Graphics presets (M1) — `res://world/graphics/graphics_applier.gd`
A Node placed in both `world.tscn` and `menu_scene.tscn`; applies `GameSettings.get_preset()` to
the WorldEnvironment / sun / viewport (msaa, scaling_3d_scale) / water material / caustics /
god rays / fog and re-applies on `EventBus.quality_changed`. The shark camera (M2) sets
`far = GameSettings.get_q("view_distance")`. Other modules scale counts with
`get_q("particles")`, `get_q("creature_density")`, `get_q("detail_density")`.

Note: the Mobile renderer has no Environment SSR / volumetric fog. Apply them only when the
active renderer is Forward+ (Godot 4.3 has no runtime query for it: read the project setting
`rendering/renderer/rendering_method`, or its `.mobile` override on mobile platforms); on Mobile
use the shader fallbacks (screen-space reflections in the water shader, dense depth/height fog +
light shafts).

## Scoring / eating flow
1. Player bites → `Edibles.query(get_tree(), mouth_pos, reach, get_bite_size())`.
2. For the chosen entry → `Edibles.consume(entry, self)` → result dict (kind, hp, hunger, score, position).
3. Player heals / feeds, updates combo → `GameState.register_kill(kind, pos, score * multiplier)`
   (this emits `EventBus.prey_eaten`). Player also emits `EventBus.floating_text`.
4. Bigger targets: `Edibles.find_damageables(...)` → `apply_damage(get_bite_damage(), self, pos)`.

## Validation workflow (every module)
Godot 4.3 is at `/usr/local/bin/godot`. Software Vulkan (lavapipe) + Xvfb are installed, so real
rendering works (slow, ~10 fps). Several agents share the machine — **never run Godot inside the
shared repo directory while others work**; validate in a private copy:
```bash
S=<your scratch dir>; mkdir -p $S/proj
rsync -a --delete --exclude .git /home/user/Hungry-shark-3d/ $S/proj/
cd $S/proj && godot --headless --import --path . 2>&1 | grep -E "ERROR|SCRIPT ERROR|Parse Error|WARNING" | head -50
godot --headless --path . res://<module>/tests/<test>.tscn --quit-after 300 2>&1 | grep -E "ERROR|SCRIPT|Parse" | head -50
# Screenshots (real renderer): writes $S/shots/f00000000.png …
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method mobile \
  --write-movie $S/shots/f.png --fixed-fps 30 --quit-after 60 res://<module>/tests/<test>.tscn
```
Look at a few frames with the Read tool. Headless runs do not compile shaders — use the xvfb
run to catch shader errors. Zero `SCRIPT ERROR` / `Parse Error` / shader compile errors is required.
GDScript must be Godot-4 syntax with static typing where reasonable; avoid `:=` inference from
Variant-returning calls (use explicit types), it is the most common parse error.

---

# v1.1 update — boss, new vessels, submarine & divers, caves

Everything above still applies (contracts, validation workflow, "build node trees in code",
original designs only, Russian UI text, mobile budgets). v1.1 adds modules and reassigns folders.

## v1.1 folder ownership (strict)

| Folder | Owner |
|---|---|
| `core/`, `main/`, `docs/`, `project.godot`, `export_presets.cfg`, `assets/`, `tools/` | integrator (lead) |
| `boss/` (new), `player/`, `ui/` | **A — Megalodon** (boss model/AI/spawner, boss HUD, player hooks) |
| `boats/`, `fx/`, `ecosystem/humans/` | **B — fishing & research vessels, boat-height fix, splash fix** |
| `subs/` (new) | **C — submarine & divers** (divers have their OWN model in `subs/`, not `ecosystem/humans`) |
| `caves/` (new), `world/`, `ecosystem/` (except `ecosystem/humans/`) | **D — caves & deep fauna** (+ world-side cave darkness) |

Read-only for everyone else. If you need a change in a folder you do not own, put the request in
your final report instead of editing it.

## New module entry scenes (instanced by `main/game.gd`, `on_game_ready(ctx)` optional)

| Path | Owner | ctx key |
|---|---|---|
| `res://caves/cave_system.tscn` | D | `caves` (instanced right after the world) |
| `res://subs/sub_manager.tscn` | C | `subs` |
| `res://boss/boss_manager.tscn` | A | `boss` |

New boat types are spawned by the existing `res://boats/boat_manager.tscn` (B).

## New core APIs (already implemented by the lead)

* **EventBus** (see `core/event_bus.gd`): `boss_spawned`, `boss_engaged`, `boss_disengaged`,
  `boss_health_changed`, `boss_defeated`, `net_torn`, `shark_photographed`, `buoy_destroyed`,
  `sonic_pulse(origin, radius, strength)`, `submarine_alarm`, `submarine_destroyed`, `diver_alerted`,
  `cave_entered(cave_name)`, `cave_exited(cave_name)`.
* **Edibles kinds**: `diver`, `rare_fish`, `giant_jellyfish`, `megalodon`; `Edibles.HUMAN_KINDS`
  = human, police, diver (wanted heat / panic).
* **GameSettings preset keys**: `local_light_distance` (Light3D `distance_fade_begin`, cull beyond),
  `local_light_shadows`, `max_local_lights` (per module budget), `light_beams` (fake volumetric
  cones), `cave_detail` (0..1). LOW/MEDIUM must stay cheap (target 60 fps on a mid-range phone,
  e.g. Redmi Note 14): no shadowed local lights, ≤ 2–4 local lights, no new full-screen passes.
* **WorldInfo solids registry**: `register_solid(id, aabb, sdf: Callable(Vector3)->float)`,
  `unregister_solid(id)`, `get_solid_distance(pos)`, `is_inside_solid(pos, margin)`,
  `is_open_water(pos, margin)`. Caves register their rock SDF here; every NPC that swims near the
  seabed (divers, submarine, fish, enemy sharks, megalodon) should steer away when
  `get_solid_distance(pos) < clearance`. Cheap outside the AABBs.
* **WorldInfo.cave_darkness** (0..1, written by the caves module from the camera position) and the
  global shader uniform `cave_darkness` (declare `global uniform float cave_darkness;` in a shader to
  read it).
* **Sfx names**: `boss_alarm`, `boss_roar`, `sonar_ping`, `sub_alarm` (loop), `ultrasonic`,
  `camera_shutter`, `net_tear`, `motor_crank`, `metal_creak`, `cave_ambient` (loop).

## Cross-module contracts added in v1.1

### Player additions (A implements in `player/shark.gd`)
```gdscript
func trigger_frenzy(duration: float = -1.0) -> void   # start FRENZY now (default duration)
func heal_full() -> void
func apply_stun(duration: float, push: Vector3 = Vector3.ZERO) -> void  # brief loss of control
```
The player listens to `EventBus.sonic_pulse`: inside `radius` → stun (~1 s × strength), push away
from `origin`, HUD distortion ripple. The HUD flashes white + «ВАС СФОТОГРАФИРОВАЛИ!» on
`shark_photographed`, shows «ТРЕВОГА! ПРОЖЕКТОР» on `submarine_alarm`, the cave name on `cave_entered`.

### Megalodon (A) — group `boss`, `damageable`
`max_hp = 1000`, body length = exactly 3 × `player.get_body_length()`. Implements `apply_damage`,
`get_hit_radius`, `is_dead`. Bites the player for 60–80 HP, ram charges (+ `apply_knockback`).
Spawn rule: when the player crosses from the reef into the deep zone (`WorldInfo.get_zone`) roll
30% (cooldown, max one boss alive). It appears in the open ocean in a patrol band 20–30 m beyond the
start of the deep zone (`d = ZONE_REEF_END + 20…30`, i.e. the "shoreline" of the open ocean — the
reef drop-off), cruising at the surface so its huge dorsal fin is visible from afar; alarm sound +
HUD proximity indicator. Defeat → `GameState.register_kill(&"megalodon", …)` with a huge score,
`player.heal_full()`, `player.trigger_frenzy()`, `EventBus.boss_defeated`.

### Surface vessels (B) — fishing boat & research vessel
Spawned by `boat_manager`, groups `boat`, `damageable`. ALL surface hulls (tourist, police, fishing,
research) must keep their waterline glued to `WorldInfo.get_water_height` (analytic heave / pitch /
roll from sampled wave heights; impulses only add temporary tilt) unless sinking / capsizing, and must
spawn exactly at the surface. Fishermen / scientists are `ecosystem/humans/human.tscn` with new
outfits `&"fisherman"` / `&"scientist"` (B adds them). Nets: provider in group `edible`
(kind `fish` / `small_fish` for netted fish) + `damageable` (tearing). Research vessel: crane,
bathyscaphe, antennas, radar, containers; scientists photograph (`shark_photographed`), drop research
buoys (`damageable`, `buoy_destroyed` when broken), siren + `sonic_pulse` when the hull is attacked.
The wanted system also adds heat for `Edibles.HUMAN_KINDS` and `submarine_alarm`.

### Submarine & divers (C) — `subs/`
Submarine: group `submarine`, `damageable`; patrols the reef/deep zones below the surface;
`SpotLight3D` searchlights (distance-faded per preset, fake volumetric beam cones when
`light_beams`), spinning propeller + bubbles, transparent dome / portholes with visible operators,
sparks / dents / underwater smoke on damage, sinks to the seabed when destroyed
(`submarine_destroyed`). Catching the shark in a beam → `submarine_alarm` + `Sfx sub_alarm`.
Divers: groups of 2–3 at mid depth (wetsuit, tank, fins, mask, flashlight), explore the seabed,
flee to the surface when they see the shark or hear it boosting nearby (`diver_alerted`, more
bubbles, flailing). Edible kind `diver` (implements `edible_query` / `edible_consume`).

### Caves & deep fauna (D) — `caves/`, `world/`, `ecosystem/`
2–3 large caves built into the reef drop-off wall and the deep zone: separate rock meshes (the
terrain is a heightfield) with tunnels, hidden passages, vaults, stalactites, glowing crystals /
bioluminescence; StaticBody3D collision on layer 1; rock SDF registered with `WorldInfo`;
`WorldInfo.cave_darkness` from the camera → world atmosphere / fog / sun dim so no sunlight inside;
`cave_entered` / `cave_exited`; rare cave fauna (anglerfish with lures, giant glowing jellyfish,
rare fish schools with bonus score). Lights distance-faded and budgeted by `max_local_lights`.

## v1.1 APIs added by the modules (as delivered)

* **Boats** (`boats/boat.gd`): `boat_type` adds `&"fishing"` (9 m trawler, tearable net) and
  `&"research"` (20 m, 950 HP). New calls: `set_engine_running`, `is_engine_running`, `flee_from`,
  `hold_station`, `cruise_to`, `get_state_name`, `get_surface_error()` (hull origin vs. mean water
  height). Afloat hulls are posed analytically on the waves (`boats/scripts/wave_sampler.gd`, an exact
  fast copy of the WorldInfo wave function); impulses become damped heave/tilt offsets.
  `boat_manager`: `get_fishing_boats()`, `get_research_vessels()`.
* **FX** (all v1.0 signatures unchanged): `light_flash`, `camera_flash`, `sonic_ring`, `smoke_puff`,
  and the local-light budget `register_local_light(light, priority)` / `set_local_light_on(light, on)`.
* **Humans** (`ecosystem/humans/`): outfits `&"fisherman"`, `&"scientist"`; modes `&"fish"`,
  `&"photo"`, `&"crank"`, `&"scared"`; calls `drop_prop()`, `get_prop_point()`, `has_prop()`.
* **Megalodon** (`boss/`): manager `force_spawn(at)`, `get_boss()`, `is_boss_alive()`; boss
  `force_engage()`, `is_engaged()`, `get_hp_ratio()`, `get_body_length()`; exports `spawn_chance`,
  `band_min`/`band_max`, `defeat_score`. Player: `trigger_frenzy`, `heal_full`, `apply_stun`,
  `is_stunned`.
* **Subs** (`subs/`): manager `spawn_submarine(ref, pos)`, `spawn_diver_group(ref, pos, count)`;
  submarine `is_alarmed()`, `is_wreck()`, `get_lamp_transforms()`; shared light budget in
  `subs/sub_lights.gd`. Submarine hulls are AnimatableBody3D on layer 1 (the shark bumps into them).
* **Caves** (`caves/`): `get_caves()` → `[{id, name, center, aabb, entrances}]`,
  `get_current_cave_name()`, `get_darkness()`, `get_landmarks()`; solids `cave_firefly`,
  `cave_cathedral`, `cave_moon`. Ecosystem NPCs steer with `ecosystem/common/solid_avoid.gd`.
* **WorldInfo.time** stops while the SceneTree is paused (waves freeze with floating objects).
