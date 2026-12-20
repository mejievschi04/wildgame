class_name StructureFire
extends FireFX
## A torch-lit structure keeps burning through time skips and saved sessions.

const LEGACY_DURATION := 20.0
var duration := 90.0  # Leaf bed, in simulation seconds.
var seconds_left := 0.0


static func ignite(target: Node, saved_seconds := -1.0, saved_duration := LEGACY_DURATION) -> bool:
	if target == null or target.is_queued_for_deletion() or target.has_node("StructureFire"):
		return false
	if target is BuildingPiece:
		if not target.built:
			return false
	elif not target is LeafBed:
		return false
	var fire := StructureFire.new()
	fire.name = "StructureFire"
	fire.preset = &"building"
	fire.size = 0.5 if target is LeafBed else 1.0
	if target is BuildingPiece:
		# Full material cost includes delivered upgrades. Thick timbers outlast brush and thatch.
		var materials: Dictionary = target.refund(1.0)
		fire.duration = 60.0 + 60.0 * (int(materials.get(&"wood", 0)) + int(materials.get(&"log", 0))) \
			+ 10.0 * int(materials.get(&"stick", 0)) + 4.0 * int(materials.get(&"fiber", 0))
		fire.size = clampf(sqrt(fire.duration / 240.0), 0.7, 3.0)
	fire.seconds_left = fire.duration
	if saved_seconds >= 0.0:
		fire.seconds_left *= clampf(saved_seconds / maxf(saved_duration, 1.0), 0.0, 1.0)
	fire._update_burn_stage()
	target.add_child(fire)
	fire.add_to_group("slow_sim")
	fire.add_to_group("time_sim")
	return true


func _update_burn_stage() -> void:
	var progress := 1.0 - seconds_left / duration
	var growth := smoothstep(0.0, 0.32, progress)
	var fading := smoothstep(0.68, 1.0, progress)
	target_intensity = lerpf(0.18, 1.2, growth) * lerpf(1.0, 0.18, fading)
	smoke_amount = lerpf(1.4, 0.85, growth) + 0.6 * fading
	spark_amount = lerpf(0.2, 1.0, growth) * (1.0 - fading)


func simulate(seconds: float) -> void:
	var structure := get_parent()
	if structure.is_queued_for_deletion():
		return
	seconds_left = maxf(0.0, seconds_left - seconds)
	_update_burn_stage()
	if seconds_left <= 0.0:
		if structure is BuildingPiece:
			structure._world().remove_piece(structure, 0.0, null)
		else:
			structure.queue_free()
