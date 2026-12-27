extends SceneTree
## Headless probe: death pose vs capsule, and a short hunt. Not part of the game.


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var world := ArenaWorld.new()
	root.add_child(world)
	for _i in 5:
		await process_frame
	var species: Array[StringName] = [&"deer", &"wolf", &"lion", &"smilodon", &"bear", &"bison", &"rhino", &"mammoth", &"megaloceros"]
	var x := 0.0
	for sp in species:
		var a: Animal = world.wildlife.spawn(sp, world.center + Vector3(x, 1.0, 0.0))
		x += 12.0
		for _i in 8:
			await physics_frame
		_bones(a)
		var start := a.global_position
		a.take_damage(a.max_health * 3.0, null)
		var max_sep := 0.0
		var max_up := 0.0
		var min_y := 9999.0
		for _i in 200:
			await physics_frame
			if a._ragdoll and a._ragdoll.bones.size() > 0:
				var pel := a._ragdoll.pelvis_position()
				max_sep = maxf(max_sep, pel.distance_to(a.global_position))
				max_up = maxf(max_up, pel.y - start.y)
				min_y = minf(min_y, pel.y)
				for b in a._ragdoll.bones:
					max_up = maxf(max_up, b.global_position.y - start.y)
		var anim := ""
		if a._anim:
			anim = "%s loop=%s playing=%s" % [a._anim.current_animation, a._anim.get_animation(a._anim.current_animation).loop_mode if a._anim.current_animation != "" else -1, a._anim.is_playing()]
		print("DEATH %s dead=%s state=%s rag=%s sep=%.2f up=%.2f miny=%.2f node=%s start=%s %s" % [
			sp, a.is_dead(), a.state, a._ragdoll != null, max_sep, max_up, min_y, a.global_position, start, anim])
		a.queue_free()
		await process_frame
	await _hunt(world)
	quit(0)


func _bones(a: Animal) -> void:
	var sk := a._skeleton()
	if sk == null:
		print("BONES %s none" % a.species)
		return
	var roots := 0
	var names: PackedStringArray = []
	for i in sk.get_bone_count():
		if sk.get_bone_parent(i) < 0:
			roots += 1
		names.append(sk.get_bone_name(i))
	var clips := ""
	if a._anim:
		for n in a._anim.get_animation_list():
			var an := a._anim.get_animation(n)
			clips += "%s(%.1fs,loop=%s) " % [n, an.length, an.loop_mode]
	var spec: Array = Ragdoll.beast_spec(sk, 100.0, 0.4)
	print("BONES %s count=%d roots=%d spec=%d clips=[%s]" % [a.species, sk.get_bone_count(), roots, spec.size(), clips])
	if spec.is_empty():
		print("  names: ", " ".join(names))


func _hunt(world: ArenaWorld) -> void:
	var wolf: Animal = world.wildlife.spawn(&"wolf", world.center + Vector3(0, 1, 40))
	var deer: Animal = world.wildlife.spawn(&"deer", world.center + Vector3(0, 1, 70))
	for _i in 8:
		await physics_frame
	wolf.hungry = true
	wolf.mind.hunger = 0.9
	wolf.herd = [wolf]
	deer.herd = [deer]
	var start_d := deer.global_position.distance_to(wolf.global_position)
	for s in 8:
		for _i in 60:
			await physics_frame
		var away := deer.global_position - wolf.global_position
		print("HUNT t=%d wolf=%s deer=%s d=%.1f deer_moved_from_wolf_dot=%.2f wolf_speed=%.1f deer_speed=%.1f" % [
			s + 1, wolf.state, deer.state, deer.global_position.distance_to(wolf.global_position),
			away.dot((deer.global_position - wolf.global_position).normalized()) if away.length() > 0.1 else 0.0,
			wolf._speed, deer._speed])
	print("HUNT start_d=%.1f end_d=%.1f deer_dead=%s wolf_state=%s" % [
		start_d, deer.global_position.distance_to(wolf.global_position), deer.is_dead(), wolf.state])
