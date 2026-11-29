extends Node
## Sound service (autoload "Sfx"). Sounds are synthesized procedurally at startup,
## so the project ships without audio files.
##
## API (safe to call from anywhere, unknown names are ignored):
##   Sfx.play(name, at = null, volume_db = 0.0, pitch = 1.0)
##       at: Vector3 → positional 3D sound; null → non-positional (UI / player own sounds).
##   Sfx.play_attached(name, node, volume_db = 0.0, pitch = 1.0) -> AudioStreamPlayer3D
##       Looping sound that follows `node` (engine, siren). Free it with stop_attached().
##   Sfx.stop_attached(player)
##
## Names: bite, chomp, crunch, gulp, splash_small, splash_big, whoosh, tail_slap,
##        gunshot, bullet_water, bullet_hit, scream, gull, wood_crack, metal_hit,
##        explosion, hurt, frenzy, combo, ui_click, bubbles, heartbeat,
##        engine (loop), siren (loop)
## Ambience (surf above water / muffled rumble under water) and the low-pass
## "underwater" filter are driven automatically from the current camera height.
## (This is a placeholder stub; the synthesizer is filled in by the core module.)


func play(_name: StringName, _at: Variant = null, _volume_db: float = 0.0, _pitch: float = 1.0) -> void:
	pass


func play_attached(_name: StringName, node: Node3D, _volume_db: float = 0.0, _pitch: float = 1.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	if is_instance_valid(node):
		node.add_child(p)
	return p


func stop_attached(p: AudioStreamPlayer3D) -> void:
	if is_instance_valid(p):
		p.queue_free()
