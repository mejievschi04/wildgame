extends TestCase
## First night camp: a built canopy is the shelter. A campfire is not.


## Stays out of the scene tree so ForestWorld._ready does not build the map.
func _world() -> ForestWorld:
	var world := ForestWorld.new()
	world.structures_root = Node3D.new()
	world.structures_root.name = "Structures"
	world.add_child(world.structures_root)
	return world


func _piece(world: ForestWorld, id: String, built: bool) -> BuildingPiece:
	return world.spawn_structure(&"piece", Transform3D(), {"piece": id, "built": built}) as BuildingPiece


func test_missing_world_has_no_shelter() -> void:
	var camp := FirstNightCamp.new()
	check(not camp.has_shelter(null), "no world has no shelter")
	var world := ForestWorld.new()
	check(not camp.has_shelter(world), "a world before structures exist has no shelter")
	world.free()


func test_empty_camp_has_no_shelter() -> void:
	var world := _world()
	check(not FirstNightCamp.new().has_shelter(world), "an empty camp has no shelter")
	world.free()


func test_blueprint_canopy_is_not_a_shelter() -> void:
	var world := _world()
	_piece(world, "canopy", false)
	check(not FirstNightCamp.new().has_shelter(world), "a canopy blueprint is not a shelter")
	world.free()


func test_campfire_is_not_a_shelter() -> void:
	var world := _world()
	world.spawn_structure(&"campfire", Transform3D(), {"fuel": 30.0, "lit": true})
	_piece(world, "campfire", true)
	check(not FirstNightCamp.new().has_shelter(world), "a campfire is not a shelter")
	world.free()


func test_other_shelter_pieces_are_not_the_canopy() -> void:
	var world := _world()
	_piece(world, "hut", true)
	_piece(world, "lookout", true)
	check(not FirstNightCamp.new().has_shelter(world), "a hut or lookout is not the first-night canopy")
	world.free()


func test_built_canopy_is_a_shelter() -> void:
	var world := _world()
	var camp := FirstNightCamp.new()
	_piece(world, "canopy", true)
	check(camp.has_shelter(world), "a built canopy is a shelter")
	world.spawn_structure(&"campfire", Transform3D(), {"fuel": 10.0, "lit": true})
	check(camp.has_shelter(world), "a campfire beside the canopy does not remove the shelter")
	world.free()


func test_completing_the_canopy_raises_the_shelter() -> void:
	var world := _world()
	var piece := _piece(world, "canopy", false)
	var camp := FirstNightCamp.new()
	check(not camp.has_shelter(world), "before completion there is no shelter")
	piece.complete()
	check(piece.built and piece.piece_id == &"canopy", "the piece is a finished canopy")
	check(camp.has_shelter(world), "completing the canopy raises the shelter")
	world.free()
