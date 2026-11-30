extends Node
## Wanted / heat system (module 4). Eating people (Edibles.HUMAN_KINDS: human,
## police, diver), sinking boats and submarine searchlight alarms raise heat;
## it decays when the shark lies low (after a calm period, faster when deep).
## Level 0–5 is mirrored into GameState.set_wanted(level, heat01), which emits
## EventBus.wanted_level_changed. The boat manager dispatches police by level.

const THRESHOLDS := [0.0, 12.0, 30.0, 50.0, 72.0, 92.0]
const CALM_DELAY := 9.0
const HYSTERESIS := 5.0

var heat: float = 0.0
var level: int = 0
var _calm: float = 0.0


func _ready() -> void:
	EventBus.prey_eaten.connect(_on_prey_eaten)
	EventBus.boat_sunk.connect(_on_boat_sunk)
	EventBus.boat_damaged.connect(_on_boat_damaged)
	EventBus.submarine_alarm.connect(_on_submarine_alarm)
	EventBus.game_started.connect(reset)
	reset()


func reset() -> void:
	heat = 0.0
	level = 0
	_calm = 0.0
	GameState.set_wanted(0, 0.0)


func add_heat(amount: float) -> void:
	heat = clampf(heat + amount, 0.0, 100.0)
	_calm = 0.0
	_update_level()


## Heat per eaten person kind (v1.1: every Edibles.HUMAN_KINDS entry counts).
const KIND_HEAT := {&"human": 14.0, &"police": 22.0, &"diver": 16.0}
const SUB_ALARM_HEAT := 6.0
const SUB_ALARM_COOLDOWN_MS := 4000

var _last_sub_alarm_ms: int = -100000


func _on_prey_eaten(kind: StringName, _pos: Vector3, _score: int) -> void:
	if Edibles.HUMAN_KINDS.has(kind):
		add_heat(float(KIND_HEAT.get(kind, 14.0)))


## v1.1: being caught in a submarine searchlight raises the heat (rate limited,
## the beam may report every frame).
func _on_submarine_alarm(_sub: Node3D, _pos: Vector3) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_sub_alarm_ms < SUB_ALARM_COOLDOWN_MS:
		return
	_last_sub_alarm_ms = now
	add_heat(SUB_ALARM_HEAT)


func _on_boat_sunk(_boat: Node3D, _pos: Vector3, is_police: bool) -> void:
	add_heat(25.0 if is_police else 10.0)


func _on_boat_damaged(boat: Node3D, _ratio: float) -> void:
	if is_instance_valid(boat) and boat.is_in_group(&"police_boat"):
		add_heat(1.5)


func _process(delta: float) -> void:
	if GameState.is_game_over:
		return
	_calm += delta
	if _calm > CALM_DELAY and heat > 0.0:
		var rate := 2.2
		var pl := get_tree().get_first_node_in_group(&"player") as Node3D
		if pl:
			var depth := WorldInfo.get_water_height(pl.global_position.x, pl.global_position.z) - pl.global_position.y
			if depth > 8.0:
				rate *= 2.2
			elif depth < 0.5:
				rate *= 0.5
		heat = maxf(heat - rate * delta, 0.0)
		_update_level()
	else:
		GameState.set_wanted(level, heat / 100.0)


func _update_level() -> void:
	var new_level := level
	while new_level < THRESHOLDS.size() - 1 and heat >= float(THRESHOLDS[new_level + 1]):
		new_level += 1
	while new_level > 0 and heat < float(THRESHOLDS[new_level]) - HYSTERESIS:
		new_level -= 1
	if new_level != level:
		var old := level
		level = new_level
		if new_level > old and new_level >= 2:
			EventBus.show_message.emit("РОЗЫСК " + "★".repeat(new_level), Color(1.0, 0.82, 0.2), 1.8)
		elif new_level == 0:
			EventBus.show_message.emit("РОЗЫСК СНЯТ", Color(0.6, 0.9, 1.0), 1.8)
	GameState.set_wanted(level, heat / 100.0)
