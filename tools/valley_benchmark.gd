extends GameSession

func _ready() -> void:
	set_meta("no_focus_pause",true)
	super()
	player.input_enabled = false
	hud.suppressed = true
	world.day_night.time_hours = 12.0
	await get_tree().create_timer(1.0).timeout
	world.day_night.frozen = true
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	player.set_physics_process(false)
	player.hide()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var veg := world.get_node("Vegetation") as Vegetation
	var args := OS.get_cmdline_user_args()
	var prefix := args[0].get_file() if args.size() else "valley"
	for shot in [
		["east", Vector3(2199,42,529), Vector3(2188,0,575)],
		["main", Vector3(-444,36,668), Vector3(-465,0,720)],
		["north", Vector3(145,610,-3130), Vector3(200,610,-3704)],
		["west", Vector3(-3138,2.2,-659), Vector3(-3153,0,-644)],
	]:
		var pos: Vector3 = shot[1]
		player.position = world.ground_point(pos.x,pos.z) + Vector3.UP
		cam.position = pos
		cam.look_at(shot[2])
		var frames: Array[float] = []
		var start := Time.get_ticks_usec()
		var last := start
		var terrain_ms := -1.0
		for i in 3600:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			frames.append((now-last)/1000.0)
			last = now
			if i > 2 and terrain_ms < 0.0 and world.terrain_lod._queue.is_empty():
				terrain_ms = (now - start) / 1000.0
			if i % 100 == 0:
				print("PENDING ",shot[0]," ",i," ",world.terrain_lod._queue.size()," ",veg._queue.size()," ",veg._build_steps.size()," ",veg._unload_queue.size())
			if i > 2 and world.terrain_lod._queue.is_empty() and veg._queue.is_empty() and veg._build_steps.is_empty() and veg._unload_queue.is_empty():
				break
		if frames.size() == 3600:
			push_error("Streaming did not finish for " + str(shot[0]))
			get_tree().quit(1)
			return
		print("LOAD ",shot[0]," terrain_ms=", terrain_ms," total_ms=", (last-start)/1000.0," frames=",frames.size()," max=",frames.max())
		await get_tree().create_timer(1.0).timeout
		frames.clear()
		last = Time.get_ticks_usec()
		for i in 120:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			frames.append((now-last)/1000.0)
			last = now
		frames.sort()
		print("READY ",shot[0]," median/p95 ms ",frames[60]," ",frames[113])
		get_viewport().get_texture().get_image().save_png("user://"+prefix+"_"+shot[0]+".png")
	get_tree().quit()
