class_name FirstNightCamp
extends RefCounted
## First night shelter: one built canopy. A campfire is not a shelter.


func has_shelter(world: ForestWorld) -> bool:
	if world == null or world.structures_root == null:
		return false
	for node: Node in world.structures_root.get_children():
		var piece := node as BuildingPiece
		if piece != null and piece.built and piece.piece_id == &"canopy":
			return true
	return false
