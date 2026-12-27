extends TestCase
## The story (data/story.json, world/story.gd): its file is whole, and it can be walked from the first word to the last.


func _boot() -> GameSession:
	var s: GameSession = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	Game.pending_save = {}
	tree.root.add_child(s)
	await tree.process_frame
	await tree.physics_frame
	return s


func test_the_file_is_whole() -> void:
	var known: Array = Story.doc().people.keys()
	for id: String in known:
		check(Loc.has_key("NPC_" + id.to_upper()) and Loc.has_key("SAY_%s_IDLE" % id.to_upper()), "%s has a name and a word" % id)
		check(HumanNPC.BODY_STYLES.has(Story.doc().people[id].model) and HumanNPC.FACTION_LOOK.has(StringName(Story.doc().people[id].tribe)), "%s has a body" % id)
	for q: Dictionary in Story.quests():
		var key := "ST_%s" % String(q.id).to_upper()
		check(Loc.has_key(key + "_TITLE") and Loc.has_key("JOURNAL_" + key) and Loc.has_key("JOURNAL_" + key + "_TITLE"), "%s has its words" % q.id)
		for st: Dictionary in q.steps:
			check(Loc.has_key("%s_%s" % [key, String(st.id).to_upper()]), "%s/%s has a line" % [q.id, st.id])
			var said: int = int(st.get("lines", 0)) if st.do in ["talk", "judge"] else (st.get("rooms", st.get("marks", [])).size() if st.do == "search" else 0)
			for i in said:
				check(Loc.has_key("SAY_%s_%s_%d" % [String(q.id).to_upper(), String(st.id).to_upper(), i + 1]), "%s/%s says line %d" % [q.id, st.id, i + 1])
			if st.has("who"):
				check(st.who in known, "%s/%s speaks with someone who exists" % [q.id, st.id])
			for item: String in (st.get("items", {}) as Dictionary).keys() + (st.get("gift", {}) as Dictionary).keys():
				check(ItemDB.get_item(StringName(item)) != null, "%s exists" % item)
			if st.has("piece"):
				check(JSON.parse_string(FileAccess.get_file_as_string("res://data/building_pieces.json")).has(st.piece), "%s can be built" % st.piece)
	for a: String in ["SPARE", "END"]:
		for b: String in ["SPARE", "END"]:
			check(Loc.has_key("END_%s_%s_BODY" % [a, b]) and Loc.has_key("JOURNAL_END_%s_%s" % [a, b]), "the ending %s %s is written" % [a, b])


## One long walk: every step is met the way a player meets it (standing there, speaking, building, killing).
func test_the_story_can_be_finished() -> void:
	var s: GameSession = await _boot()
	await _walk(s, {"white": true, "ashes": true, "belly": false})
	check(s.is_ui_open() and tree.paused, "nothing opens or moves under the last card")
	s.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await tree.process_frame
	check(not s.pause_menu.visible, "leaving the window does not open the pause menu under it")
	check(s.world.story.ended, "the story ends")
	eq(s.world.story.ending(), "END_SPARE_END", "the choices make the ending")
	check(s.world.story.has_node("EndingCard"), "the last card is shown")
	s.world.story.dismiss()
	check(s.player.input_enabled and not tree.paused, "and play goes on")
	check(s.world.factions.stance(&"north") == &"friendly" and s.world.factions.stance(&"kharum") == &"friendly", "both clans stand with him")
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _walk(s: GameSession, spare: Dictionary) -> void:
	var w := s.world
	var p := s.player
	var story: Story = w.story
	check(story.active and story.line() != "", "a new game starts the story: %s" % story.line())
	w.wildlife.enabled = false
	story.set_process(false)
	var guard := 0
	while not story.quest().is_empty() and guard < 90:
		guard += 1
		p.stats.health = 100.0
		var st := story.step()
		var q_id: String = story.quest().id
		var here := "%s/%s" % [q_id, st.id]
		var before := [story.q, story.s]
		var began := Time.get_ticks_msec()
		var at := story.spot()
		if at.is_finite():
			check(ForestWorld.in_playable(at.x, at.y), "%s is inside the realm" % here)
			if not st.has("cave"):
				check(w.height_at(at.x, at.y) > 0.3 or st.do == "reach", "%s is on dry land (%.1f)" % [here, w.height_at(at.x, at.y)])
		if q_id == "ashes" and st.do == "kill":
			_reload(story)  # a reload in the middle keeps the place
			eq([story.q, story.s], before, "a reload keeps the step")
			check("ura" in story.joined, "and the people at the fire")
		match str(st.do):
			"talk", "judge":
				var who: StoryPerson = story._people.get(st.who)
				check(who != null, "%s: %s is there" % [here, st.who])
				if who == null:
					return
				_check_stands(w, who, here)
				p.teleport_to(who.global_position + Vector3(0, 0.3, 1.2))
				for i in int(st.lines):
					who.perform_interaction(p, &"interact")
				if st.do == "judge":
					who.perform_interaction(p, &"interact" if spare[q_id] else &"alt_interact")
				await tree.process_frame
			"search":
				eq(story._marks.size(), story._total(st), "%s: every mark is laid" % here)
				for m in story._marks.duplicate():
					_check_stands(w, m, here)
					m.perform_interaction(p, &"interact")
				story.check()
			"reach":
				p.teleport_to(w.ground_point(at.x, at.y) + Vector3.UP * 0.4)
				story.check()
			"cave":
				await _go_down(s, story._room_floor(st.cave, "hall" if st.cave == "kharum_cave" else "junction", 0))
				story.check()
			"fire":
				var fire := w.spawn_structure(&"campfire", Transform3D(Basis(), story.stand(ForestWorld.SPAWN + Vector2(3, 3)))) as Campfire
				fire.add_fuel(500.0)
				fire.ignite()
				story.check()
			"shelter":
				w.spawn_structure(&"piece", Transform3D(Basis(), story.stand(ForestWorld.SPAWN + Vector2(-5, 3))), {"piece": "canopy", "built": true})
				story.check()
			"build":
				for i in int(st.n):
					w.spawn_structure(&"piece", Transform3D(Basis(), story.stand(ForestWorld.SPAWN + Vector2(18 + 3 * i, 9))), {"piece": st.piece, "built": true})
				story.check()
			"dawn":
				w.day_night.time_hours = 23.0
				story.check()
				eq([story.q, story.s], before, "%s: the evening is not the dawn" % here)
				w.day_night.day += int(st.nights)
				w.day_night.time_hours = 7.0
				story.check()
			"have":
				for item: String in st.items:
					p.inventory.add_item(StringName(item), int(st.items[item]))
				if st.items.has("torch"):
					p.inventory.equip_slot(p.inventory.first_slot_of(&"torch"))
				if st.has("at"):
					story.check()
					eq([story.q, story.s], before, "%s: they are brought, not just carried" % here)
					p.teleport_to(w.ground_point(at.x, at.y) + Vector3.UP * 0.4)
				story.check()
			"resident":
				w.cave_system.resident_died("%s:%s" % [st.cave, st.species])
				story.check()
			"raid":
				w.day_night.time_hours = 23.0
				p.teleport_to(w.ground_point(ForestWorld.SPAWN.x, ForestWorld.SPAWN.y) + Vector3.UP * 0.4)
				story.check()
				check(w.raids.active() and story.raid_on, "%s: they come at night" % here)
				w.raids.call_off()
				story.check()
				story.check()
			"kill", "beast":
				if st.has("cave"):
					await _go_down(s, story._room_floor(st.cave, st.room, 0))
				else:
					p.teleport_to(w.ground_point(at.x + 25.0, at.y) + Vector3.UP * 0.4)
				story.check()
				eq(story._foes.size(), story._total(st) - story.fallen, "%s: all of them are there" % here)
				for f in story._foes.duplicate():
					if st.has("cave"):
						_check_stands(w, f, here)
				for i in 30:
					await tree.physics_frame
				for f in story._foes.duplicate():
					if st.has("cave") and is_instance_valid(f):
						_check_stands(w, f, here + " after a moment")
					if is_instance_valid(f) and not f.is_dead():
						if f is HumanNPC:
							f.die(true)
						else:
							f.die(&"spear")
				story.check()
		print("    %s  %d ms" % [here, Time.get_ticks_msec() - began])
		if [story.q, story.s] == before:
			check(false, "%s does not let him on (%d/%d)" % [here, story._count(st), story._total(st)])
			return
	check(guard < 90, "the story comes to an end")


func _go_down(s: GameSession, at: Vector3) -> void:
	check(at.is_finite(), "the room has a floor")
	s.player.teleport_to(at + Vector3.UP * 0.3)
	for i in 240:
		await tree.physics_frame
		if s.world.cave_system.cave_at(at + Vector3.UP * 0.5).is_ready_near(at):
			break


func _check_stands(w: ForestWorld, n: Node3D, where: String) -> void:
	var pos := n.global_position
	var cave := w.cave_system.cave_at(pos + Vector3.UP * 0.6)
	var ground := cave.floor_at(pos + Vector3.UP * 0.5) if cave else w.height_at(pos.x, pos.z)
	check(absf(pos.y - ground) < 0.7, "%s: %s stands on the ground (%.2f over %.2f)" % [where, n.name, pos.y, ground])
	check(ground > 0.2 or cave != null, "%s: %s is dry" % [where, n.name])


func _reload(story: Story) -> void:
	story.load_state(JSON.parse_string(JSON.stringify(story.save_state())))


func test_the_other_choices_and_a_late_roof() -> void:
	var s: GameSession = await _boot()
	var story: Story = s.world.story
	var clock := s.world.day_night
	clock.day = 2
	clock.time_hours = 2.0
	story.load_state({"active": true, "q": "white", "s": 4})
	story._advance()
	eq(story.step().id, "dawn", "the roof stands at two in the night")
	clock.time_hours = 7.0
	s.player.stats.health = 100.0
	story.check()
	eq(story.quest().id, "smoke", "the sunrise four hours later counts")
	story.load_state({"active": true, "q": "ashes", "s": 2, "fallen": 2, "joined": ["ura"]})
	await _walk(s, {"ashes": false, "belly": true})
	eq(story.ending(), "END_END_SPARE", "the other two choices make another ending")
	check(not "tikh" in story.joined, "the one he killed is not at the fire")
	story.dismiss()
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Where people wait a fire burns and their things lie about them; it all goes with the step, and is no fire of the player's.
func test_story_places_are_lived_in() -> void:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	var st: Story = s.world.story
	st.load_state({"active": true, "q": "ashes", "s": 3, "joined": ["ura"]})
	var at := st.spot()
	s.player.teleport_to(s.world.ground_point(at.x + 6.0, at.y) + Vector3.UP * 0.4)
	for i in 4:
		await tree.physics_frame
	st.check()
	var fires: Array = st._scene.values().filter(func(n: Node) -> bool: return n is Campfire)
	check(fires.size() >= 1, "a fire burns by the runaway")
	for f: Campfire in fires:
		check(not f.is_in_group("interactable"), "nobody leaves his meat on a fire that is not saved")
		check(f.is_lit() and not ForestWorld.is_player_structure(f.structure_id), "lit, and nobody takes it for the player's")
		check(f.global_position.distance_to(st._people["tikh"].global_position) > 1.2 or fires.size() > 1, "not on top of him")
	check(st._scene.has("kit_tikh") and st._scene["kit_tikh"].get_child_count() > 0, "his things lie by him")
	check(not JSON.stringify(s.build_save()).contains("story_fire"), "nothing of it goes into the save")
	st.load_state({"active": true, "q": "white", "s": 0})
	check(st._scene.is_empty(), "gone with the step")
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _to_step(story: Story, q_id: String, step_id: String) -> void:
	for i in Story.quests().size():
		if Story.quests()[i].id == q_id:
			story.q = i
			for k in Story.quests()[i].steps.size():
				if Story.quests()[i].steps[k].id == step_id:
					story.s = k
	story._enter_step()


## The one the Grey People left behind: three ways, and each has its night and its number at the smoke.
func test_the_one_left_behind() -> void:
	var s: GameSession = await _boot()
	var story: Story = s.world.story
	s.world.wildlife.enabled = false
	story.set_process(false)
	for row: Array in [["interact", "spare", 0, 0], ["alt_interact", "end", 2, 3], ["gesture", "flee", 3, 4]]:
		story.choices.clear()
		s.world.day_night.day = 1
		s.world.day_night.time_hours = 17.0
		_to_step(story, "white", "stray")
		var who: StoryPerson = story._people.stray
		for i in 2:
			who.perform_interaction(s.player, &"interact")
		eq(who.get_interactions(s.player).size(), 3, "three ways to deal with him")
		who.perform_interaction(s.player, StringName(row[0]))
		await tree.process_frame
		eq(story.choices.get("white"), row[1], "%s is remembered" % row[1])
		eq(story.step().id, "roof", "and the evening goes on")
		check(story.leads() and not s.world.raids._launch_due(90.0), "no chance raid comes on top of it")
		s.world.day_night.time_hours = 22.5
		story.check()
		eq(s.world.raids.party.size(), row[2], "%s: the men of that night" % row[1])
		s.world.raids.call_off()
		story.check()
		check(not s.world.raids.active(), "they come once")
		_to_step(story, "smoke", "camp")
		if row[3] > 0:
			eq(story._total(story.step()), row[3], "%s: the men at the smoke" % row[1])
			check(not story.spot().is_finite(), "nobody told him where it is")
		else:
			eq(story._total(story.step()), 5 if story.choices.white_word == "lie" else 3, "what he said may be a lie")
			check(story.spot().is_finite(), "the map knows the place")
		check(not "/" in story.line(), "the line does not count them for him")
		story._clear_step()
		story._people.clear()
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Someone who goes along: he follows, fights, falls, is helped up, and is there again after a reload.
func test_a_companion() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var story: Story = w.story
	w.wildlife.enabled = false
	for a in w.wildlife.living():
		a.queue_free()
	_to_step(story, "smoke", "free")
	story._advance()
	eq(story.mates.keys(), ["dar"], "he goes along")
	var m: Companion = story._mates.dar
	var start := s.player.global_position
	m.global_position = start + Vector3(9, 0.2, 0)
	for i in 240:
		await tree.physics_frame
	check(m.global_position.distance_to(s.player.global_position) < 5.0, "he comes to the player (%.1f m)" % m.global_position.distance_to(s.player.global_position))
	m.take_damage(30.0, s.player)
	eq(m.health, m.max_health, "the player cannot hurt him")
	var foe := HumanNPC.new()
	foe.setup("probe_foe", &"varkai", "GREY1", w.factions, w, m.global_position, m.global_position + Vector3(4, 0.1, 0), 5)
	foe.armed = true
	foe.weapon = &"club"
	w.add_child(foe)
	foe._engage(s.player)
	for i in 1500:
		s.player.stats.health = 100.0
		await tree.physics_frame
		if foe.health < foe.max_health or foe.is_dead():
			break
	check(foe.health < foe.max_health, "he fights whoever fights the player")
	foe.die(false)
	m.take_damage(900.0, foe)
	check(m.down and m.is_dead() and not m in tree.get_nodes_in_group("corpse"), "beaten down, not dead")
	m.perform_interaction(s.player, &"interact")
	check(not m.down and m.health > 1.0, "a hand gets him up")
	check(story.call_mates() and m.sent and m.waiting, "the call lets him go when he is near")
	m.global_position = m.lodge + Vector3(60, 0, 0)
	s.player.global_position = m.lodge + Vector3(160, 0, 0)
	story.check()
	check(m.global_position.distance_to(m.lodge) < 1.0, "out of sight he is at the camp")
	_reload(story)
	story.check()
	m = story._mates.dar
	check(m.sent and m.global_position.distance_to(m.lodge) < 1.0, "and still there after a reload")
	s.player.global_position = start + Vector3.UP * 0.2
	check(story.call_mates() and not m.sent and not m.waiting, "called, he comes")
	_reload(story)
	story.check()
	check(is_instance_valid(story._mates.get("dar")) and not story._mates.dar.down, "he is there after a reload")
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The night of the raid: he lies on the ground, nothing is saved, and it leaves the world as the evening needs it.
func test_the_opening_night() -> void:
	Game.opening = true
	var s: GameSession = await _boot()
	check(not Game.opening, "it plays once")
	var o := s.get_node("Opening") as Opening
	check(s.player.floored and s.world.day_night.is_night(), "he lies there in the night")
	check(not s.save_to("opening_probe"), "the night is not saved")
	o._wake()
	await tree.create_timer(7.5).timeout
	check(not s.has_node("Opening") and not s.player.floored and s.player.input_enabled, "he gets up")
	near(s.world.day_night.time_hours, FirstNight.START_HOUR, 0.3, "in the afternoon")
	check(s.world.raids.enabled and s.world.wildlife.enabled and not s.world.day_night.frozen, "the world goes on")
	check(s.world.story.is_processing() and s.world.story.step().id == "ura", "and the story begins")
	eq(tree.get_nodes_in_group("npc").filter(func(n: HumanNPC) -> bool: return n.npc_id.begins_with("opening")).size(), 0, "they are gone")
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## He sleeps through the night of the choice: they come all the same, and a reload in the middle brings them again.
func test_the_night_slept_through() -> void:
	var s: GameSession = await _boot()
	var story: Story = s.world.story
	s.world.wildlife.enabled = false
	story.set_process(false)
	story.choices = {"white": "flee"}
	s.world.day_night.day = 1
	s.world.day_night.time_hours = 20.5
	_to_step(story, "white", "dawn")
	for i in 60:
		s.world.advance_time(10.0)
		if s.world.raids.wake_player:
			break
	check(s.world.raids.wake_player, "they wake him")
	eq(s.world.raids.party.size(), 3, "all three")
	check(s.world.day_night.time_hours > 21.9 or s.world.day_night.time_hours < 3.0, "in the night")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(story.save_state()))
	s.world.raids.call_off()
	s.world.raids.wake_player = false
	story.load_state(saved)
	story.check()
	check(s.world.raids.active(), "a reload is no way out")
	s.world.raids.call_off()
	story.check()
	story.check()
	check(not s.world.raids.active(), "but they come once")
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
