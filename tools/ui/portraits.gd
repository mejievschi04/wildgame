extends Node
## Bakes the faces of the Tribe page (assets/ui/people/P_<id>.png) from the game's own people:
##   Godot --path . --windowed res://tools/ui/portraits.tscn

func _ready() -> void:
	var people: Dictionary = Story.doc().people
	for id: String in people:
		if id in ["feeder", "stray"]:
			continue
		var vp := SubViewport.new()
		vp.size = Vector2i(320, 384)
		vp.own_world_3d = true
		vp.transparent_bg = true
		vp.msaa_3d = Viewport.MSAA_8X
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(vp)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.55, 0.6, 0.72)
		env.ambient_light_energy = 0.5
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		var we := WorldEnvironment.new()
		we.environment = env
		vp.add_child(we)
		for l: Array in [[Vector3(-28, 42, 0), Color(1.0, 0.82, 0.6), 1.5], [Vector3(-10, -140, 0), Color(1.0, 0.6, 0.3), 0.9]]:
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = l[0]
			sun.light_color = l[1]
			sun.light_energy = l[2]
			vp.add_child(sun)
		var p := StoryPerson.new()
		p.id = id
		p.body = str(people[id].model)
		p.tribe = StringName(str(people[id].tribe))
		p.process_mode = Node.PROCESS_MODE_DISABLED
		vp.add_child(p)
		var skel: Skeleton3D = p.find_children("*", "Skeleton3D", true, false)[0]
		await get_tree().create_timer(0.6).timeout
		var head := skel.find_bone("Head")
		if head < 0:
			for i in skel.get_bone_count():
				if skel.get_bone_name(i).to_lower().ends_with("head"):
					head = i
		var at := (skel.global_transform * skel.get_bone_global_pose(head)).origin + Vector3.UP * 0.02
		var cam := Camera3D.new()
		cam.fov = 26
		vp.add_child(cam)
		var side := 1.0 if OS.get_environment("FLIP") == "" else -1.0
		cam.look_at_from_position(at + Vector3(0.35, 0.04, 1.35 * side), at + Vector3(0, -0.02, 0))
		for i in 6:
			await RenderingServer.frame_post_draw
		var out := "res://assets/ui/people/P_%s.png" % id
		vp.get_texture().get_image().save_png(out)
		print("R ", out, " head ", skel.get_bone_name(head), at)
		vp.queue_free()
	get_tree().quit()
