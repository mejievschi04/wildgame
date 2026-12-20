extends TestCase

func test_pack_contacts_borders_and_recovery() -> void:
	var s: GameSession = load("res://scenes/snow_field.tscn").instantiate()
	tree.root.add_child(s)
	for i in 6:
		await tree.physics_frame
	var snow := s.world.snow
	var k := snow.key(Vector2(s.player.position.x,s.player.position.z))
	var seam := snow.origin(k) + Vector2(0,snow.TILE*0.45)
	var at := s.world.ground_point(seam.x,seam.y)
	snow.stream(at)
	var p := FootprintProfile.for_species(&"mammoth")
	var depth := snow.depth_at(at)
	check(depth > 0.02,"snow present in winter fixture")
	check(snow.stamp(at,0,p,3,true),"contact registered")
	var compact := snow.compression_at(at)
	check(compact > 0.5,"contact compresses the surface")
	for i in 6:
		snow.stamp(at,0,p,5,true)
	check(snow.compression_at(at) <= 1,"overlapping prints stay above solid ground")
	for dz in range(-3,4):
		var py := roundi(snow.N*0.45)+1+dz
		var left: Image = snow.active[k+Vector2i.LEFT].img
		var right: Image = snow.active[k].img
		eq(left.get_pixel(snow.N+1,py),right.get_pixel(1,py),"matching mask on chunk edge")
	near(snow.depth_at(at),depth,0.001,"compaction does not remove initial thickness")
	var saved := snow.save_state()
	snow.stream(at + Vector3(100,0,0))
	check(not snow.active.has(k),"old tile resources unloaded")
	snow.stream(at)
	check(snow.compression_at(at)>=compact-0.01,"prints restored on revisit")
	snow.restore(saved)
	snow.stream(at)
	check(snow.compression_at(at)>=compact-0.01,"prints restored from save")
	snow.snowfall += 1.1
	near(snow.compression_at(at),0,0.001,"fresh snowfall covers old prints")
	var dry := s.world.spawn_position()
	snow.stream(dry)
	check(not snow.stamp(dry,0,p,3,false),"no deformation on dry ground")
	snow.stream(s.player.global_position, true)
	eq(snow.active.size(), 1, "first frame loads the tile under the player")
	check(snow.active.has(k), "player stands on the first tile")
	for i in 8:
		snow._process(0.03)
		eq(snow.active.size(), i + 2, "one neighbouring tile per frame")
	check(snow._samples.is_empty() and snow._pending.is_empty(), "snow batch releases sample data")
	var adjacent: Image = snow.active[k+Vector2i.LEFT].ground
	var current: Image = snow.active[k].ground
	for row in 7:
		for col in 3:
			eq(adjacent.get_pixel(col+4, row), current.get_pixel(col, row), "snow sampling overlaps exactly")
	snow.stream(dry)
	snow.stream(s.player.global_position, true)
	snow.restore(saved)
	check(snow._pending.is_empty() and snow._samples.is_empty(), "restore cancels unfinished snow loading")
	s.queue_free()
	await tree.process_frame

func test_animated_contacts_require_ground() -> void:
	var s: GameSession = load("res://scenes/snow_field.tscn").instantiate()
	tree.root.add_child(s)
	var player := s.player
	var snow := s.world.snow
	var sk := player.body.shadow_model.find_children("*","Skeleton3D",true,false)[0] as Skeleton3D
	var probe: SnowInteractor3D = sk.find_children("*","SnowInteractor3D",false,false)[0]
	for actor in s.world.wildlife.living():
		var feet := actor._skeleton().find_children("*","SnowInteractor3D",false,false)
		if actor.species in [&"mammoth",&"wolf"]:
			check(feet.size()==1 and feet[0]._feet.size()==4,"%s uses four animated feet" % actor.species)
	for i in 20:
		await tree.physics_frame
	eq(probe._feet.size(),2,"human has two animated soles")
	var old_count := probe.contact_count
	Input.action_press("move_forward")
	for i in 90:
		await tree.physics_frame
	Input.action_release("move_forward")
	check(probe.contact_count > old_count,"animated human deposited steps while walking")
	check(snow.contacts>2,"moving actors mark the ground")
	player.global_position.y += 6.0
	await tree.physics_frame
	await tree.physics_frame
	check(probe._last.is_empty() and probe._lift.is_empty(),"airborne feet release their contacts")
	s.queue_free()
	await tree.process_frame
