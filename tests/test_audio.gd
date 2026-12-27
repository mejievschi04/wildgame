extends TestCase


func test_all_sounds_generated() -> void:
	for n: StringName in Sfx.NAMES:
		var s := Sfx.stream(n) as AudioStreamWAV
		check(s != null, "stream %s exists" % n)
		if s == null:
			continue
		var data := s.data  # once: the getter copies the whole recording
		check(data.size() > 400, "%s has audio data" % n)
		var peak := 0
		for i in range(0, data.size() - 1, 2):
			peak = maxi(peak, absi(data.decode_s16(i)))
		check(peak > 3000, "%s is audible (peak %d)" % [n, peak])
		eq(s.loop_mode == AudioStreamWAV.LOOP_FORWARD, Sfx.BEDS.has(n), "%s: beds go round, one-shots do not" % n)


## Every name has its own recordings (the synthesised stand-ins are only for a file that went missing), and what is
## heard often has enough takes not to repeat itself.
func test_recordings_are_there() -> void:
	for n: StringName in Sfx.FILES:
		check(ResourceLoader.exists("%s/SFX_%s_01.wav" % [Sfx.AUDIO_DIR, Sfx.FILES[n]]), "%s is recorded" % n)
	for n: StringName in Sfx.BEDS:
		check(ResourceLoader.exists("%s/AMB_%s_Loop.wav" % [Sfx.AUDIO_DIR, Sfx.BEDS[n]]), "%s is recorded" % n)
	for n: StringName in [&"step_grass", &"step_leaves", &"step_dirt", &"step_gravel", &"step_stone", &"step_snow",
			&"hit_club", &"hit_stab", &"hit_axe", &"hurt", &"shout", &"axe_chop", &"whoosh"]:
		check((Sfx._variants[n] as Array).size() >= 5, "%s has five takes or more" % n)
	for species: String in ["wolf", "bear", "lion", "smilodon", "mammoth", "bison", "rhino", "boar"]:
		for event: String in ["growl", "attack", "hurt", "death"]:
			check(Sfx.animal_sounds.has("%s_%s" % [species, event]), "%s has its own %s" % [species, event])


func test_blows_sound_like_the_weapon() -> void:
	eq(Sfx.body_hit(ItemDB.get_item(&"stone_axe")), &"hit_axe", "an axe cuts")
	eq(Sfx.body_hit(ItemDB.get_item(&"spear")), &"hit_stab", "a spear goes in")
	eq(Sfx.body_hit(ItemDB.get_item(&"club")), &"hit_club", "a club thuds")
	eq(Sfx.body_hit(null), &"hit_club", "a fist")


func test_captions_translated() -> void:
	for k: String in Sfx.CAPTIONS.values():
		check(Loc.has_key(k), "caption key %s" % k)


func test_play_is_safe_headless() -> void:
	Sfx.play(&"chop", Vector3.ZERO)
	Sfx.play(&"ui_click")
	Sfx.play(&"does_not_exist")
	check(true, "no crash")


func test_music_rests_and_drums_answer_danger() -> void:
	for piece: String in Music.DAY + Music.NIGHT:
		var s := load(Music.DIR % piece) as AudioStreamOggVorbis
		check(s != null and s.get_length() > 40.0, "the piece %s is there" % piece)
	Game.pending_save = {}
	var g: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(g)
	for i in 4:
		await tree.physics_frame
	g.world.wildlife.enabled = false
	var m := g.get_node("Music") as Music
	check(not m._piece.playing and not m._drums.playing, "the day begins in silence")
	m._rest = 0.0
	m._process(0.1)
	check(m._piece.playing and m._piece.bus == &"Music", "a piece starts on the music bus once the rest is over")
	var wolf := g.world.wildlife.spawn(&"wolf", g.player.global_position + Vector3(12, 0.3, 0))
	wolf.threat = g.player
	wolf._set_state(Animal.State.CHASE)
	g.world.wildlife._aw_at = -1
	check(m.in_danger(), "a wolf on the player's heels is danger")
	for i in 30:
		m._process(0.1)
	check(m._drums.playing and m._danger > 0.9 and not m._piece.playing, "the drums come up and the piece gives way")
	wolf.free()
	g.world.wildlife._aw_at = -1
	for i in 200:
		m._process(0.1)
	check(not m._drums.playing, "and they die away once it is over")
	g.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
