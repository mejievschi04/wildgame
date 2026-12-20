class_name AutoShot
extends Node
## DEV TOOL: deterministic screenshots for verification.
## Usage: godot --path . -- --autoshot=/abs/out.png [--shot-frames=120] [--shot-hour=21.5] [--shot-scenario=inventory]
## Scenarios: none, inventory, journal, pause, camp (lit fire + bed in view), kit (starter items), prompt (aim at sticks),
## tribe (Skyrang with two Frosttusk), tribelife (a clan city at work or asleep; SHOT_CAMP=kharum|north|varkai),
## flow (menu → new game through the loading screen; run on main_menu.tscn), keyart (menu art, SHOT_HERD / SHOT_FIRE), build (hut + lean-to + blueprint + active ghost), buildmenu (radial menu), fauna (all species, live), spear / club / bow / axe / knife (weapon in hand; bow mid-draw unless SHOT_REST, SHOT_AIM, SHOT_HOLD), arrows (arrows shot into a deer from the side), river (main river valley from the bank), house (3/4 view of the build demo), farm (garden beds + wild plants), tree (a standing tree at eye level, SHOT_TREE, SHOT_DIST), blood (a pool, a trail and a spray on the ground in front of the camera), logs (logs on the shoulder, SHOT_LOGS / SHOT_LOGPOSE / SHOT_LOGHAND / SHOT_LOGDROP).

var out_path := ""
var frames := 120
var shot_list: Array[int] = []
var _chop_tree: TreeNode
var _duel: HumanNPC
var _beast: Animal
var _side_cam: Camera3D
var _gore_pending := false
var hour := -1.0
var scenario := ""
var bench_off := PackedStringArray()
var _n := 0
var _fps_samples: Array[float] = []


## Screenshot tuning from environment variables named SHOT_<KEY> (e.g. SHOT_DIST, SHOT_ANIM).
static func _env(key: String) -> String:
	return OS.get_environment("SHOT" + "_" + key.to_upper())


## True when this run was started for screenshots or a benchmark tour (it must leave the player's saves alone).
static func active() -> bool:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--autoshot="):
			return true
	return false


## DEV: --shot-save=/abs/copy.json starts the session from that save (a copy: AutoShot never writes it).
static func requested_save() -> Dictionary:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot-save="):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(a.substr(12)))
			return parsed if parsed is Dictionary else {}
	return {}


static func attach_if_requested(parent: Node) -> void:
	var args := {}
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--") and "=" in a:
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1]
	if not args.has("autoshot"):
		return
	var s := AutoShot.new()
	s.out_path = args.autoshot
	var fl := str(args.get("shot-frames", "120")).split(",", false)
	for f in fl:
		s.shot_list.append(int(f))
	s.frames = s.shot_list.max()
	s.hour = float(args.get("shot-hour", "-1"))
	s.scenario = args.get("shot-scenario", "")
	s.bench_off = str(args.get("bench-off", "")).split(",", false)
	s.process_mode = Node.PROCESS_MODE_ALWAYS
	parent.set_meta("no_focus_pause", true)  # unfocused automation window must not auto-pause
	if s.scenario == "flow":  # from the menu: start a new game and keep shooting through the loading screen
		parent.get_tree().root.add_child.call_deferred(s)
		return
	parent.add_child.call_deferred(s)


func _lay_blood(session: GameSession) -> void:
	var p := session.player
	var fwd := -p.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		fwd = Vector3(0, 0, -1)
	fwd = fwd.normalized()
	var w := session.world
	var origin := p.global_position + fwd * 2.5
	Gore.decal(w, origin, 0.9)
	for i in 7:
		var at := origin + fwd * (0.55 + float(i) * 0.48)
		var smear := fwd * (1.7 if i > 1 else 0.0)
		Gore.decal(w, at, 0.16 if i > 0 else 0.22, smear)


func _hit_spray(session: GameSession) -> void:
	var p := session.player
	var fwd := -p.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, -1)
	var at := p.global_position + fwd * 2.4 + Vector3.UP * 1.05
	Gore.burst(session.world, at, fwd + Vector3.UP * 0.35, 22)


func _city_people(session: GameSession, id: String) -> void:
	var c := Camps.site(Camps.REGIONAL_BASES[id])
	session.world.camps._spawn_regional_guards(id, c, int(Camps.REGIONAL_BASES[id].level))
	# The shot may move these people away from their city; leave them in the scene.
	session.world.camps.set_process(false)


func _ready() -> void:
	if scenario == "flow":
		get_tree().create_timer(0.6).timeout.connect(Game.new_game)
		return
	var session := get_parent() as GameSession
	if session == null:
		return
	if hour >= 0.0:
		session.world.day_night.time_hours = hour
	var p := session.player
	if scenario == "hud":
		p.stats.health = 64.0
		p.stats.stamina = 38.0
		p.stats.hunger = 22.0
		p.stats.thirst = 71.0
		p.stats.add_condition(&"bleeding")
	if scenario in ["inventory", "camp", "kit", "journal", "prompt", "craft"]:
		for id: StringName in [&"stick", &"stone", &"fiber", &"flint", &"berries", &"meat_raw"]:
			p.inventory.add_item(id, 6)
		p.inventory.add_item(&"flint_knife")
		p.inventory.add_item(&"stone_axe")
		p.inventory.equip_slot(p.inventory.first_slot_of(&"stone_axe"))
	if scenario == "camp":
		var fwd := -p.global_transform.basis.z
		var pos := p.global_position + fwd * 3.2
		var fire: Campfire = session.world.spawn_structure(&"campfire",
			Transform3D(Basis(), session.world.ground_point(pos.x, pos.z)))
		fire.add_fuel(600)
		fire.ignite()
		var bpos := p.global_position + fwd * 4.0 + p.global_transform.basis.x * 2.2
		session.world.spawn_structure(&"bed", Transform3D(Basis(Vector3.UP, 0.4), session.world.ground_point(bpos.x, bpos.z)))
		p.head.rotation.x = -0.25
	if scenario == "forage":  # a fruiting bush, a mushroom patch, a hazel and a leaf bed, in front of the player
		session.world.wildlife.enabled = false
		var fwd := -p.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var side := fwd.cross(Vector3.UP)
		var w := session.world
		var origin := p.global_position
		var bush := w._spawn_node(&"bush", (origin + fwd * 4.2).x, (origin + fwd * 4.2).z, 1.15)
		if not bush.bears_fruit():
			bush._add_berries(1.15)
		w._spawn_node(&"mushroom", (origin + fwd * 2.4 + side * 1.5).x, (origin + fwd * 2.4 + side * 1.5).z, 1.0)
		w._spawn_node(&"hazel", (origin + fwd * 4.6 - side * 1.7).x, (origin + fwd * 4.6 - side * 1.7).z, 1.05)
		var bed_at := origin + fwd * 3.2 - side * 0.2
		w.spawn_structure(&"bed", Transform3D(Basis(Vector3.UP, p.rotation.y), w.ground_point(bed_at.x, bed_at.z)))
		p.head.rotation.x = -0.28
	if scenario == "prompt":
		var target: Node3D = session.world.get_node_by_save_id("sticks_000")
		p.global_position = target.global_position + Vector3(-1.6, 0.2, 0.0)
		p.look_at(Vector3(target.global_position.x, p.global_position.y, target.global_position.z))
		p.head.rotation.x = -0.6
	if scenario in ["build", "buildmenu", "house"]:
		_build_demo(session)
	if scenario == "house":  # three-quarter view of the demo house: thatch, window wall, gable, log walls
		var hc := p.global_position + Vector3(7, 0, -1)
		var eye := hc + Vector3(-5.2, 0, 2.2)
		p.global_position = session.world.ground_point(eye.x, eye.z) + Vector3.UP * 0.3
		p.look_at(Vector3(hc.x, p.global_position.y, hc.z))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = 0.05
	if scenario == "basefire":  # two of your own fires away from you: on-screen markers + smoke plume
		session.world.wildlife.enabled = false
		session.world.weather.set_state(&"clear", true)
		var fw := -p.global_transform.basis.z
		for e: Array in [[fw.rotated(Vector3.UP, 0.35), 70.0], [-fw, 45.0], [fw.rotated(Vector3.UP, -0.3), 25.0]]:
			var at: Vector3 = p.global_position + (e[0] as Vector3) * float(e[1])
			var fire: Campfire = session.world.spawn_structure(&"campfire", Transform3D(Basis(), session.world.ground_point(at.x, at.z)))
			fire.add_fuel(600)
			fire.ignite()
		p.head.rotation.x = 0.08
	if scenario == "moon":  # look up at the moon (use with --shot-hour at night)
		session.world.wildlife.enabled = false
		session.world.weather.set_state(&"clear", true)
		var md: Vector3 = session.world.day_night.moon_direction()
		p.look_at(p.global_position + Vector3(md.x, 0, md.z))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = asin(clampf(md.y, -1.0, 1.0)) * 0.85
	if scenario == "farm":  # four garden beds at different stages, wild plants beside them
		session.world.wildlife.enabled = false
		var w := session.world
		var fwd := -p.global_transform.basis.z
		var side := fwd.cross(Vector3.UP).normalized()
		var plan := [[&"grain", 1.0, -1.2], [&"carrot", 0.8, 1.2], [&"flax", 0.55, -1.2], [&"herb", 0.3, 1.2]]
		for i in plan.size():
			var e: Array = plan[i]
			var at: Vector3 = p.global_position + fwd * (4.0 + (i / 2) * 1.8) + side * float(e[2])
			var bed: BuildingPiece = w.spawn_structure(&"piece", Transform3D(Basis.looking_at(-fwd), w.ground_point(at.x, at.z)),
				{"piece": "garden_bed", "built": true, "farm": {"crop": String(e[0]), "p": e[1], "wet": 600.0}})
			bed.farm.refresh()
		var k := 0
		for kind: StringName in [&"wild_grain", &"flax", &"wild_carrot", &"herbs", &"reeds", &"hazel", &"clay"]:
			var at: Vector3 = p.global_position + fwd * 9.0 + side * (k - 3.0) * 1.7
			w._spawn_node(kind, at.x, at.z)
			k += 1
		p.head.rotation.x = -0.3
	if scenario in ["rain", "storm", "fog", "cloudy"]:
		session.world.weather.set_state(StringName(scenario), true)
	if _env("weather") != "":  # SHOT_WEATHER=cloudy etc. with any scenario
		session.world.weather.set_state(StringName(_env("weather")), true)
	if scenario == "hunt":  # a wolf pack hunting a deer herd, live, seen from a rise
		var wl := session.world.wildlife
		wl.enabled = false
		var fwd := -p.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := fwd.cross(Vector3.UP)
		var hc := p.global_position + fwd * 40.0
		var deer: Array[Animal] = []
		for i in 5:
			var q := hc + right * (i - 2) * 3.0 + fwd * randf_range(-2, 2)
			deer.append(wl.spawn(&"deer", session.world.ground_point(q.x, q.z) + Vector3.UP * 0.2))
		for a in deer:
			a.herd = deer.duplicate()
			a._set_state(Animal.State.GRAZE)
		var pack: Array[Animal] = []
		for i in 3:
			var q := hc - right * 32.0 + fwd * (i * 3.0)
			pack.append(wl.spawn(&"wolf", session.world.ground_point(q.x, q.z) + Vector3.UP * 0.2))
		for w in pack:
			w.herd = pack.duplicate()
			w.hungry = true
		pack[0].brain.start_hunt(deer[0])
		p.head.rotation.x = -0.12
		var log_state := func() -> void:
			print("HUNT deer=", deer.map(func(a: Animal) -> String: return "%s/%.0f" % [Animal.State.keys()[a.state], a.health]),
				" wolves=", pack.map(func(a: Animal) -> String: return "%s@%.0fm" % [Animal.State.keys()[a.state],
				a.global_position.distance_to(deer[0].global_position)]))
		for t in [1.0, 4.0, 8.0, 12.0, 16.0, 20.0, 26.0]:
			get_tree().create_timer(t).timeout.connect(log_state)
	if scenario == "wildlife":
		var wl := session.world.wildlife
		wl.enabled = false
		var fwd := -p.global_transform.basis.z
		var c := p.global_position + fwd * 9.0
		var herd := wl.spawn_group(&"deer", 3, c)
		for i in herd.size():
			var pos := c + p.global_transform.basis.x * (i - 1) * 3.0
			herd[i].global_position = session.world.ground_point(pos.x, pos.z) + Vector3.UP * 0.2
			herd[i].rotation.y = p.rotation.y + PI * 0.5 + i * 0.4
			herd[i].set_physics_process(false)  # pose for the screenshot
			herd[i]._play(["graze", "walk", "alert"][i])
		var wc := p.global_position + fwd * 15.0 + p.global_transform.basis.x * 5.0
		for i in 2:
			var w := wl.spawn(&"wolf", session.world.ground_point(wc.x + i * 2.0, wc.z) + Vector3.UP * 0.2)
			w.rotation.y = p.rotation.y + PI * 0.8
			w.set_physics_process(false)
			w._play("walk" if i == 0 else "idle")
		p.head.rotation.x = -0.12
	if scenario == "fauna":  # every species in a row, physics ON (checks ground contact + live animation)
		var wl := session.world.wildlife
		wl.enabled = false
		var cam := p.get_viewport().get_camera_3d()
		var fwd := -cam.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := fwd.cross(Vector3.UP)
		var row := [[&"wolf", -1.2, 6.0], [&"deer", 1.2, 7.5], [&"bear", 4.0, 8.0], [&"rhino", -5.5, 12.0], [&"bison", 6.5, 11.0], [&"megaloceros", -8.0, 14.0], [&"lion", 2.6, 6.5], [&"mammoth", 1.0, 15.0]]
		for e: Array in row:
			var pos: Vector3 = p.global_position + fwd * float(e[2]) + right * float(e[1])
			var a := wl.spawn(e[0], session.world.ground_point(pos.x, pos.z) + Vector3.UP * 0.3)
			a.rotation.y = atan2(fwd.x, fwd.z) + PI * 0.5
			a.calm_until = 1e9
			a.hungry = false
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			for a: Animal in wl.living():
				var g := session.world.height_at(a.global_position.x, a.global_position.z)
				print("FAUNA_GROUND %s body_y-ground=%.2f" % [a.species, a.global_position.y - g]))
		p.head.rotation.x = -0.05
	if _env("at") != "":  # SHOT_AT=x,z[,yaw_deg]: stand anywhere on the map (streams the region in)
		var a := _env("at").split(",")
		var pos := session.world.ground_point(float(a[0]), float(a[1])) + Vector3.UP * 0.3
		p.global_position = pos
		p.rotation.y = deg_to_rad(float(a[2])) if a.size() > 2 else 0.0
		p.head.rotation.x = float(_env("pitch")) if _env("pitch") != "" else -0.05
		if _env("alt") != "":  # SHOT_ALT=m: hover that high above the ground (player physics frozen) for relief views
			p.global_position.y += float(_env("alt"))
			p.set_physics_process(false)
	if _env("cave") != "":  # SHOT_CAVE=x,y,z[,yaw_deg[,pitch]]: stand inside a cave (all of it loaded first)
		var a := _env("cave").split(",")
		var cs := session.world.cave_system
		if cs:
			for c in cs.caves:
				c.load_now()
		p.global_position = Vector3(float(a[0]), float(a[1]), float(a[2]))
		p.velocity = Vector3.ZERO
		p.rotation.y = deg_to_rad(float(a[3])) if a.size() > 3 else 0.0
		p.head.rotation.x = deg_to_rad(float(a[4])) if a.size() > 4 else -0.05
		if _env("torch") != "":
			p.give_item(&"torch", 1)
			p.equip_id(&"torch")
		if _env("freeze") != "":
			p.set_physics_process(false)
	if scenario == "blood":
		session.world.wildlife.enabled = false
		p.set_physics_process(false)
		p.head.rotation.x = -0.22
	if scenario == "tribe":  # Skyrang in a row with two Frosttusk, held in their idle pose
		session.world.wildlife.enabled = false
		_city_people(session, "kharum")
		_city_people(session, "north")
		session.world.factions.change(&"kharum", 100.0)
		session.world.factions.change(&"north", 100.0)
		var cam := p.get_viewport().get_camera_3d()
		var fwd := -cam.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := fwd.cross(Vector3.UP)
		var ids := ["npc_base_kharum_0", "npc_base_kharum_2", "npc_base_kharum_1", "npc_base_north_0", "npc_base_north_1", "npc_base_kharum_3"]
		if _env("ids") != "":  # e.g. SHOT_IDS=npc_base_kharum_0,npc_base_north_1 for close portraits
			ids.assign(_env("ids").split(",", false))
		for i in ids.size():
			var n: HumanNPC = session.world.camps.npcs[ids[i]]
			var dist := float(_env("dist")) if _env("dist") != "" else 3.4
			var mid := (ids.size() - 1) * 0.5
			var pos: Vector3 = p.global_position + fwd * (dist + absf(i - mid) * 0.25) + right * (i - mid) * 0.9
			n.global_position = session.world.ground_point(pos.x, pos.z)
			n.rotation.y = atan2(-fwd.x, -fwd.z) + deg_to_rad(float(_env("turn")) if _env("turn") != "" else 0.0)
			n.set_physics_process(false)
			var clip := _env("anim")  # e.g. life/sleep, life/work, combat/throw
			n._play(clip if clip != "" and n._anim.has_animation(clip) else "idle")
			if _env("anim_t") != "" and n._anim.has_animation(clip):
				n._anim.speed_scale = 0.0
				n._anim.seek(float(_env("anim_t")), true)
		p.head.rotation.x = float(_env("pitch")) if _env("pitch") != "" else -0.12
	if scenario == "tribelife":  # a clan city seen from outside: at work by day, asleep around the fire at night
		session.world.wildlife.enabled = false
		var city := str(_env("camp") if _env("camp") != "" else "kharum")
		_city_people(session, city)
		var g: TribeGroup = session.world.camps.groups["base_" + city]
		var at := g.home + Vector3(1.5, 0.0, -9.5)  # the side without shelters
		p.global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.3
		p.look_at(Vector3(g.home.x, p.global_position.y, g.home.z))
		p.rotation.x = 0
		p.head.rotation.x = -0.3
		for f: StringName in session.world.factions.defs:
			session.world.factions.change(f, 60.0)
	if scenario == "carcass":
		var cpos: Vector3 = session.world.get_node("POI_Carcass").global_position
		p.global_position = cpos + Vector3(3.0, 0.5, 2.0)
		p.look_at(Vector3(cpos.x, p.global_position.y, cpos.z))
		p.rotation.x = 0
		p.head.rotation.x = -0.35
	if scenario == "notch":  # a tree chopped 4 times, seen from beside the chopper: notch + chips on the ground
		session.world.wildlife.enabled = false
		var tn: TreeNode = null
		for n in session.get_tree().get_nodes_in_group("resource_node"):
			# An alder (crown high up) keeps the view clear of low spruce branches.
			if n is TreeNode and n.species == &"alder" and n.global_position.distance_to(p.global_position) > 6.0 \
					and (tn == null or n.global_position.distance_to(p.global_position) < tn.global_position.distance_to(p.global_position)):
				tn = n
		var chopper := tn.global_position + Vector3(1.4, 0.3, 0)
		p.global_position = chopper
		p.inventory.add_item(&"stone_axe")
		for i in 4:
			tn.on_hit(p, ItemDB.get_item(&"stone_axe"))
		var notch := tn.to_global(Vector3(tn._trunk_c.x, tn.cut_h, tn._trunk_c.y))
		p.global_position = tn.global_position + Vector3(1.5, 0.0, 0.55)
		p.global_position.y = session.world.height_at(p.global_position.x, p.global_position.z) + 0.2
		p.look_at(Vector3(notch.x, p.global_position.y, notch.z))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = -0.62
	if scenario == "lop":  # an alder felled away from the camera, crown on; SHOT_LIMB=1 lops it (shot mid-fade)
		session.world.wildlife.enabled = false
		var tn: TreeNode = null
		for n in session.get_tree().get_nodes_in_group("resource_node"):
			if n is TreeNode and n.species == &"alder" and n.global_position.distance_to(p.global_position) > 6.0 \
					and (tn == null or n.global_position.distance_to(p.global_position) < tn.global_position.distance_to(p.global_position)):
				tn = n
		p.global_position = tn.global_position + Vector3(1.4, 0.3, 0)
		p.inventory.add_item(&"stone_axe")
		for i in tn.fell_hits:
			tn.on_hit(p, ItemDB.get_item(&"stone_axe"))
		tn.complete_fall()
		if _env("limb") != "":
			for i in TreeNode.LIMB_HITS:
				tn.on_hit(p, ItemDB.get_item(&"stone_axe"))
		var base := tn.to_global(Vector3(tn._trunk_c.x, tn.cut_h, tn._trunk_c.y))
		var side := tn.fall_dir.cross(Vector3.UP)
		p.global_position = base - tn.fall_dir * 2.2 + side * float(_env("side") if _env("side") != "" else "1.6")
		p.global_position.y = session.world.height_at(p.global_position.x, p.global_position.z) + 0.2
		p.look_at(Vector3(base.x, p.global_position.y, base.z) + tn.fall_dir * float(_env("ahead") if _env("ahead") != "" else "1.0"))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = float(_env("pitch") if _env("pitch") != "" else "-0.45")
	if scenario in ["wheel", "pouch"]:  # weapon wheel held / the pouch open, with a varied kit
		session.world.wildlife.enabled = false
		for id: StringName in [&"stone_axe", &"spear", &"bow", &"club", &"flint_knife", &"torch", &"sickle"]:
			p.inventory.add_item(id)
		for e: Array in [[&"arrow", 12], [&"meat_cooked", 3], [&"berries", 9], [&"bandage", 2], [&"wood", 6], [&"stick", 14],
				[&"fiber", 20], [&"flint", 4], [&"stone", 7], [&"campfire_kit", 1], [&"herb", 5], [&"waterskin_boiled", 1]]:
			p.inventory.add_item(e[0], e[1])
		p.equip_id(&"stone_axe")
		if scenario == "wheel":
			session.weapon_wheel.open.call_deferred()
			(func() -> void:
				session.weapon_wheel._aim = Vector2(70, -40)
				session.weapon_wheel._pick()).call_deferred()
		else:
			session.open_inventory.call_deferred(0)
	if scenario == "map":  # the world map open, after a bit of exploring, with a fire and a waypoint
		session.world.wildlife.enabled = false
		var w := session.world
		if _env("walked") == "all":  # SHOT_WALKED=all: the whole valley explored; otherwise a walk east from the start
			w.map_fog.fill(255)
			w.map_fog_rev += 1
		else:
			for k in 40:
				w.reveal_map(ForestWorld.SPAWN.x + k * 70.0, ForestWorld.SPAWN.y + sin(k * 0.25) * 420.0, MapData.REVEAL_RADIUS * 1.5)
		w.missions.take("scout")
		w.missions.offer_side("sq01_lost_child")
		w.missions.take_side("sq01_lost_child")
		var fp := p.global_position + Vector3(6, 0, 3)
		var fire: Campfire = w.spawn_structure(&"campfire", Transform3D(Basis(), w.ground_point(fp.x, fp.z)))
		fire.add_fuel(300)
		fire.ignite()
	if scenario == "felled":  # a felled alder: cut stump + the butt of the trunk lying beside it
		session.world.wildlife.enabled = false
		var ft: TreeNode = null
		for n in session.get_tree().get_nodes_in_group("resource_node"):
			if n is TreeNode and n.species == &"alder" and n.global_position.distance_to(p.global_position) > 6.0 \
					and (ft == null or n.global_position.distance_to(p.global_position) < ft.global_position.distance_to(p.global_position)):
				ft = n
		p.global_position = ft.global_position + Vector3(1.4, 0.3, 0)
		for i in ft.fell_hits:
			ft.on_hit(p, ItemDB.get_item(&"stone_axe"))
		ft.complete_fall()
		for i in 2:  # buck two logs off the top end
			ft.on_hit(p, ItemDB.get_item(&"stone_axe"))
		var stump := ft.to_global(Vector3(ft._trunk_c.x, ft.cut_h, ft._trunk_c.y))
		p.global_position = ft.global_position + Vector3(1.0, 0.0, 4.5)
		p.global_position.y = session.world.height_at(p.global_position.x, p.global_position.z) + 0.2
		p.look_at(Vector3(stump.x - 4.0, p.global_position.y, stump.z))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = -0.35
	if scenario == "tree":  # a standing tree from a walker's eye, SHOT_DIST m away (SHOT_TREE=spruce / pine / alder)
		session.world.wildlife.enabled = false
		var tkind := _env("tree")
		var near: TreeNode = null
		for n in session.get_tree().get_nodes_in_group("resource_node"):
			if n is TreeNode and (tkind == "" or String((n as TreeNode).species) == tkind) \
					and (near == null or n.global_position.distance_to(p.global_position) < near.global_position.distance_to(p.global_position)):
				near = n
		if near:
			var td := float(_env("dist")) if _env("dist") != "" else 3.5
			var at := near.global_position + Vector3(td, 0, td * 0.4)
			p.global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.3
			p.look_at(Vector3(near.global_position.x, p.global_position.y, near.global_position.z))
			p.rotation = Vector3(0, p.rotation.y, 0)
			p.head.rotation.x = float(_env("pitch")) if _env("pitch") != "" else 0.25
	if scenario == "fell":  # chop a tree from one side, then watch the fall and the bucking from 16 m to the side
		session.world.wildlife.enabled = false
		var kind := _env("tree")  # e.g. SHOT_TREE=spruce / alder / jungle
		var best: TreeNode = null
		for n in session.get_tree().get_nodes_in_group("resource_node"):
			if n is TreeNode and (kind == "" or String((n as TreeNode).species) == kind) \
					and (best == null or n.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position)):
				best = n
		_chop_tree = best
		var side := Vector3(1, 0, 0)
		var axe := ItemDB.get_item(&"stone_axe")
		p.global_position = best.global_position - side * 1.3 + Vector3.UP * 0.3
		for i in best.fell_hits:
			best.on_hit(p, axe)
		var vd := float(_env("dist")) if _env("dist") != "" else 16.0
		var view := best.global_position + Vector3(0, 0, vd) + side * vd * 0.3
		p.global_position = session.world.ground_point(view.x, view.z) + Vector3.UP * 0.3
		p.look_at(Vector3(best.global_position.x + vd * 0.3, p.global_position.y, best.global_position.z))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = float(_env("pitch")) if _env("pitch") != "" else 0.15
		if _env("alt") != "":
			p.global_position.y += float(_env("alt"))
			p.set_physics_process(false)
		if _env("twigs") != "":  # SHOT_TWIGS=1: after the landing, look down at the twigs the crown shed (no bucking)
			get_tree().create_timer(7.0).timeout.connect(func() -> void:
				var sum := Vector3.ZERO
				var count := 0
				for n in get_tree().get_nodes_in_group("pickup"):
					if n is WorldPickup and (n as WorldPickup).stack.id == &"stick" \
							and (n as Node3D).global_position.distance_to(best.global_position) < 30.0:
						var q := (n as Node3D).global_position
						print("TWIG above_ground=%.2f" % (q.y - session.world.height_at(q.x, q.z)))
						sum += q
						count += 1
				if count == 0:
					return
				var mid := sum / count
				var eye := mid + best.fall_dir.cross(Vector3.UP) * 9.0 - best.fall_dir * 4.0
				var up := 7.0
				if _env("near") != "":  # SHOT_NEAR=1: eye level, 3 m from the twig nearest the stump
					var pick: Vector3 = Vector3.INF
					for n in get_tree().get_nodes_in_group("pickup"):
						var q := (n as Node3D).global_position
						if n is WorldPickup and (n as WorldPickup).stack.id == &"stick" and q.y > ForestWorld.WATER_LEVEL + 0.3 \
								and q.distance_to(best.global_position) < pick.distance_to(best.global_position):
							pick = q
					mid = pick
					eye = mid + (mid - best.global_position).normalized().cross(Vector3.UP) * 3.0
					up = 1.4
				p.set_physics_process(false)
				p.global_position = session.world.ground_point(eye.x, eye.z) + Vector3.UP * up
				p.look_at(Vector3(mid.x, p.global_position.y, mid.z))
				p.rotation = Vector3(0, p.rotation.y, 0)
				p.head.rotation.x = -0.6 if _env("near") == "" else -0.35)
		print("FELL ", best.node_id, " ", best.species, " h=", best.height, " cut=", best.cut_h)
		var buck := func() -> void:
			if best.stage == TreeNode.Stage.FALLEN:
				var at := p.global_position
				best.on_hit(p, axe)
				print("FELL hit limb=", best.limb, " remaining=", best.remaining)
		for t in ([] if _env("twigs") != "" else [6.0, 7.0, 9.0, 10.0, 11.0, 12.0, 13.0]):
			get_tree().create_timer(t).timeout.connect(buck)
	if scenario == "chop":
		var best: TreeNode = null
		for n in session.get_tree().get_nodes_in_group("resource_node"):
			if n is TreeNode and (best == null or n.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position)) \
					and n.global_position.distance_to(p.global_position) > 6.0:
				best = n
		_chop_tree = best
		var side := (p.global_position - best.global_position)
		side.y = 0.0
		var dist := float(_env("dist")) if _env("dist") != "" else 1.35
		p.global_position = best.global_position + side.normalized().rotated(Vector3.UP, 1.2) * dist + Vector3.UP * 0.3
		p.look_at(Vector3(best.global_position.x, p.global_position.y, best.global_position.z))
		p.rotation = Vector3(0, p.rotation.y + 0.18, 0)
		p.head.rotation.x = -0.32
		p.inventory.add_item(&"stone_axe")
		p.inventory.equip_slot(p.inventory.first_slot_of(&"stone_axe"))
		if _env("pose") != "":  # SHOT_POSE=[move:]windup|strike|rest: the swing frozen at that pose (no auto swings)
			_freeze_pose(p, _env("pose"))
			if _env("srot") != "":  # SHOT_SROT=x,y,z / SHOT_SPOS=x,y,z: try a pose without editing the styles
				var r := _env("srot").split_floats(",")
				p.swing_rot = Vector3(r[0], r[1], r[2])
			if _env("spos") != "":
				var q := _env("spos").split_floats(",")
				p.swing_pos = Vector3(q[0], q[1], q[2])
	if scenario.begins_with("tribe_"):
		var fname := scenario.substr(6)
		if not Camps.REGIONAL_BASES.has(fname):
			fname = "kharum"
		_city_people(session, fname)
		var c := Camps.site(Camps.REGIONAL_BASES[fname])
		var center := session.world.ground_point(c.x, c.y)
		var at := center + Vector3(cos(-1.25), 0, sin(-1.25)) * 6.5
		p.global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.3
		p.look_at(Vector3(center.x, p.global_position.y, center.z))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = -0.16
		session.world.wildlife.enabled = false
		session.world.factions.change(StringName(fname), 60.0)  # friendly for a calm screenshot
	if scenario == "gore":
		session.world.wildlife.enabled = false
		var c := Camps.site(Camps.REGIONAL_BASES["kharum"])
		_city_people(session, "kharum")
		var center := session.world.ground_point(c.x, c.y)
		var at := center + Vector3(cos(-1.25), 0, sin(-1.25)) * 4.0
		p.global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.3
		p.look_at(Vector3(center.x, p.global_position.y, center.z))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = -0.2
		p.inventory.add_item(&"stone_axe")
		p.inventory.equip_slot(p.inventory.first_slot_of(&"stone_axe"))
		_gore_pending = true
	if scenario == "kit":
		session.world.add_journal("JOURNAL_WATER")
	if scenario == "keyart":  # menu / loading backdrops: no HUD, no hands, a staged herd. SHOT_SPECIES, SHOT_HERD=x:z:yaw;...
		(session.get_node("UI") as CanvasLayer).visible = false
		p.hand_root.visible = false
		var wl := session.world.wildlife
		wl.enabled = false
		var cam := p.get_viewport().get_camera_3d()
		var fwd := -cam.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := fwd.cross(Vector3.UP)
		var species := StringName(_env("species")) if _env("species") != "" else &"mammoth"
		for e in _env("herd").split(";", false):
			var v := e.split(":")
			var pos: Vector3 = p.global_position + fwd * float(v[1]) + right * float(v[0])
			var sp := StringName(v[3]) if v.size() > 3 else species
			var a := wl.spawn(sp, session.world.ground_point(pos.x, pos.z) + Vector3.UP * 0.3)
			a.rotation.y = atan2(fwd.x, fwd.z) + deg_to_rad(float(v[2]) if v.size() > 2 else 90.0)
			a.calm_until = 1e9
			a.hungry = false
		if _env("fire") != "":  # SHOT_FIRE=x:z  a lit campfire relative to the camera
			var f := _env("fire").split(":")
			var fp: Vector3 = p.global_position + fwd * float(f[1]) + right * float(f[0])
			var fire: Campfire = session.world.spawn_structure(&"campfire", Transform3D(Basis(), session.world.ground_point(fp.x, fp.z)))
			fire.add_fuel(600)
			fire.ignite()
			var face := atan2(-fwd.x, -fwd.z)
			var lp: Vector3 = fp + fwd * 2.6 + right * 1.4
			var lean: BuildingPiece = session.world.spawn_structure(&"piece", Transform3D(Basis(Vector3.UP, face + 0.4), session.world.ground_point(lp.x, lp.z)), {"piece": "hut"})
			lean.complete()
			var bp: Vector3 = fp + fwd * 2.0 + right * 1.5
			var bed: Node3D = session.world.spawn_structure(&"bed", Transform3D(Basis(Vector3.UP, face + 0.4), session.world.ground_point(bp.x, bp.z)))
			bed.process_mode = Node.PROCESS_MODE_DISABLED
		if _env("fov") != "":
			Settings.set_value("video", "fov", float(_env("fov")), false)
		session.world.weather.set_state(StringName(_env("weather")) if _env("weather") != "" else &"clear", true)
	if scenario == "river":  # upstream along the main river from its west bank (valley shape, shoreline)
		session.world.wildlife.enabled = false
		var w := session.world
		var z := -1800.0  # North Pass, upstream of the lake on the C3 map
		var at := Vector2(w.river_x(z) - 38.0, z)
		p.global_position = w.ground_point(at.x, at.y) + Vector3.UP * 0.3
		var ahead := Vector2(w.river_x(z - 140.0) - 6.0, z - 140.0)
		p.look_at(Vector3(ahead.x, p.global_position.y, ahead.y))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = -0.12
	if scenario == "birds":  # look up at the sky after the flocks have gathered nearby
		var b: Birds = session.world.get_node("Birds")
		var fwd := -p.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := fwd.cross(Vector3.UP)
		for i in b._flocks.size():
			var f: Dictionary = b._flocks[i]
			f.placed = true
			f.center = p.global_position + fwd * (22.0 + 18.0 * i) + right * (i - 1.5) * 14.0 + Vector3.UP * 14.0
			f.target = f.center + right * 300.0
		for r: Dictionary in b._raptors:
			r.placed = true
			r.center = p.global_position + fwd * 90.0
		p.head.rotation.x = 0.35
	if scenario == "waterfall":  # the falls from across the river, a little downstream
		session.world.wildlife.enabled = false
		var index := clampi(int(_env("falls")), 0, session.world.waterfalls.size() - 1)
		var wf: Waterfall = session.world.waterfalls[index]
		var back := float(_env("dist")) if _env("dist") != "" else 18.0
		var slant := float(_env("slant")) if _env("slant") != "" else 2.4
		var at := Vector2(wf.foot.x, wf.foot.z) + Vector2(back * slant, back)
		print("WATERFALL lip=", wf.lip, " foot=", wf.foot)
		p.global_position = session.world.ground_point(at.x, at.y) + Vector3.UP * 0.3
		p.look_at(Vector3(wf.foot.x, p.global_position.y, wf.foot.z))
		p.rotation = Vector3(0, p.rotation.y, 0)
		p.head.rotation.x = float(_env("pitch")) if _env("pitch") != "" else 0.12
	if scenario == "landmark":  # SHOT_KIND=mammoth|totem|stones|old_camp|embers: stand 12 m from the nearest of that kind
		var want := StringName(_env("kind") if _env("kind") != "" else "mammoth")
		var best: Vector3 = Vector3.INF
		var counts := {}
		for e: Array in session.world.landmarks.placed:
			counts[e[0]] = int(counts.get(e[0], 0)) + 1
			if e[0] == want and (best == Vector3.INF or (e[1] as Vector3).length() < best.length()):
				best = e[1]
		print("LANDMARKS ", session.world.landmarks.placed.size(), " ", counts, " target=", best)
		if best != Vector3.INF:
			var dist := float(_env("dist")) if _env("dist") != "" else 12.0
			var at := best + Vector3(dist * 0.8, 0, dist * 0.6)
			var veg := session.world.get_node_or_null("Vegetation") as Vegetation
			if veg:
				veg._stream_near(Vector2(best.x, best.z))
			p.global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.3
			p.look_at(Vector3(best.x, p.global_position.y, best.z))
			p.rotation = Vector3(0, p.rotation.y, 0)
			p.head.rotation.x = float(_env("pitch")) if _env("pitch") != "" else -0.05
	if scenario == "deadwood":  # the nearest dry twig bush, 3.5 m ahead (SHOT_DIST)
		var best: Node3D = null
		for n: Node in get_tree().get_nodes_in_group("resource_node"):
			if n is ResourceNode and (n as ResourceNode).kind == &"deadwood" and (best == null
					or (n as Node3D).global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position)):
				best = n
		print("DEADWOOD count=", get_tree().get_nodes_in_group("resource_node").filter(func(n: Node) -> bool:
			return n is ResourceNode and (n as ResourceNode).kind == &"deadwood").size(), " nearest=", best.global_position if best else Vector3.INF)
		if best:
			var dist := float(_env("dist")) if _env("dist") != "" else 3.5
			var at := best.global_position + Vector3(dist, 0, 0.8)
			p.global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.2
			p.look_at(Vector3(best.global_position.x, p.global_position.y, best.global_position.z))
			p.head.rotation.x = -0.2
	if scenario == "building":  # SHOT_NAME (e.g. FamilyShelter, LookoutTower) seen from SHOT_DIST m before its door,
		# SHOT_SIDE m to the side, SHOT_ALT m up; SHOT_CITY=Kharum|North|Varkai|Aruun|PlayerCampMarker narrows the search
		var scope: Node = session.world.camps
		if _env("city") != "":
			scope = session.world.camps.find_child(_env("city"), true, false)
		var b := scope.find_child(_env("name") if _env("name") != "" else "GatheringShelter", true, false) as Node3D
		print("BUILDING ", b.get_path() if b else "none", " at ", b.global_position if b else Vector3.INF)
		if b:
			var dist := float(_env("dist")) if _env("dist") != "" else 12.0
			var side := float(_env("side")) if _env("side") != "" else 4.0
			var at := b.global_position + b.global_basis.z * dist + b.global_basis.x * side
			p.global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.2
			if _env("alt") != "":
				p.global_position.y += float(_env("alt"))
				p.set_physics_process(false)
			p.look_at(Vector3(b.global_position.x, p.global_position.y, b.global_position.z))
			p.head.rotation.x = float(_env("pitch")) if _env("pitch") != "" else 0.05
	if scenario == "raid":  # a night war party: SHOT_DIST m off (default 35), SHOT_FACTION, SHOT_SIZE; use --shot-hour
		session.world.wildlife.enabled = false
		var r := session.world.raids
		r.enabled = false
		var f := StringName(_env("faction")) if _env("faction") != "" else &"varkai"
		var party := r.start(f, int(_env("size")) if _env("size") != "" else 4)
		var dist := float(_env("dist")) if _env("dist") != "" else 35.0
		var ahead := -p.global_transform.basis.z
		for i in party.size():
			var side := ahead.cross(Vector3.UP) * (float(i) - (party.size() - 1) * 0.5) * 3.5
			var at := p.global_position + ahead * (dist + (i % 2) * 4.0) + side
			party[i].global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.1
		print("RAID ", f, " ", party.size(), " phase ", r.phase, " at ", party.map(func(n: HumanNPC) -> Vector3: return n.global_position - p.global_position))
	if scenario == "duel":  # one armed raider fights the player, who keeps facing him and swings an axe every SHOT_EVERY frames
		session.world.wildlife.enabled = false
		var r2 := session.world.raids
		r2.enabled = false
		var party2 := r2.start(StringName(_env("faction")) if _env("faction") != "" else &"varkai", 1)
		var ahead2 := -p.global_transform.basis.z
		var at2 := p.global_position + ahead2 * (float(_env("dist")) if _env("dist") != "" else 4.0)
		_duel = party2[0]
		_duel.global_position = session.world.ground_point(at2.x, at2.z) + Vector3.UP * 0.1
		_duel.spears = 0
		_duel._engage(p)
		p.inventory.add_item(StringName(_env("weapon")) if _env("weapon") != "" else &"stone_axe")
		p.inventory.equip_slot(p.inventory.first_slot_of(StringName(_env("weapon")) if _env("weapon") != "" else &"stone_axe"))
	if scenario == "beast":  # SHOT_SPECIES (wolf) charges the player from SHOT_DIST m; SHOT_SIDECAM=1 films from the side
		session.world.wildlife.enabled = false
		session.world.raids.enabled = false
		var away := p.global_position + Vector3(float(_env("ox")) if _env("ox") != "" else 90.0, 0, float(_env("oz")) if _env("oz") != "" else 40.0)
		p.teleport_to(session.world.ground_point(away.x, away.z) + Vector3.UP * 0.3)
		var ahead3 := -p.global_transform.basis.z
		var dist3 := float(_env("dist")) if _env("dist") != "" else 8.0
		var at3 := p.global_position + ahead3 * dist3
		for k in 16:  # on dry, fairly level ground (not in the river beside the camp)
			var cand := p.global_position + ahead3.rotated(Vector3.UP, TAU * k / 16.0) * dist3
			var mid3 := (cand + p.global_position) * 0.5
			if session.world.height_at(cand.x, cand.z) > ForestWorld.WATER_LEVEL + 0.6 \
					and session.world.height_at(mid3.x, mid3.z) > ForestWorld.WATER_LEVEL + 0.6 \
					and absf(session.world.height_at(cand.x, cand.z) - p.global_position.y) < 2.0:
				at3 = cand
				break
		_beast = session.world.wildlife.spawn(StringName(_env("species")) if _env("species") != "" else &"wolf",
			session.world.ground_point(at3.x, at3.z) + Vector3.UP * 0.2)
		if _env("calm") == "":  # SHOT_CALM=1: left to notice the player on its own
			_beast.threat = p
			_beast.awareness = 1.0
			_beast.last_known = p.global_position
			_beast._set_state(Animal.State.CHASE)
		p.inventory.add_item(StringName(_env("weapon")) if _env("weapon") != "" else &"stone_axe")
		p.inventory.equip_slot(p.inventory.first_slot_of(StringName(_env("weapon")) if _env("weapon") != "" else &"stone_axe"))
		if _env("sidecam") != "":
			_side_cam = Camera3D.new()
			_side_cam.fov = 50.0
			session.add_child(_side_cam)
	if scenario == "arrows":  # arrows shot from the right into a deer standing 4.5 m ahead, and into the ground
		session.world.wildlife.enabled = false
		var fwd := -p.global_transform.basis.z
		var at := p.global_position + fwd * 4.5
		var deer: Animal = session.world.wildlife.spawn(&"deer", session.world.ground_point(at.x, at.z) + Vector3.UP * 0.2)
		deer.rotation.y = p.rotation.y + PI * 0.5
		deer.set_physics_process(false)
		p.head.rotation.x = -0.18
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			var c := deer.global_position + Vector3.UP * 1.0
			var side := p.global_transform.basis.x
			for k in 5:
				var a := ThrownSpear.new()
				session.world.pickups_root.add_child(a)
				a.drag = Player.ARROW_DRAG
				a.stick_speed = 11.0
				var tgt := c + side * (k - 2) * 0.22 + Vector3.UP * (0.1 if k % 2 else -0.15)
				if k == 4:
					tgt = session.world.ground_point(c.x, c.z) + side * 1.2 + fwd * -1.0
				var from := tgt + side * 8.0 + fwd * 1.5 + Vector3.UP * 0.8
				a.launch(ItemStack.new(&"arrow", 1), from, (tgt - from).normalized() * 42.0, p))
	if scenario == "bare":  # empty hands (SHOT_FIST=1: the right one clenched, as for a punch)
		session.world.wildlife.enabled = false
		if _env("bare") != "":  # SHOT_BARE=rx,ry,rz,lx,ly,lz: try the empty hands' turn (HandModels.BARE_*_ROT)
			var v := _env("bare").split_floats(",")
			HandModels.BARE_R_ROT = Vector3(v[0], v[1], v[2])
			HandModels.BARE_L_ROT = Vector3(v[3], v[4], v[5])
			var old: Node = p._hand_models.get(&"")
			if old:
				old.queue_free()
			p._hand_models.erase(&"")
			p._prepare_hand_model(&"")
		p.inventory.unequip()
		p._hand_item_id = &"-"
		p._refresh_hand()
		if _env("fist") != "":
			get_tree().create_timer(0.5).timeout.connect(func() -> void: p._set_blocking(true); p._clench(true))
	if scenario == "logs":  # SHOT_LOGS=1|2 on the shoulder (default 2); SHOT_LOGPOSE=x,y,z,pitch,yaw,roll,scale tries the
		# load's place (LogCarry.LOG_AT, LOG_TURN, LOG_SCALE); SHOT_LOGHAND=x,y,z,hx,hy,hz,fx,fy,fz,curl the hand in the
		# log's frame; SHOT_LOG2=x,y,z the second log; SHOT_LOGDROP=frame lets one go then
		session.world.wildlife.enabled = false
		var carry := preload("res://player/log_carry.gd")
		if _env("logpose") != "":
			var v := _env("logpose").split_floats(",")
			carry.LOG_AT = Vector3(v[0], v[1], v[2])
			carry.LOG_TURN = Vector3(v[3], v[4], v[5])
			carry.LOG_SCALE = v[6]
		if _env("loghand") != "":
			var h := _env("loghand").split_floats(",")
			carry.HAND_AT = Vector3(h[0], h[1], h[2])
			carry.HAND_HANDLE = Vector3(h[3], h[4], h[5])
			carry.HAND_FOREARM = Vector3(h[6], h[7], h[8])
			carry.HAND_CURL = h[9]
		if _env("log2") != "":
			var s2 := _env("log2").split_floats(",")
			carry.SECOND = Vector3(s2[0], s2[1], s2[2])
		if _env("handpose") != "":
			carry.HAND_POSE = StringName(_env("handpose"))
		if _env("turn") != "":  # SHOT_TURN=deg, SHOT_PITCH=rad: where he looks
			p.rotation.y += deg_to_rad(float(_env("turn")))
		if _env("pitch") != "":
			p.head.rotation.x = float(_env("pitch"))
		p.inventory.unequip()
		p.carried_logs = clampi(int(_env("logs")) if _env("logs") != "" else 2, 1, Player.MAX_LOGS)
		p._show_logs(false)
	if scenario in ["spear", "club", "bow", "axe", "knife", "torch"]:
		session.world.wildlife.enabled = false
		var weapon := StringName({"axe": "stone_axe", "knife": "flint_knife"}.get(scenario, scenario))
		if _env("noitem") != "":  # SHOT_NOITEM=1: the held item's own meshes hidden, only the hand round it
			get_tree().create_timer(0.5).timeout.connect(func() -> void:
				var m := (p._hand_visual as Node3D).get_node_or_null("Model")
				for c in m.get_children():
					if c.name != "Hand" and c is Node3D:
						(c as Node3D).visible = false
				for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", false, false):
					mi.visible = false
				if m is MeshInstance3D:
					(m as MeshInstance3D).visible = false)
		# SHOT_GRIP=px,py,pz,hx,hy,hz,fx,fy,fz,roll[,bend,gpx,gpy,gpz,left,left_off]: try a hold on the item's
		# ViewmodelProfile without editing its file. After the wrist bend, optional grip point on the model and,
		# when left is 1, the second hand at left_off along the haft.
		if _env("grip") != "":
			var g := _env("grip").split_floats(",")
			var prof := HandModels.profile(weapon)
			prof.grip_position = Vector3(g[0], g[1], g[2])
			prof.handle_direction = Vector3(g[3], g[4], g[5])
			prof.forearm_direction = Vector3(g[6], g[7], g[8])
			prof.handle_roll = g[9]
			if g.size() > 10:
				prof.wrist_bend = g[10]
			if g.size() > 13:
				prof.grip_point = Vector3(g[11], g[12], g[13])
			if g.size() > 14 and g[14] > 0.5:
				prof.left_hand = true
				if g.size() > 15:
					prof.left_grip_offset = g[15]
			var old: Node = p._hand_models.get(weapon)
			if old:
				old.queue_free()
			p._hand_models.erase(weapon)
			p._prepare_hand_model(weapon)
		p.inventory.add_item(weapon)
		p.inventory.equip_slot(p.inventory.first_slot_of(weapon))
		if weapon == &"bow":
			p.inventory.add_item(&"arrow", 10)
			if _env("rest") == "":  # SHOT_REST=1: the bow at rest instead of mid-draw
				p._begin_draw.call_deferred()  # caught mid-draw, arrow nocked
		if _env("bow") != "":  # SHOT_BOW=gx,gy,gz,cant: tune the carried bow (HandModels.BOW_GRIP, BOW_CANT)
			var b := _env("bow").split_floats(",")
			HandModels.BOW_GRIP = Vector3(b[0], b[1], b[2])
			HandModels.BOW_CANT = b[3]
		if _env("block") != "":  # SHOT_BLOCK=1 (or rx,ry,rz,px,py,pz,twist to try a guard pose): RMB guard
			var v := _env("block").split_floats(",")
			if v.size() >= 7:
				Player.BLOCK_POSE = [Vector3(v[0], v[1], v[2]), Vector3(v[3], v[4], v[5]), v[6]]
			get_tree().create_timer(1.0).timeout.connect(func() -> void: p._set_blocking(true))
		if _env("aim") != "":  # SHOT_AIM=1: the aiming pose (spear over the shoulder)
			p.set_deferred("aiming", true)


func _apply_bench() -> void:
	var root := get_parent()
	var env: Environment = null
	for we: WorldEnvironment in root.find_children("*", "WorldEnvironment", true, false):
		env = we.environment
	for f in bench_off:
		match f:
			"grass", "veg":
				for v in root.find_children("Vegetation", "", true, false):
					for c in v.get_children():
						if c is MultiMeshInstance3D and (f == "veg" or (c as MultiMeshInstance3D).visibility_range_end < 50.0):
							c.visible = false
			"meadow":
				for v in root.find_children("MeadowGrass", "", true, false):
					v.visible = false
			"fx":
				for v in root.find_children("AtmosphereFX", "", true, false):
					v.visible = false
			"far":
				for v in root.find_children("FarForest", "", true, false):
					v.visible = false
			"backdrop":
				for v in root.find_children("Backdrop", "", true, false):
					v.visible = false
			"volfog": env.volumetric_fog_enabled = false
			"ssil": env.ssil_enabled = false
			"sdfgi": env.sdfgi_enabled = false
			"ssao": env.ssao_enabled = false
			"shadows":
				for l: DirectionalLight3D in root.find_children("*", "DirectionalLight3D", true, false):
					l.shadow_enabled = false
			"msaa": get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			"fsr2":
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
				get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
				get_viewport().scaling_3d_scale = 0.67
			"fsr2_60":
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
				get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
				get_viewport().scaling_3d_scale = 0.6
			"shadow2k":
				RenderingServer.directional_shadow_atlas_set_size(2048, true)
			"shadow60":
				for l: DirectionalLight3D in root.find_children("*", "DirectionalLight3D", true, false):
					l.directional_shadow_max_distance = 60.0
			"novsync":
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
				Engine.max_fps = 0
			"taa":
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
				get_viewport().use_taa = true
			"smaa":
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
				get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
			"fxaa":
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
				get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			"metalfx":
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
				get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
				get_viewport().scaling_3d_scale = 0.67
			"trees":
				for n: Node in root.get_tree().get_nodes_in_group("resource_node"):
					if String(n.get("kind")).begins_with("tree"):
						(n as Node3D).visible = false


## SHOT_TOUR="name:x,z,yaw,hour;name2:..." (x="save" keeps the loaded position): one launch, many views. At each stop
## the region streams in for SETTLE frames, then frame time is sampled; a png and one TOUR line per stop.
const TOUR_SETTLE := 300
const TOUR_SAMPLE := 150
var _tour: Array = []
var _tour_i := -1
var _tour_n := 0
var _tour_dt: Array[float] = []
var _tour_gpu: Array[float] = []
var _tour_cpu: Array[float] = []
var _tour_home := Vector3.ZERO
var _tour_home_yaw := 0.0
var _tour_settle := TOUR_SETTLE
var _tour_weather := ""  # a stop's own weather (|rain, |storm, |cloudy, |fog), else SHOT_WEATHER
var _tour_restore: Array[Callable] = []
## "walk,x0,z0,x1,z1[,hour]": after settling at (x0,z0), the player is carried to (x1,z1) at WALK_SPEED (a run),
## facing the way, while every frame is sampled: what streaming costs when the world loads ahead of you.
const WALK_SPEED := 7.0
var _tour_walk: Array = []   # [from: Vector2, to: Vector2] for a walking stop, else empty
var _tour_walked := 0.0
## A walking stop through a cave ("caveroute,i0,i1"): the main way's points, walked at a walker's pace on its floor.
const CAVE_WALK_SPEED := 2.2
var _tour_path: Array[Vector3] = []
var _tour_path_d := 0.0


## Hides one kind of thing (or switches one effect off) for a stop, and remembers how to put it back. Measures what
## each costs at the same view: meadow, veg, rn, trees, far, terrain, water, shadows, ssao, volfog, glow, fog, npcs, animals.
func _tour_off(what: String) -> void:
	var session := get_parent() as GameSession
	var hide := func(nodes: Array) -> void:
		for n in nodes:
			if n is Node3D and (n as Node3D).visible:
				(n as Node3D).visible = false
				_tour_restore.append(func() -> void:
					if is_instance_valid(n):
						(n as Node3D).visible = true)
	var env: Environment = session.world.day_night.environment
	match what:
		"rain", "storm", "cloudy", "fog":
			_tour_weather = what
			_tour_restore.append(func() -> void:
				_tour_weather = ""
				session.world.weather.ground_wet = 0.0)
		"meadow": hide.call(session.find_children("MeadowGrass", "", true, false))
		"veg": hide.call(session.find_children("Vegetation", "", true, false))
		"rn": hide.call(get_tree().get_nodes_in_group("resource_node").filter(func(n: Node) -> bool: return not n is TreeNode))
		"trees": hide.call(get_tree().get_nodes_in_group("resource_node").filter(func(n: Node) -> bool: return n is TreeNode))
		"far": hide.call(session.find_children("FarForest", "", true, false))
		"tnear", "tlod", "tshadow":  # one layer of every tree: detailed crowns / LOD crowns / shadow casters
			var field: String = {"tnear": "_tree", "tlod": "_tree_lod", "tshadow": "_tree_shadow"}[what]
			hide.call(get_tree().get_nodes_in_group("resource_node").filter(func(n: Node) -> bool: return n is TreeNode) 				.map(func(n: Node) -> Variant: return n.get(field)).filter(func(n: Variant) -> bool: return n is Node3D))
		"terrain": hide.call(session.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is TerrainLod))
		"npcs": hide.call(get_tree().get_nodes_in_group("npc"))
		"structures": hide.call(get_tree().get_nodes_in_group("structure"))
		"fsr2":  # the temporal upscaler instead of the default (FSR 1.0 + TAA)
			var vp3 := get_viewport()
			var olds3 := [vp3.scaling_3d_mode, vp3.use_taa]
			vp3.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			vp3.use_taa = false
			_tour_restore.append(func() -> void:
				vp3.scaling_3d_mode = olds3[0]
				vp3.use_taa = olds3[1])
		"smaa":  # SMAA instead of TAA (no motion vectors)
			var vp4 := get_viewport()
			var olds4 := [vp4.use_taa, vp4.screen_space_aa]
			vp4.use_taa = false
			vp4.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
			_tour_restore.append(func() -> void:
				vp4.use_taa = olds4[0]
				vp4.screen_space_aa = olds4[1])
		"high", "ultra", "low":  # another preset for this stop (not persisted: the player's settings file is untouched)
			var old_q: Variant = Settings.get_value("video", "quality")
			Settings.set_value("video", "quality", {"low": 0, "high": 2, "ultra": 3}[what], false)
			_tour_restore.append(func() -> void: Settings.set_value("video", "quality", old_q, false))
		"dynres":  # what the player gets: dynamic resolution on
			var dr := DynamicResolution.new()
			session.add_child(dr)
			_tour_restore.append(func() -> void:
				dr.queue_free())
		"nofsr":  # plain bilinear upscale instead of FSR2: what the upscaler itself costs
			var vp2 := get_viewport()
			var old_m := vp2.scaling_3d_mode
			vp2.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			_tour_restore.append(func() -> void: vp2.scaling_3d_mode = old_m)
		"half":  # half the pixels: shows how much of the frame is fill-rate
			var vp := get_viewport()
			var old_s := vp.scaling_3d_scale
			vp.scaling_3d_scale = old_s * 0.7071
			_tour_restore.append(func() -> void: vp.scaling_3d_scale = old_s)
		"sky":  # a flat colour background, ambient from a colour: the sky shader and its radiance out of the frame
			var old_bg := env.background_mode
			var old_amb := env.ambient_light_source
			var old_ref := env.reflected_light_source
			env.background_mode = Environment.BG_COLOR
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
			_tour_restore.append(func() -> void:
				env.background_mode = old_bg
				env.ambient_light_source = old_amb
				env.reflected_light_source = old_ref)
		"post":
			var olds := [env.glow_enabled, env.fog_enabled, env.ssao_enabled, env.adjustment_enabled]
			env.glow_enabled = false
			env.fog_enabled = false
			env.ssao_enabled = false
			env.adjustment_enabled = false
			_tour_restore.append(func() -> void:
				env.glow_enabled = olds[0]
				env.fog_enabled = olds[1]
				env.ssao_enabled = olds[2]
				env.adjustment_enabled = olds[3])
		"pickups": hide.call(get_tree().get_nodes_in_group("pickup"))
		"fires": hide.call(session.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is FireFX))
		"lights":
			for l: Light3D in session.find_children("*", "Light3D", true, false):
				if l is DirectionalLight3D or not l.visible:
					continue
				l.visible = false
				_tour_restore.append(func() -> void:
					if is_instance_valid(l):
						l.visible = true)
		"animals": hide.call(get_tree().get_nodes_in_group("animal"))
		"shadows":
			var sun := session.world.day_night.sun
			sun.shadow_enabled = false
			_tour_restore.append(func() -> void: sun.shadow_enabled = true)
		_:
			var prop: String = {"ssao": "ssao_enabled", "volfog": "volumetric_fog_enabled", "glow": "glow_enabled",
				"fog": "fog_enabled", "ssil": "ssil_enabled", "sdfgi": "sdfgi_enabled", "ssr": "ssr_enabled"}.get(what, "")
			if prop != "":
				var old: Variant = env.get(prop)
				env.set(prop, what in ["ssil", "sdfgi", "ssr"])  # these three are measured by switching them on
				_tour_restore.append(func() -> void: env.set(prop, old))


func _tour_step(delta: float) -> void:
	var session := get_parent() as GameSession
	if _tour_i < 0:
		for stop: String in _env("tour").split(";", false):
			var nv := stop.split(":")
			var where_off := nv[1].split("|")
			_tour.append([nv[0], where_off[0].split(","), where_off[1].split("+", false) if where_off.size() > 1 else PackedStringArray()])
		_tour_home = session.player.global_position
		_tour_home_yaw = session.player.rotation.y
		if _env("weather") != "":
			session.world.weather.set_state(StringName(_env("weather")), true)
		_tour_i = 0
		_tour_go(session)
		return
	_tour_n += 1
	# the camera must not die mid-tour (a loaded save may be bleeding, the wildlife may bite)
	var st := session.player.stats
	st.health = st.max_health()
	for c: StringName in [&"bleeding", &"illness", &"poison"]:
		st.remove_condition(c)
	var want_w := _tour_weather if _tour_weather != "" else _env("weather")
	if want_w != "" and session.world.weather.state != StringName(want_w):
		session.world.weather.set_state(StringName(want_w), true)
	if _tour_weather in ["rain", "storm"]:
		session.world.weather.ground_wet = 1.0  # as after an hour of rain
	var v := get_viewport().get_viewport_rid()
	if _tour_n == _tour_settle / 2 and (_tour[_tour_i][1] as PackedStringArray)[0] == "tree":
		var a: PackedStringArray = _tour[_tour_i][1]
		var best: TreeNode = null
		for n: Node in get_tree().get_nodes_in_group("resource_node"):
			if n is TreeNode and String((n as TreeNode).species) == a[1] and (best == null 					or (n as Node3D).global_position.distance_to(session.player.global_position) 					< best.global_position.distance_to(session.player.global_position)):
				best = n
		if best:
			var at := best.global_position + Vector3(0.6, 0.0, 0.8).normalized() * float(a[4])
			session.player.global_position = session.world.ground_point(at.x, at.z) + Vector3.UP * 0.3
			var to := best.global_position - session.player.global_position
			session.player.rotation = Vector3(0.0, atan2(-to.x, -to.z), 0.0)
			session.player.head.rotation.x = 0.28
	if _tour_n == _tour_settle + 1:
		PerfMonitor.run_max.clear()  # only what happens while sampled
	if _tour_n > _tour_settle:
		_tour_dt.append(delta)
		_tour_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(v))
		_tour_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(v) + RenderingServer.get_frame_setup_time_cpu())
	if not _tour_path.is_empty() and _tour_n > _tour_settle:
		_tour_path_d += CAVE_WALK_SPEED * delta
		var left := _tour_path_d
		var k := 0
		while k < _tour_path.size() - 1 and left > _tour_path[k].distance_to(_tour_path[k + 1]):
			left -= _tour_path[k].distance_to(_tour_path[k + 1])
			k += 1
		if k < _tour_path.size() - 1:
			var a3 := _tour_path[k]
			var b3 := _tour_path[k + 1]
			var at3 := a3.move_toward(b3, left)
			session.player.global_position = at3 + Vector3.UP * 0.35
			session.player.velocity = Vector3.ZERO
			var fl := Vector3(b3.x - a3.x, 0.0, b3.z - a3.z)
			if fl.length() > 0.01:
				session.player.rotation = Vector3(0.0, atan2(-fl.x, -fl.z), 0.0)
			return
	elif not _tour_walk.is_empty() and _tour_n > _tour_settle:
		var from: Vector2 = _tour_walk[0]
		var to: Vector2 = _tour_walk[1]
		_tour_walked = minf(_tour_walked + WALK_SPEED * delta, from.distance_to(to))
		var at := from + (to - from).normalized() * _tour_walked
		session.player.global_position = session.world.ground_point(at.x, at.y) + Vector3.UP * 0.3
		session.player.velocity = Vector3.ZERO
		if _tour_walked < from.distance_to(to):
			return
	elif _tour_n < _tour_settle + TOUR_SAMPLE:
		return
	var name: String = _tour[_tour_i][0]
	get_viewport().get_texture().get_image().save_png(out_path.get_basename() + "_" + name + ".png")
	var sorted := _tour_dt.duplicate()
	sorted.sort()
	var mean := 0.0
	for d: float in _tour_dt:
		mean += d
	mean /= float(_tour_dt.size())
	var p95: float = sorted[int(sorted.size() * 0.95)]
	print("TOUR %-10s fps=%5.1f frame_ms=%5.1f p95_ms=%5.1f gpu_ms=%5.1f cpu_ms=%5.1f draws=%d prims=%d objects=%d" % [name,
		1.0 / mean, mean * 1000.0, p95 * 1000.0, _avg(_tour_gpu), _avg(_tour_cpu),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)])
	# the hitch view: median, P99, 1 % low (mean fps of the slowest 1 % of frames), frames over 33.3 ms, the worst
	# frame, and the longest single vegetation build step with its name
	var n := sorted.size()
	var low_n := maxi(1, int(n * 0.01))
	var low_sum := 0.0
	var over := 0
	for k in n:
		if k >= n - low_n:
			low_sum += float(sorted[k])
		if float(sorted[k]) > 0.0334:
			over += 1
	var vs: Array = PerfMonitor.run_max.get(&"veg_step", [0, ""])
	print("TOURX %-10s frames=%d median_ms=%5.1f p99_ms=%5.1f low1_fps=%5.1f over33=%d max_ms=%5.1f veg_step_max_ms=%5.1f(%s) ram_mb=%.0f vram_mb=%.0f nodes=%d" % [
		name, n, float(sorted[n / 2]) * 1000.0, float(sorted[mini(int(n * 0.99), n - 1)]) * 1000.0,
		float(low_n) / maxf(low_sum, 0.0001), over, float(sorted[n - 1]) * 1000.0, float(vs[0]) / 1000.0, vs[1],
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	_tour_i += 1
	if _tour_i >= _tour.size():
		get_tree().quit()
		return
	_tour_go(session)


## A lit torch in the hand for a stop deep in the dark, or empty hands.
func _cave_torch(p: Player, on: bool) -> void:
	if on:
		if p.inventory.count_of(&"torch") == 0 and (p.inventory.hand == null or p.inventory.hand.id != &"torch"):
			p.give_item(&"torch", 1)
		p.equip_id(&"torch")
	elif p.inventory.hand and p.inventory.hand.id == &"torch":
		p.equip_id(&"")


static func _avg(a: Array[float]) -> float:
	var s := 0.0
	for x in a:
		s += x
	return s / maxf(float(a.size()), 1.0)


func _tour_go(session: GameSession) -> void:
	_tour_n = 0
	_tour_dt.clear()
	_tour_gpu.clear()
	_tour_cpu.clear()
	for r in _tour_restore:
		r.call()
	_tour_restore.clear()
	for what: String in _tour[_tour_i][2]:
		_tour_off(what)
	var a: PackedStringArray = _tour[_tour_i][1]
	var p := session.player
	_tour_settle = TOUR_SETTLE
	_tour_walk = []
	_tour_walked = 0.0
	_tour_path.clear()
	_tour_path_d = 0.0
	PerfMonitor.run_max.clear()
	var cs := session.world.cave_system
	if a[0] == "caveroute" and cs and not cs.caves.is_empty():  # "caveroute,i0,i1[,hour[,torch[,cave id]]]": walk the main way
		var walk_cave: UndergroundCave = cs.caves[0]
		for c in cs.caves:
			if String(c.def.id) == (a[5] if a.size() > 5 else "three_fires"):
				walk_cave = c
		var route: Array = walk_cave.meta.route
		for k in range(int(a[1]), mini(int(a[2]) + 1, route.size())):
			_tour_path.append(Vector3(float(route[k][0]), float(route[k][1]), float(route[k][2])))
		p.global_position = _tour_path[0] + Vector3.UP * 0.35
		p.head.rotation.x = -0.05
		_tour_settle = 60
		_cave_torch(p, a.size() > 4 and a[4] == "torch")
		if a.size() > 3:
			session.world.day_night.time_hours = float(a[3])
		return
	if a[0] == "cave" and cs:  # "cave,x,y,z,tx,ty,tz[,hour[,torch]]": stand on the cave floor there, looking at t
		for c in cs.caves:
			c.load_now()
		var at := Vector3(float(a[1]), float(a[2]), float(a[3]))
		var f := cs.floor_at(at + Vector3.UP * 0.6)
		if not is_nan(f):
			at.y = f
		p.global_position = at + Vector3.UP * 0.05
		p.velocity = Vector3.ZERO
		var look := Vector3(float(a[4]), float(a[5]), float(a[6])) - (at + Vector3.UP * 1.6)
		p.rotation = Vector3(0.0, atan2(-look.x, -look.z), 0.0)
		p.head.rotation.x = clampf(atan2(look.y, Vector2(look.x, look.z).length()), -1.2, 1.2)
		if a.size() > 7:
			session.world.day_night.time_hours = float(a[7])
		_cave_torch(p, a.size() > 8 and a[8] == "torch")
		return
	p.set_physics_process(true)
	if a[0] == "dive":  # "dive,z,depth,yaw,hour[,pitch[,dx]]": the eye depth m under the main river (negative: over it), held there
		var rz := float(a[1])
		var rx := session.world.river_x(rz) + (float(a[6]) if a.size() > 6 else 0.0)
		p.global_position = Vector3(rx, ForestWorld.WATER_LEVEL + 0.025 - float(a[2]) - Player.EYE_STAND, rz)
		p.velocity = Vector3.ZERO
		p.rotation = Vector3(0.0, deg_to_rad(float(a[3])), 0.0)
		p.head.rotation.x = float(a[5]) if a.size() > 5 else 0.0
		session.world.day_night.time_hours = float(a[4])
		p.set_physics_process(false)
		print("DIVE bed=", session.world.height_at(rx, rz))
		return
	if a[0] == "walk":
		var from := Vector2(float(a[1]), float(a[2]))
		var to := Vector2(float(a[3]), float(a[4]))
		_tour_walk = [from, to]
		p.global_position = session.world.ground_point(from.x, from.y) + Vector3.UP * 0.3
		var dir := (to - from).normalized()
		p.rotation = Vector3(0.0, atan2(-dir.x, -dir.y), 0.0)
		p.head.rotation.x = -0.05
		if a.size() > 5:
			session.world.day_night.time_hours = float(a[5])
		return
	if a[0] == "same":
		_tour_settle = 240 if "dynres" in _tour[_tour_i][2] else 45  # let the resolution settle
		return
	if a[0] == "tree":  # "tree,species,x,z,dist[,hour]": near (x,z), then (halfway through settling) dist m from the
		# nearest standing tree of that species, looking at its crown
		p.global_position = session.world.ground_point(float(a[2]), float(a[3])) + Vector3.UP * 0.3
		if a.size() > 5:
			session.world.day_night.time_hours = float(a[5])
		return
	if a[0] == "river":  # the west bank of the main river, looking upstream (as the river scenario)
		var w := session.world
		var z := float(a[1])
		p.global_position = w.ground_point(w.river_x(z) - 30.0, z) + Vector3.UP * 0.3
		var ahead := Vector2(w.river_x(z - 120.0) - 4.0, z - 120.0)
		p.look_at(Vector3(ahead.x, p.global_position.y, ahead.y))
		p.rotation = Vector3(0, p.rotation.y, 0)
	elif a[0] == "save":
		p.global_position = _tour_home
		p.rotation.y = _tour_home_yaw
	else:
		p.global_position = session.world.ground_point(float(a[0]), float(a[1])) + Vector3.UP * 0.3
		p.rotation.y = deg_to_rad(float(a[2]))
	if a.size() > 4:
		p.head.rotation.x = float(a[4])
	else:
		p.head.rotation.x = -0.05
	if a.size() > 3:
		session.world.day_night.time_hours = float(a[3])


func _process(delta: float) -> void:
	_n += 1
	if _env("tour") != "" and _n > 3:
		if _n == 4:
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
		_tour_step(delta)
		return
	if _n == 5 and _env("hide") != "":
		var w: Node = get_parent().get("world")
		for nm in _env("hide").split(","):
			var c := w.get_node_or_null(nm)
			if c and c is Node3D:
				(c as Node3D).visible = false
	if _n == 6 and _env("list") != "":
		var w: Node = get_parent().get("world")
		for c in w.get_children():
			print("CHILD ", c.name, " ", c.get_class(), " ", c.find_children("*", "", true, false).size())
	if _n == 3:
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if _n == 5 and not bench_off.is_empty():
		_apply_bench()
	if _n == 40 and _env("editor") != "":  # SHOT_EDITOR=1: the Viewmodel Editor open, a blow previewed
		var ed := get_node_or_null("/root/ViewmodelEditor")
		if ed:
			ed._toggle()
			ed._preview("strike")
	if _n > frames - 120:
		_fps_samples.append(1.0 / maxf(delta, 0.0001))
	var session := get_parent() as GameSession
	if scenario == "logs" and session and _env("logdrop") != "" and _n == int(_env("logdrop")):
		var dropped := session.player.drop_log()
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if is_instance_valid(dropped):
				print("LOG DROPPED at ", dropped.global_position, " from player ", session.player.global_position))
	if session and _n == 20:
		match scenario:
			"inventory": session.open_inventory(0)
			"journal":
				session.world.add_journal("JOURNAL_FIRE")
				session.world.add_journal("JOURNAL_WATER")
				session.world.add_journal("JOURNAL_HUNT")
				session.open_inventory(1)
			"skills": session.open_inventory(2)
			"craft":
				var st := session.player.stats
				st.health = 54.0
				st.stamina = 41.0
				st.hunger = 28.0
				st.thirst = 46.0
				st.rest = 24.0
				st.body_temp = 35.6
				session.open_craft()
				session.craft_screen._group = &"food"
				session.craft_screen._selected = ItemDB.get_recipe(&"stew")
				session.craft_screen._dirty = true
			"buildmenu":
				var bs := session.player.stats
				bs.health = 70.0
				bs.stamina = 33.0
				bs.hunger = 18.0
				bs.thirst = 62.0
				bs.rest = 16.0
				bs.add_condition(&"bleeding")
				session.open_build_menu()
			"map":
				var here := session.player.global_position
				session.world.waypoint = session.world.ground_point(here.x + 120.0, here.z - 80.0)
				session.open_map()
			"pause": session.open_pause()
			"settings":
				session.open_pause()
				session.pause_menu._show_settings()
			"saves":
				session.open_pause()
				session.pause_menu._show_slots("save")
			"death": session.death_screen.show_death(&"injury")
			"storage":
				var bag := session.player.inventory
				bag.add_item(&"stone_axe", 1)
				bag.add_item(&"stick", 8)
				bag.add_item(&"fiber", 5)
				bag.add_item(&"meat_raw", 2)
				var chest: BuildingPiece = session.world.spawn_structure(&"piece",
					Transform3D(Basis(), session.player.global_position), {"piece": "storage", "built": true})
				chest.storage.add_item(&"berries", 6)
				chest.storage.add_item(&"stone", 4)
				session.open_storage(chest)
	if scenario == "blood" and _n == 24:
		_lay_blood(get_parent() as GameSession)
	if scenario == "blood" and _n == frames - 6:
		_hit_spray(get_parent() as GameSession)
	if _gore_pending and _n == 30:
		_gore_pending = false
		var gs := get_parent() as GameSession
		var axe := ItemDB.get_item(&"stone_axe")
		var a: HumanNPC = gs.world.camps.npcs["npc_base_kharum_0"]
		var b: HumanNPC = gs.world.camps.npcs["npc_base_kharum_1"]
		for id: String in gs.world.camps.npcs.keys():
			(gs.world.camps.npcs[id] as HumanNPC).set_physics_process(false)
		var pl := gs.player
		var fwd := -pl.global_transform.basis.z
		var right := pl.global_transform.basis.x
		for k in 2:
			var n: HumanNPC = [a, b][k]
			var pos := pl.global_position + fwd * 2.2 + right * (-0.7 if k == 0 else 0.7)
			n.global_position = gs.world.ground_point(pos.x, pos.z)
			n.rotation.y = pl.rotation.y + PI + (0.5 if k == 0 else -0.4)  # face the camera
			n._play("idle")
		await get_tree().process_frame
		await get_tree().process_frame
		var sk := a._skel
		var arm := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_r")).origin
		a.take_damage(40.0, null, arm, axe)
		a.take_damage(40.0, null, arm, axe)
		var sk2 := b._skel
		var head := sk2.global_transform * sk2.get_bone_global_pose(sk2.find_bone("head")).origin + Vector3.UP * 0.08
		b.take_damage(40.0, null, head, axe)
	if scenario == "beast" and is_instance_valid(_beast) and session:
		var pl4 := session.player
		pl4.stats.health = SurvivalStats.MAX
		pl4.stats.stamina = 100.0
		var to4 := _beast.global_position - pl4.global_position
		pl4.rotation.y = lerp_angle(pl4.rotation.y, atan2(-to4.x, -to4.z), 0.25)
		var flat4 := Vector2(to4.x, to4.z).length()
		var aim_y := float(_beast.def.get("height", 1.0)) * 0.6 - 1.55 + (_beast.global_position.y - pl4.global_position.y)
		pl4.head.rotation.x = lerpf(pl4.head.rotation.x, atan2(aim_y, maxf(flat4, 0.3)), 0.3)
		if _env("kill") != "" and _n == int(_env("kill")) and not _beast.is_dead():  # SHOT_KILL=frame: a killing blow
			var at4 := _beast.global_position + Vector3.UP * float(_beast.def.get("height", 1.0)) * 0.6
			_beast.take_damage(10000.0, pl4, at4, ItemDB.get_item(&"stone_axe"), true)
			_beast.hit_impulse(HitPhysics.melee_impulse(ItemDB.get_item(&"stone_axe"), true), to4.normalized())
		var every4 := int(_env("every")) if _env("every") != "" else 0
		if every4 > 0 and _n > 60 and _n % every4 == 0 and not _beast.is_dead() and to4.length() < 2.4:
			pl4.swing(_env("heavy") != "")
		if _side_cam:
			var mid := (pl4.global_position + _beast.global_position) * 0.5
			var flat := Vector3(to4.x, 0, to4.z).normalized()
			var want := mid + flat.cross(Vector3.UP) * 5.5
			want.y = maxf(session.world.height_at(want.x, want.z), mid.y) + 1.5
			_side_cam.global_position = want if _n < 5 else _side_cam.global_position.lerp(want, 0.05)
			_side_cam.look_at(mid + Vector3.UP * 0.6)
			_side_cam.make_current()
		if _n % 5 == 0:
			var pz := _beast._posture
			if pz:
				print("POSE f", _n, " menace=", snappedf(pz._menace, 0.01), " snarl=", snappedf(pz._snarl, 0.01), " watch=", snappedf(pz._watch, 0.01), " bend=", snappedf(pz._bend.length(), 0.01), " chain=", pz._chain.size())
			print("BEAST f", _n, " d=", snappedf(to4.length(), 0.01), " st=", Animal.State.keys()[_beast.state], " anim=", _beast._cur_anim,
				" wind=", snappedf(_beast._windup, 0.01), " atk=", _beast._attack.get("clip", ""), " spd=", snappedf(_beast._speed, 0.01),
				" hp=", snappedf(_beast.health, 0.1), " stag=", snappedf(_beast._stagger_t, 0.01), " php=", snappedf(pl4.stats.health, 0.1),
				" rag=", ("none" if _beast._ragdoll == null else ("sim " + str((_beast._ragdoll.pelvis_position() - _beast.global_position).snappedf(0.01)) if _beast._ragdoll.sim else "frozen")))
	if scenario == "arena" and session and _n == 20:  # SHOT_MATCH=1..9: a Beast Arena match (debug/beast_arena.gd)
		var arena := get_node("/root/BeastArena")
		if not arena.active:  # the Arena scene (scenes/arena.tscn) opens it by itself
			arena.open()
		if _env("rocks") != "":  # SHOT_ROCKS=1: boulders between the two sides
			arena.toggle_rocks()
		if _env("bench") != "":  # SHOT_BENCH=1,2,5: run those matches one after another, print results, quit
			var list: Array = []
			for s in _env("bench").split(","):
				list.append(int(s))
			arena.bench_done.connect(func() -> void: get_tree().quit())
			arena.bench(list)
		else:
			arena.start(int(_env("match")) - 1 if _env("match") != "" else 0)
	if scenario == "arena" and session and _n == 40 and _env("strikes") != "":  # SHOT_STRIKES=1: where each move's blow lands
		for sp in ["wolf", "lion", "smilodon", "bear", "rhino", "bison", "mammoth", "megaloceros"]:
			var a: Animal = session.world.wildlife.spawn(StringName(sp), session.player.global_position + Vector3(0, -50, 0))
			a.queue_free()
		for sp in AnimalAnatomy.STRIKES:
			for clip in AnimalAnatomy.STRIKES[sp]:
				var e: Dictionary = AnimalAnatomy.STRIKES[sp][clip]
				print("STRIKE ", sp, " ", clip, " ", e.bone, " fwd=%.2f side=%.2f up=%.2f" % [-e.at.z, e.at.x, e.at.y])
		for sp in ["wolf", "lion", "smilodon", "bear", "rhino", "bison", "mammoth", "megaloceros", "deer"]:
			var b: Animal = session.world.wildlife.spawn(StringName(sp), session.player.global_position + Vector3(0, -50, 0))
			var sk: Skeleton3D = b._skeleton()
			b._anim.play("idle", 0.0)
			b._anim.seek(0.0, true)
			var line := "BODY %s len=%.2f h=%.2f r=%.2f |" % [sp, float(b.def.get("length", 0)), float(b.def.get("height", 0)), float(b.def.get("radius", 0))]
			var to_body := b.global_transform.affine_inverse() * sk.global_transform
			for bn in ["hips", "RigPelvis_02", "Sabrecat__pelv__011", "Bone_Pelvis_043", "tail", "RigTail1_034", "RigTail1_035", "Bone_Tail1_054", "chest", "RigChest_013", "Sabrecat_Ribcage_Spn4__030", "Bone_Spine003_053", "neck", "head", "jaw", "snout", "hoof_f.L", "hand.L", "hoof_h.L"]:
				var bi := sk.find_bone(bn)
				if bi >= 0:
					var q := to_body * sk.get_bone_global_pose(bi).origin
					line += " %s(z=%.2f y=%.2f)" % [bn, q.z, q.y]
			print(line)
			b.queue_free()
		get_tree().quit()
	if scenario == "arena" and session and _n == 21 and _env("dist") != "":  # SHOT_DIST: arena camera distance
		get_node("/root/BeastArena")._dist = float(_env("dist"))
	if scenario == "arena" and session and _env("limp") != "":  # SHOT_LIMP=frame: the first beast goes limp then; traced
		var arena3 := get_node("/root/BeastArena")
		var first: Animal = null
		for f: Node in arena3._cast:   # SHOT_LIMPSP=deer: that species instead of the first beast
			if is_instance_valid(f) and f is Animal and (_env("limpsp") == "" or String(f.species) == _env("limpsp")):
				first = f
				break
		if first and _n == int(_env("limp")):
			print("LIMP start ", first.species, " ok=", first.falls.ragdoll_fall(Vector3(1.5, 0, 0), 3.0, 2.0))
		if first and _n % 15 == 0 and _n > int(_env("limp")):
			var skb := first._skeleton()
			var worst := 0.0
			var wname := ""
			for bi3 in skb.get_bone_count():
				var d3 := (skb.global_transform * skb.get_bone_global_pose(bi3).origin).distance_to(first.global_position)
				if d3 > worst:
					worst = d3
					wname = skb.get_bone_name(bi3)
			print("BONES f", _n, " ", first.species, " farthest=", wname, " %.2f m" % worst, " tumble=", first._tumble, " t=", snappedf(first._tumble_t, 0.01), " rest=", first.falls.ragdoll_resting() if first._ragdoll else false, " dead=", first.is_dead())
		if first and first._ragdoll and _n % 3 == 0:
			var rg: Ragdoll = first._ragdoll
			var pel := rg.pelvis_position()
			var far := 0.0
			var fast := 0.0
			var line := ""
			for bb in rg.bones:
				far = maxf(far, bb.global_position.distance_to(pel))
				fast = maxf(fast, bb.linear_velocity.length())
			var sk := first._skeleton()
			var ext := 0.0
			for bi in sk.get_bone_count():
				ext = maxf(ext, (sk.global_transform * sk.get_bone_global_pose(bi).origin).distance_to(pel))
			var bend := 0.0   # the widest angle any joint has moved from the pose it fell in
			for bi2 in rg.bones.size():
				var pi2 := rg.tone_parent[bi2]
				if pi2 >= 0:
					var cur2 := (rg.bones[pi2].global_transform.basis.orthonormalized().inverse() \
						* rg.bones[bi2].global_transform.basis.orthonormalized()).get_rotation_quaternion()
					bend = maxf(bend, rad_to_deg(rg.tone_target[bi2].angle_to(cur2)))
			print("LIMP f", _n, " pel=", pel - first.global_position, " far_body=%.2f fast=%.2f far_bone=%.2f bend=%.0f" % [far, fast, ext, bend])
			if _n % 15 == 0:
				var big := ""
				for bi in sk.get_bone_count():
					var sc := sk.get_bone_global_pose(bi).basis.get_scale()
					var rs := sk.get_bone_global_rest(bi).basis.get_scale()
					if sc.x > rs.x * 1.5 or sc.x < rs.x * 0.6:
						big += " %s(%.2f/%.2f)" % [sk.get_bone_name(bi), sc.x, rs.x]
				print("LIMP scales skel=", sk.global_transform.basis.get_scale(), " mods=", sk.get_children().map(func(c): return c.name), " off:", big)
	if scenario == "arena" and session and _n > 20 and _env("gaps") != "" and _n % int(_env("gaps")) == 0:
		# SHOT_GAPS=n: every n frames each beast's contact with its foe (snout gap, centre distance, shove, spring-back)
		for f: Node in get_node("/root/BeastArena")._cast:
			if is_instance_valid(f) and f is Animal and not (f as Animal).is_dead():
				var an := f as Animal
				var th := an.threat
				var ok := th != null and is_instance_valid(th)
				print("GAP f%d %s st=%s anim=%s wind=%.2f nose=%.2f strike=%.2f cc=%.2f push=%.2f back=%.2f stag=%.2f spd=%.2f land=%d/%d grip=%.2f held=%d" % [_n,
					an.species, Animal.State.keys()[an.state], an._cur_anim, an._windup,
					an.nose_gap(th) if ok else -1.0, Animal.contact_gap(an.combat.strike_point(), th) if ok else -1.0,
					th.global_position.distance_to(an.global_position) if ok else -1.0,
					an._push_v.length(), an._backstep_t, an._stagger_t, an._speed, an.tally.landed, an.tally.strikes,
					an.grip.time_left if an.grip.on else 0.0, an.grip.held_by.size()])
	if scenario == "arena" and session and _n > 20 and _n % 30 == 0 and _env("quiet") == "":
		var arena2 := get_node("/root/BeastArena")
		print("ARENA f", _n, " ", arena2._label.text.get_slice("\n\n", 1).replace("\n", " | "))
	if scenario == "duel" and is_instance_valid(_duel) and session:
		var pl3 := session.player
		pl3.stats.health = SurvivalStats.MAX
		pl3.stats.stamina = 100.0
		var to := _duel.global_position - pl3.global_position
		pl3.rotation.y = lerp_angle(pl3.rotation.y, atan2(-to.x, -to.z), 0.25)
		pl3.head.rotation.x = lerpf(pl3.head.rotation.x, -0.12, 0.2)
		var every := int(_env("every")) if _env("every") != "" else 70
		if _n > 60 and _n % every == 0 and not _duel.is_dead() and to.length() < 2.6:
			pl3.swing(_env("heavy") != "")
		if _env("trace") != "" and _duel._skel and not _duel.is_dead():
			var hb := _duel._skel.find_bone("head")
			var hp := _duel._skel.global_transform * _duel._skel.get_bone_global_pose(hb).origin - _duel.global_position
			print("HEAD f", _n, " ", (_duel.global_transform.basis.inverse() * hp).snappedf(0.01), " bend=", snappedf(_duel._flinch._bend.length(), 0.01))
		if _n % 10 == 0:
			print("DUEL f", _n, " d=", snappedf(to.length(), 0.01), " st=", _duel.state, " atk=", snappedf(_duel._attack_time, 0.01),
				" kind=", _duel._attack_kind, " anim=", _duel._cur_anim, " hp=", snappedf(_duel.health, 0.1),
				" stag=", snappedf(_duel._stagger_t, 0.01), " guard=", snappedf(_duel._guard_t, 0.01), " dodge=", snappedf(_duel._dodge_t, 0.01), " spd=", snappedf(_duel._speed, 0.01),
				" rag=", (_duel._ragdoll.pelvis_position() - _duel.global_position).snappedf(0.01) if _duel._ragdoll else Vector3.ZERO,
				" skel_scale=", _duel._skel.global_transform.basis.get_scale().snappedf(0.01))
	if scenario == "chop" and _env("pose") == "" and _env("poses") == "" and _chop_tree and _chop_tree.stage == TreeNode.Stage.STANDING and _n > 30 and _n % 45 == 0:
		var pl := (get_parent() as GameSession).player
		pl.stats.stamina = 100.0
		pl.swing(_env("heavy") != "")
	if scenario == "chop" and _chop_tree and _chop_tree.stage == TreeNode.Stage.FALLING and _n % 20 == 0:
		# Look at the falling crown.
		var pl2 := (get_parent() as GameSession).player
		pl2.head.rotation.x = lerpf(pl2.head.rotation.x, 0.25, 0.4)
	if scenario == "map" and session and _env("views") != "":  # SHOT_VIEWS=zoom:x:z[:marker id],...: one view per shot frame
		var views := _env("views").split(",")
		var v := views[mini(shot_list.filter(func(f: int) -> bool: return f < _n).size(), views.size() - 1)].split(":")
		var map := session.map_screen
		map._zoom = float(v[0])
		map._center = map._clamp_center(MapData.to_uv(float(v[1]), float(v[2])))
		map._sync_ground()
		var pick := v[3] if v.size() > 3 else ""
		if _env("uiscale") != "":
			get_tree().root.content_scale_factor = float(_env("uiscale"))
		if map._selected != pick and _n % 10 == 0 and not map._find(pick).is_empty():  # a real click, through the viewport
			var sign := map._find(pick)
			for down: bool in [true, false]:
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = down
				click.position = map._view.get_global_transform_with_canvas() * map._world_to_screen(sign.at.x, sign.at.y)
				get_viewport().push_input(click, true)
	if _env("poses") != "" and session:  # SHOT_POSES=side:windup,side:strike,...: one pose per shot frame
		var poses := _env("poses").split(",")
		var k := mini(shot_list.filter(func(f: int) -> bool: return f < _n).size(), poses.size() - 1)
		_freeze_pose(session.player, poses[k])
	if _n in shot_list and _n < frames:
		get_viewport().get_texture().get_image().save_png(out_path.get_basename() + "_%d.png" % _n)
	if _n >= frames:
		var img := get_viewport().get_texture().get_image()
		img.save_png(out_path)
		print("viewport px=", get_viewport().get_texture().get_size(), " window=", DisplayServer.window_get_size(), " scale=", DisplayServer.screen_get_scale())
		var avg := 0.0
		for f in _fps_samples:
			avg += f
		avg /= maxf(_fps_samples.size(), 1.0)
		print("AutoShot saved ", out_path, "  fps=", Engine.get_frames_per_second(), " avg_last120=", snappedf(avg, 0.1), " off=", bench_off, " gpu_ms=", snappedf(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()), 0.1), " cpu_ms=", snappedf(RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu(), 0.1), "  draw_calls=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " objects=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME), " prims=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		get_tree().quit()


## Freezes the player's swing at "move:phase" (move defaults to the axe's sideways swing; phase rest|windup|strike).
static func _freeze_pose(p: Player, spec: String) -> void:
	var parts := spec.split(":")
	var move := StringName(parts[0]) if parts.size() > 1 else &"side"
	var phase := parts[-1]
	var pose: Array
	if move == &"raw":  # raw:rx/ry/rz/px/py/pz/twist — try a pose without editing MOVES
		var v := phase.split_floats("/")
		pose = [Vector3(v[0], v[1], v[2]), Vector3(v[3], v[4], v[5]), v[6]]
	else:
		pose = Player.REST_POSE if phase == "rest" else p.MOVES[move][phase]
	p.swing_rot = pose[0]
	p.swing_pos = pose[1]
	p.swing_twist = pose[2]
	if _env("stwist") != "":
		p.swing_twist = float(_env("stwist"))
	# A frozen blow is the combat hold the swing is tuned from, edge turned when the move says so.
	var fighting := phase != "rest"
	p._combat_w = 1.0 if fighting else 0.0
	p._combat_applied = fighting
	var roll := 0.0
	if fighting and move != &"raw" and p.inventory.hand and p.inventory.hand.get_data().has_tag(&"tool_axe"):
		roll = float(p.MOVES[move].get("roll", 0.0))
	p._edge_roll = roll
	if p._hand_visual and is_instance_valid(p._hand_visual):
		HandModels.apply_hold(p._hand_item_id, p._hand_visual, 0.0, p._combat_w, roll)
		p._apply_swing_pose()


func _build_demo(session: GameSession) -> void:
	var w := session.world
	var p := session.player
	var origin := p.global_position + Vector3(7, 0, -1)
	var f: BuildingPiece = w.spawn_structure(&"piece",
		Transform3D(Basis(), Vector3(origin.x, w.height_at(origin.x, origin.z) - 0.05, origin.z)), {"piece": "foundation", "tier": 1, "built": true})
	var bc := p.build
	# [piece, socket mode, socket index, material tier]: a log house with a wattle window wall and a stone corner.
	var plan := [[&"window_wall", "edge", 1, 0], [&"wall", "edge", 2, 1], [&"doorway", "edge", 3, 1], [&"pillar", "corner", 0, 1],
		[&"half_wall", "edge", 0, 2]]
	for e: Array in plan:
		bc.def = ItemDB.get_piece(e[0])
		var sock: Dictionary = bc.find_sockets(e[1], f.global_position)[e[2]]
		w.spawn_structure(&"piece", sock.xform, {"piece": String(e[0]), "on": sock.supports, "tier": e[3], "built": true})
	bc.def = ItemDB.get_piece(&"door")
	var ds: Dictionary = bc.find_sockets("doorway", f.global_position)[0]
	var door: BuildingPiece = w.spawn_structure(&"piece", ds.xform, {"piece": "door", "on": ds.supports})
	door.complete()
	door.set_door_open(true)
	bc.def = ItemDB.get_piece(&"roof")
	var rs: Dictionary = bc.find_sockets("top", f.global_position)[0]
	var roof: BuildingPiece = w.spawn_structure(&"piece", rs.xform, {"piece": "roof", "on": rs.supports})
	roof.complete()
	bc.def = ItemDB.get_piece(&"gable")
	for gs: Dictionary in bc.find_sockets("gable", roof.global_position):
		w.spawn_structure(&"piece", gs.xform, {"piece": "gable", "on": gs.supports, "built": true})
	# A second cell under construction: deck half delivered (posts + beams standing, planks still a plan).
	var f2 := f.global_position + Vector3(0, 0, 2)
	w.spawn_structure(&"piece", Transform3D(Basis(), f2), {"piece": "foundation", "delivered": {"log": 3, "stick": 1}})
	for i in 3:
		var pz := p.global_position + Vector3(9.5, 0, 3.0 + i * 2.0)
		w.spawn_structure(&"piece", Transform3D(Basis(Vector3.UP, PI * 0.5), w.ground_point(pz.x, pz.z)), {"piece": "palisade", "built": true})
	var lt_pos := p.global_position + Vector3(6, 0, -6)
	var lt: BuildingPiece = w.spawn_structure(&"piece", Transform3D(Basis(Vector3.UP, 0.6), w.ground_point(lt_pos.x, lt_pos.z)), {"piece": "hut"})
	lt.complete()
	var rk_pos := p.global_position + Vector3(4, 0, 3.5)
	var rack: BuildingPiece = w.spawn_structure(&"piece", Transform3D(Basis(Vector3.UP, -0.4), w.ground_point(rk_pos.x, rk_pos.z)), {"piece": "drying_rack"})
	rack.complete()
	rack.drying.append({"id": &"meat_raw", "t": 0.0})
	rack.drying.append({"id": &"meat_raw", "t": 900.0})
	p.look_at(f.global_position + Vector3(0, 1.2, 0))
	p.rotation.x = 0.0
	p.rotation.z = 0.0
	p.head.rotation.x = -0.05
	if scenario == "build":
		bc.begin(&"fence")
