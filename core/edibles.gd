class_name Edibles
extends RefCounted
## Contracts + helpers for everything the shark can eat or hurt.
##
## EDIBLE PROVIDERS — any node in group "edible" implements:
##   func edible_query(center: Vector3, radius: float) -> Array
##       Returns Dictionary entries for every edible thing it owns within `radius` of `center`:
##       { "provider": Node, "id": int, "position": Vector3, "size": float, "kind": StringName }
##       A single creature returns at most one entry (id 0). A fish school returns one per fish.
##   func edible_consume(id: int, eater: Node3D) -> Dictionary
##       Removes / kills that thing (playing its own death / grab visuals) and returns
##       { "kind": StringName, "hp": float, "hunger": float, "score": int, "position": Vector3 }
##       or {} if it is already gone. Use Edibles.nutrition(kind) for default values.
##       If `eater.has_method("get_mouth_node")`, a human may attach itself to that node for
##       a moment ("dragged into the water") before disappearing.
##
## DAMAGEABLES — any node (Node3D) in group "damageable" implements:
##   func apply_damage(amount: float, source: Node = null, hit_position: Vector3 = Vector3.ZERO) -> void
##   func get_hit_radius() -> float
##   (optional) func is_dead() -> bool
##
## The player is in group "player" (and NOT in "damageable" so it never bites itself);
## it still implements apply_damage() so enemies / police can hurt it.

const GROUP_EDIBLE := &"edible"
const GROUP_DAMAGEABLE := &"damageable"

## Default nutrition / score / size per kind. size is compared with the player's bite size.
const NUTRITION := {
	&"small_fish": {"hp": 5.0, "hunger": 4.0, "score": 10, "size": 0.3},
	&"fish": {"hp": 10.0, "hunger": 8.0, "score": 20, "size": 0.6},
	&"big_fish": {"hp": 22.0, "hunger": 14.0, "score": 45, "size": 1.3},
	&"deep_fish": {"hp": 28.0, "hunger": 18.0, "score": 90, "size": 1.0},
	&"jellyfish": {"hp": 4.0, "hunger": 3.0, "score": 15, "size": 0.5},
	&"crab": {"hp": 8.0, "hunger": 6.0, "score": 25, "size": 0.4},
	&"turtle": {"hp": 32.0, "hunger": 20.0, "score": 60, "size": 1.2},
	&"ray": {"hp": 28.0, "hunger": 18.0, "score": 55, "size": 1.6},
	&"bird": {"hp": 12.0, "hunger": 8.0, "score": 75, "size": 0.5},
	&"human": {"hp": 40.0, "hunger": 25.0, "score": 100, "size": 1.0},
	&"police": {"hp": 45.0, "hunger": 25.0, "score": 160, "size": 1.0},
	&"shark": {"hp": 90.0, "hunger": 55.0, "score": 400, "size": 2.0},
	# v1.1
	&"diver": {"hp": 45.0, "hunger": 28.0, "score": 220, "size": 1.0},
	&"rare_fish": {"hp": 18.0, "hunger": 10.0, "score": 150, "size": 0.7},
	&"giant_jellyfish": {"hp": 30.0, "hunger": 12.0, "score": 180, "size": 1.8},
	&"megalodon": {"hp": 300.0, "hunger": 100.0, "score": 1500, "size": 99.0},
}

## Kinds that count as people for the wanted system / panic.
const HUMAN_KINDS: Array[StringName] = [&"human", &"police", &"diver"]


static func nutrition(kind: StringName) -> Dictionary:
	return (NUTRITION.get(kind, NUTRITION[&"fish"]) as Dictionary).duplicate()


## Builds a consume() result from the defaults (providers may tweak values).
static func make_result(kind: StringName, position: Vector3) -> Dictionary:
	var n := nutrition(kind)
	return {"kind": kind, "hp": n["hp"], "hunger": n["hunger"], "score": n["score"], "position": position}


## All edible entries within radius whose size <= max_size, nearest first.
static func query(tree: SceneTree, center: Vector3, radius: float, max_size: float = INF) -> Array:
	var out: Array = []
	for p in tree.get_nodes_in_group(GROUP_EDIBLE):
		if not is_instance_valid(p) or not p.has_method("edible_query"):
			continue
		for e in p.edible_query(center, radius):
			if float(e.get("size", 0.0)) <= max_size:
				out.append(e)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["position"] as Vector3).distance_squared_to(center) < (b["position"] as Vector3).distance_squared_to(center))
	return out


## Nearest edible entry or {}.
static func nearest(tree: SceneTree, center: Vector3, radius: float, max_size: float = INF) -> Dictionary:
	var all := query(tree, center, radius, max_size)
	return all[0] if not all.is_empty() else {}


static func consume(entry: Dictionary, eater: Node3D) -> Dictionary:
	var p: Variant = entry.get("provider")
	if p != null and is_instance_valid(p) and (p as Object).has_method("edible_consume"):
		return p.edible_consume(int(entry.get("id", 0)), eater)
	return {}


## Damageable nodes whose hit sphere overlaps the sphere (center, radius), nearest first.
static func find_damageables(tree: SceneTree, center: Vector3, radius: float, exclude: Node = null) -> Array:
	var out: Array = []
	for n in tree.get_nodes_in_group(GROUP_DAMAGEABLE):
		if n == exclude or not is_instance_valid(n) or not (n is Node3D):
			continue
		if n.has_method("is_dead") and n.is_dead():
			continue
		var hr: float = n.get_hit_radius() if n.has_method("get_hit_radius") else 1.0
		if (n as Node3D).global_position.distance_to(center) <= radius + hr:
			out.append(n)
	out.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_squared_to(center) < b.global_position.distance_squared_to(center))
	return out


static func get_player(tree: SceneTree) -> Node3D:
	return tree.get_first_node_in_group(&"player") as Node3D
