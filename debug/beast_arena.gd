extends CanvasLayer
## DEV TOOL — Beast Arena: stage fights and watch them, to tune how animals fight each other and people
## (Far Cry Primal style: packs on a bear, cats on bulls, hunters on wolves).
##
##   F9          open / close (in the game): picks open level ground near you, you watch from a free camera
##   1 … 9, 0, -, =   start a match (the list on screen); R  restart it
##   Q / E       turn the camera round the fight;  mouse wheel  closer / further;  Space  slow motion
##   O           boulders between the two sides (on / off): blows and leaps must not go through them
##
## While it is open the player is a spectator (Player.spectating: nothing perceives or hunts them), the wildlife
## director and raids are off, and every fighter is removed again on restart or close.
## In the Arena scene (scenes/arena.tscn: empty flat ground, no world, full frame rate) it opens by itself on the
## arena's centre, and F9 instead hands control to the player: you step into the fight and the fighters stay.

const MATCHES := [
	{"name": "Wolves x3 vs Bear", "a": [["wolf", 3]], "b": [["bear", 1]], "mode": "fight"},
	{"name": "Lion vs Smilodon", "a": [["lion", 1]], "b": [["smilodon", 1]], "mode": "fight"},
	{"name": "Wolf pack hunts deer", "a": [["wolf", 3]], "b": [["deer", 4]], "mode": "hunt"},
	{"name": "Lion vs Bison", "a": [["lion", 1]], "b": [["bison", 1]], "mode": "fight"},
	{"name": "Bear vs Rhino", "a": [["bear", 1]], "b": [["rhino", 1]], "mode": "fight"},
	{"name": "Smilodon vs Mammoth", "a": [["smilodon", 1]], "b": [["mammoth", 1]], "mode": "fight"},
	{"name": "Wolves x3 vs Hunters x2", "a": [["wolf", 3]], "b": [["npc", 2]], "mode": "fight"},
	{"name": "Bear vs Hunters x3", "a": [["bear", 1]], "b": [["npc", 3]], "mode": "fight"},
	{"name": "Lion vs Hunters x2", "a": [["lion", 1]], "b": [["npc", 2]], "mode": "fight"},
	{"name": "Mammoth vs Wolves x4", "a": [["wolf", 4]], "b": [["mammoth", 1]], "mode": "fight"},
	{"name": "Rhino vs Wolves x3", "a": [["wolf", 3]], "b": [["rhino", 1]], "mode": "fight"},
	{"name": "Bear vs Smilodon", "a": [["bear", 1]], "b": [["smilodon", 1]], "mode": "fight"},
	# ecosystem (stage 8): nobody is set on anybody — the animals find each other (bench only: SHOT_BENCH=13,14)
	{"name": "Bear takes the wolves' kill", "a": [["wolf", 3]], "b": [["bear", 1]], "mode": "kill"},
	{"name": "Herd hears a fight", "a": [["wolf", 2]], "b": [["bear", 1]], "mode": "listen"},
	{"name": "Smilodon hunts deer", "a": [["smilodon", 1]], "b": [["deer", 3]], "mode": "hunt"},
	{"name": "Lion hunts deer", "a": [["lion", 1]], "b": [["deer", 3]], "mode": "hunt"},
	{"name": "Wolf vs Wolf", "a": [["wolf", 1]], "b": [["wolf", 1]], "mode": "fight"},
]
signal bench_done

## The matches on offer (keys 1 … =): MATCHES unless a scene sets its own (the Cave Lion Combat Arena does).
var matches: Array = MATCHES

const NPC_FACTION := &"varkai"
const GAP := 11.0  # metres between the two sides at the start

var active := false
var match_i := -1
var _session: GameSession
var _site := Vector3.ZERO
var _cam: Camera3D
var _yaw := 0.6
var _dist := 13.0
var _focus := Vector3.ZERO
var _cast: Array[Node3D] = []
var _label: Label
var _group: TribeGroup
var _slow := false
var _side_a: Array[Node3D] = []
var _side_b: Array[Node3D] = []
var _t0 := 0.0
var _out := [0.0, 0.0]  # seconds each side has been beaten (all dead or running)
var _calm_t := 0.0      # seconds nobody on either side has been fighting
var _hp0 := {}          # fighter -> health at the start
var _flung := 0.0       # the fastest any fighter was thrown (m/s): a blow must never launch a body
## The current match's outcome once decided ("" while it is on): who won, how long it took, the blows.
var result := ""
var _was := {}
var _last_pos := {}  # DEV trace: where each fighter was last frame
var _rocks: Node3D = null
var _bystanders: Array[Node3D] = []
var _alarmed := {}   # bystanders that were alarmed or ran at any time
var _fought := true   # someone has fought (a staged kill starts quiet: no "broke off" before anyone comes)
var _empty := false  # in the Arena scene's empty world (ArenaWorld)


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.position = Vector2(16, 92)  # below the PerfMonitor overlay
	_label.add_theme_font_size_override("font_size", 15)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 5)
	add_child(_label)
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		if active and event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_dist = maxf(_dist - 1.0, 4.0)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_dist = minf(_dist + 1.0, 40.0)
		return
	var k: Key = event.keycode
	if k == KEY_F9:
		if active:
			close()
		elif _empty and _cam and is_instance_valid(_cam) and is_instance_valid(_session):
			_resume()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif active and k >= KEY_1 and k <= KEY_9:
		start(int(k - KEY_1))
		get_viewport().set_input_as_handled()
	elif active and k in [KEY_0, KEY_MINUS, KEY_EQUAL]:
		start(9 + [KEY_0, KEY_MINUS, KEY_EQUAL].find(k))
		get_viewport().set_input_as_handled()
	elif active and k == KEY_R and match_i >= 0:
		start(match_i)
	elif active and k == KEY_O:
		toggle_rocks()
		get_viewport().set_input_as_handled()
	elif active and k == KEY_SPACE:
		_slow = not _slow
		Engine.time_scale = 0.3 if _slow else 1.0


## Opens the arena near the player (false when no game is running).
func open() -> bool:
	_session = get_tree().current_scene as GameSession
	if _session == null or _session.world == null:
		return false
	var w := _session.world
	_empty = w is ArenaWorld
	_site = (w as ArenaWorld).center if _empty else _find_site(w, _session.player.global_position)
	_was = {"wildlife": w.wildlife.enabled, "raids": w.raids.enabled}
	w.wildlife.enabled = false
	w.raids.enabled = false
	_session.player.spectating = true
	_session.player.set_process_unhandled_input(false)
	_session.player.input_enabled = false  # Space / Q / E steer the camera, not the player
	if _session.hud:
		_session.hud.suppressed = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_cam = Camera3D.new()
	_cam.fov = 55.0
	w.add_child(_cam)
	_focus = _site
	_cam.make_current()
	active = true
	visible = true
	_update_label()
	return true


## Back to the spectator camera in the Arena scene, the match going on as it was.
func _resume() -> void:
	_session.player.spectating = true
	_session.player.set_process_unhandled_input(false)
	_session.player.input_enabled = false
	if _session.hud:
		_session.hud.suppressed = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_cam.make_current()
	active = true
	visible = true
	_update_label()


## Closes the arena. In the Arena scene (unless `full`) only the camera goes back to the player: the fighters stay
## and you are in the fight.
## Boulders across the middle of the arena (between the two sides), or none.
func toggle_rocks() -> void:
	if _rocks and is_instance_valid(_rocks):
		_rocks.queue_free()
		_rocks = null
		_update_label()
		return
	_rocks = Node3D.new()
	_rocks.name = "ArenaRocks"
	_session.world.add_child(_rocks)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.4, 0.37)
	mat.roughness = 0.95
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 7:
		var r := rng.randf_range(0.7, 1.3)
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = r
		cs.shape = sph
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = r
		mesh.height = r * 2.0
		mesh.material = mat
		mi.mesh = mesh
		mi.scale = Vector3(1.15, 0.8, 1.0)
		body.add_child(mi)
		var z := (float(i) - 3.0) * 2.6 + rng.randf_range(-0.4, 0.4)
		body.position = _session.world.ground_point(_site.x + rng.randf_range(-0.6, 0.6), _site.z + z) + Vector3.UP * r * 0.55
		_rocks.add_child(body)
	_update_label()


func close(full := false) -> void:
	if _empty and not full and _cam and is_instance_valid(_cam) and _session and is_instance_valid(_session):
		_session.player.spectating = false
		_session.player.set_process_unhandled_input(true)
		_session.player.input_enabled = true
		if _session.hud:
			_session.hud.suppressed = false
		_session.player.camera.make_current()
		_session.player.capture_mouse()
		Engine.time_scale = 1.0
		_slow = false
		active = false
		visible = false
		return
	_clear()
	if _rocks and is_instance_valid(_rocks):
		_rocks.queue_free()
	_rocks = null
	if _session and is_instance_valid(_session):
		var w := _session.world
		w.wildlife.enabled = bool(_was.get("wildlife", true))
		w.raids.enabled = bool(_was.get("raids", true))
		_session.player.spectating = false
		_session.player.set_process_unhandled_input(true)
		_session.player.input_enabled = not _session.player.dead
		if _session.hud:
			_session.hud.suppressed = false
		_session.player.camera.make_current()
		_session.player.capture_mouse()
	if _cam and is_instance_valid(_cam):
		_cam.queue_free()
	_cam = null
	_empty = false
	Engine.time_scale = 1.0
	_slow = false
	active = false
	visible = false
	match_i = -1


## Stages match `i`: the two sides 11 m apart facing each other, then sets them on.
func start(i: int) -> void:
	if not active or i < 0 or i >= matches.size():
		return
	_clear()
	match_i = i
	var m: Dictionary = matches[i]
	var w := _session.world
	var mode := String(m.mode)
	var a := _spawn_side(m.a, _site + Vector3(-GAP * 0.5, 0, 0))
	if mode == "player":   # one side against you: you step in and fight it yourself
		var me: Node3D = _session.player
		me.global_position = w.ground_point(_site.x + GAP * 0.5, _site.z) + Vector3.UP * 0.2
		for n in a:
			_face(n, me.global_position)
		await get_tree().process_frame
		if match_i != i:
			return
		close()
		for n in a:
			if n is Animal:
				(n as Animal).square_up(me)
		_side_a = a
		_side_b = []
		_t0 = _now()
		_hp0 = {}
		for n in a:
			_hp0[n] = float(n.get("health"))
		result = ""
		return
	var b := _spawn_side(m.b, _site + Vector3(GAP * (2.0 if mode == "kill" else 0.5), 0, 0))
	_bystanders.clear()
	_alarmed.clear()
	if mode == "listen":   # a herd grazing 35 m off: does it hear the fight and go?
		_bystanders = _spawn_side([["deer", 5]], _site + Vector3(0, 0, 35))
	for n in a:
		_face(n, _site + Vector3(GAP, 0, 0))
	for n in b:
		_face(n, _site - Vector3(GAP, 0, 0))
	# one frame for everyone to be set up, then the fight starts
	await get_tree().process_frame
	if match_i != i:
		return
	if mode == "kill":
		_stage_kill(a, b)
	else:
		_set_on(a, b, mode)
		_set_on(b, a, "answer" if mode == "hunt" else mode)
	_fought = mode != "kill"
	_side_a = a
	_side_b = b
	_t0 = _now()
	_out = [0.0, 0.0]
	_calm_t = 0.0
	_flung = 0.0
	_hp0 = {}
	for n in a + b:
		_hp0[n] = float(n.get("health"))
	result = ""
	_update_label()


## A kill (a dead deer) with the wolves eating at it, and a hungry bear 22 m off, set on no one: it smells it.
func _stage_kill(wolves: Array[Node3D], bears: Array[Node3D]) -> void:
	var deer: Animal = _session.world.wildlife.spawn(&"deer", _site + Vector3(-GAP * 0.5 + 1.5, 0.3, 0))
	_cast.append(deer)
	deer.die(&"wolf")
	for n in wolves:
		var wolf := n as Animal
		wolf.hungry = true
		wolf._carcass = deer
		wolf._set_state(Animal.State.FEED)
	for n in bears:
		var bear := n as Animal
		bear.hungry = true
		bear.mind.hunger = 0.9
		bear.calm_until = 0.0
		bear._set_state(Animal.State.PATROL)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Still in the fight: alive and squared up (not running, not standing down, not eating the loser).
static func fighting(n: Node3D) -> bool:
	if not is_instance_valid(n) or n.call("is_dead"):
		return false
	if n is Animal:
		return (n as Animal).state in [Animal.State.CHASE, Animal.State.ATTACK, Animal.State.THREAT,
			Animal.State.STALK, Animal.State.HUNT_PREY]
	if n is HumanNPC:
		return (n as HumanNPC).state not in [HumanNPC.State.FLEE, HumanNPC.State.RECOVER]
	return false


## Decides the match: a side with nobody fighting for 3 s has lost (a hunt is won at the first kill).
func _judge(delta: float) -> void:
	if match_i < 0 or result != "" or _side_a.is_empty() or String(matches[match_i].mode) == "player":
		return
	for n in _cast:
		if is_instance_valid(n) and n is CharacterBody3D:
			var v := Vector2((n as CharacterBody3D).velocity.x, (n as CharacterBody3D).velocity.z).length()
			if v > 12.0 and OS.get_environment("SHOT_TRACE") != "":
				print("FLUNG ", n.get("species"), " pos=", n.global_position, " moved=", n.global_position.distance_to(_last_pos.get(n, n.global_position)), " v=", (n as CharacterBody3D).velocity, " push=", n.get("_push_v"),
					" st=", n.get("state"), " dead=", n.call("is_dead"), " spd=", n.get("_speed"), " air=", n.get("_air"),
					" tumble=", n.get("_tumble"), " grip=", n.get("grip").on if n.get("grip") else null, " held=", n.get("grip").held_by if n.get("grip") else [], " t=", snappedf(_now() - _t0, 0.01))
			if v > 30.0 and OS.get_environment("SHOT_TRACE") != "":
				for o in _cast:
					if is_instance_valid(o) and o is Animal:
						var oa := o as Animal
						print("  CAST ", oa.species, " pos=", oa.global_position, " layer=", oa.collision_layer, " tumble=", oa._tumble,
							" rag=", oa._ragdoll != null, " air=", oa._air, " grip=", oa.grip.on != null, " held=", oa.grip.held_by.size(),
							" apart=", oa.grip.apart.size(), " excl=", oa.get_collision_exceptions().size(), " st=", Animal.State.keys()[oa.state],
							" stag=", snappedf(oa._stagger_t, 0.01), " anim=", oa._cur_anim)
			_flung = maxf(_flung, v)
			_last_pos[n] = n.global_position
			var rag = n.get("_ragdoll")
			if rag and rag.has_method("pelvis_position"):
				for b in rag.bones:  # a ragdoll's bones: how fast the dead were thrown (gone once it is frozen)
					if is_instance_valid(b) and b is RigidBody3D:
						_flung = maxf(_flung, (b as RigidBody3D).linear_velocity.length())
						if (b as RigidBody3D).linear_velocity.length() > 25.0 and OS.get_environment("SHOT_TRACE") != "":
							print("RAG FLUNG ", n.get("species"), " ", b.name, " v=", (b as RigidBody3D).linear_velocity,
								" t=", snappedf(_now() - _t0, 0.01), " tumble=", n.get("_tumble"))
	var hunt := String(matches[match_i].mode) == "hunt"
	# a side is beaten when every one of it is dead or running (one that stands its ground after the others
	# broke off holds the field); if no one fights and no one runs for a while, they broke it off
	var calm := true
	for k in 2:
		var side: Array[Node3D] = _side_a if k == 0 else _side_b
		var standing := false
		for n in side:
			if fighting(n):
				calm = false
			if is_instance_valid(n) and not n.call("is_dead") and not _running(n):
				standing = true
			if hunt and k == 1 and is_instance_valid(n) and not n.call("is_dead"):
				standing = true
		_out[k] = 0.0 if standing else _out[k] + delta
	if not calm:
		_fought = true
	for n in _bystanders:
		if is_instance_valid(n) and (n as Animal).state in [Animal.State.FLEE, Animal.State.ALERT, Animal.State.RECOVER]:
			_alarmed[n] = true
	_calm_t = _calm_t + delta if calm and _fought else 0.0
	var t := _now() - _t0
	var winner := ""
	if hunt and _dead(_side_b) > 0:
		winner = "A"
	elif _out[0] > 3.0 and _out[1] > 3.0:
		winner = "-"
	elif _out[1] > 3.0:
		winner = "A"
	elif _out[0] > 3.0:
		winner = "B"
	elif _calm_t > 6.0:
		winner = "-"
	elif t > 90.0:
		winner = "-"
	if winner == "":
		return
	var m: Dictionary = matches[match_i]
	var who := "draw / broke off" if winner == "-" else ("A wins" if winner == "A" else "B wins")
	result = "%s: %s in %.0f s, fastest throw %.1f m/s | A %s | B %s" % [m.name, who, t, _flung,
		_side_summary(_side_a), _side_summary(_side_b)]
	if not _bystanders.is_empty():
		result += " | herd: %d of %d alarmed or fled" % [_alarmed.size(), _bystanders.size()]
	print("ARENA RESULT ", result)


## Running from the fight (or getting its breath back well away from it).
static func _running(n: Node3D) -> bool:
	if n is Animal:
		return (n as Animal).state in [Animal.State.FLEE, Animal.State.RECOVER]
	if n is HumanNPC:
		return (n as HumanNPC).state in [HumanNPC.State.FLEE, HumanNPC.State.RECOVER]
	return false


func _dead(side: Array[Node3D]) -> int:
	var n := 0
	for f in side:
		if not is_instance_valid(f) or f.call("is_dead"):
			n += 1
	return n


## Health lost, deaths, and the blows the side's beasts struck / landed / dodged.
func _side_summary(side: Array[Node3D]) -> String:
	var lost := 0.0
	var total := 0.0
	var st := 0
	var la := 0
	var dg := 0
	for f in side:
		if not is_instance_valid(f):
			continue
		total += float(_hp0.get(f, 0.0))
		lost += float(_hp0.get(f, 0.0)) - maxf(float(f.get("health")), 0.0)
		if f is Animal:
			st += int((f as Animal).tally.strikes)
			la += int((f as Animal).tally.landed)
			dg += int((f as Animal).tally.dodged)
	var out := "lost %d%% hp, %d dead, landed %d/%d, dodges %d" % [int(100.0 * lost / maxf(total, 1.0)), _dead(side), la, st, dg]
	for f in side:
		if is_instance_valid(f) and f is Animal and (f as Animal).lion:
			out += " | lion " + LionArena.stats_line((f as Animal).lion)
	return out


## DEV: runs matches one after another (1-based numbers) and prints each result.
func bench(list: Array) -> void:
	var out: Array[String] = []
	for i: int in list:
		start(i - 1)
		await get_tree().process_frame
		await get_tree().process_frame
		while result == "" and active:
			await get_tree().process_frame
		out.append(result)
	for r in out:
		print("ARENA BENCH ", r)
	bench_done.emit()


func _spawn_side(spec: Array, at: Vector3) -> Array[Node3D]:
	var w := _session.world
	var out: Array[Node3D] = []
	for entry: Array in spec:
		var kind := StringName(entry[0])
		var n := int(entry[1])
		var pack: Array[Animal] = []
		for k in n:
			var off := Vector3(randf_range(-1.5, 1.5), 0, (float(k) - (n - 1) * 0.5) * 2.6)
			var pos := w.ground_point(at.x + off.x, at.z + off.z) + Vector3.UP * 0.3
			if kind == &"npc":
				out.append(_spawn_npc(pos, k))
			else:
				var an: Animal = w.wildlife.spawn(kind, pos)
				an.home = pos
				pack.append(an)
				out.append(an)
		for an in pack:
			an.herd = pack.duplicate()
	_cast.append_array(out)
	return out


func _spawn_npc(pos: Vector3, k: int) -> HumanNPC:
	var w := _session.world
	if _group == null:
		_group = TribeGroup.new("arena", NPC_FACTION, pos, pos)
	var variants: Array = w.factions.def_of(NPC_FACTION).get("variants", ["NM1"])
	var n := HumanNPC.new()
	n.setup("arena_%d_%d" % [Time.get_ticks_msec(), k], NPC_FACTION, str(variants[k % variants.size()]), w.factions, w,
		pos, pos, randi())
	n.armed = true
	n.spears = 2
	n.group = _group
	_group.members.append(n)
	w.add_child(n)
	return n


## Sets `side` on `foes`: each fighter takes the nearest foe.
func _set_on(side: Array[Node3D], foes: Array[Node3D], mode: String) -> void:
	for f in side:
		if not is_instance_valid(f):
			continue
		var target := _nearest(f, foes)
		if target == null:
			continue
		if f is HumanNPC:
			(f as HumanNPC)._engage(target)
		elif f is Animal:
			var an := f as Animal
			an.awareness = 1.0
			an.last_known = target.global_position
			if mode == "hunt":
				an.hungry = true
				an.threat = target
				an._set_state(Animal.State.HUNT_PREY)
			elif mode == "answer" and an.is_prey():
				continue  # prey notices for itself
			else:
				an.square_up(target)   # a rival beast is faced off first, in its species' own way


func _nearest(f: Node3D, foes: Array[Node3D]) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for o in foes:
		if is_instance_valid(o) and o.global_position.distance_to(f.global_position) < best_d:
			best = o
			best_d = o.global_position.distance_to(f.global_position)
	return best


func _face(n: Node3D, at: Vector3) -> void:
	var d := at - n.global_position
	if n is Animal:
		n.rotation.y = atan2(-d.x, -d.z)  # animals face -Z
	else:
		n.rotation.y = atan2(d.x, d.z)    # people face +Z


func _clear() -> void:
	for n in _cast:
		if is_instance_valid(n):
			if n is HumanNPC:
				for t: Node in (n as HumanNPC)._thrown:
					if is_instance_valid(t):
						t.queue_free()
			n.queue_free()
	_cast.clear()
	if _group:
		_group.members.clear()
		_group = null


## Open level dry ground away from camps: the best of a few dozen spots around `from`.
func _find_site(w: ForestWorld, from: Vector3) -> Vector3:
	var best := from
	var best_score := -INF
	for ring: float in [45.0, 70.0, 100.0, 140.0]:
		for k in 24:
			var a := TAU * k / 24.0
			var c: Vector3 = from + Vector3(cos(a), 0, sin(a)) * ring
			var score := 0.0
			var ok := true
			for s in 9:
				var p: Vector3 = c + (Vector3(cos(TAU * s / 8.0), 0, sin(TAU * s / 8.0)) * 10.0 if s > 0 else Vector3.ZERO)
				if w.height_at(p.x, p.z) < ForestWorld.WATER_LEVEL + 0.8:
					ok = false
					break
				score += w.normal_at(p.x, p.z).y
			if not ok:
				continue
			for n: Node3D in get_tree().get_nodes_in_group("npc"):
				if n.global_position.distance_to(c) < 70.0:
					score -= 5.0
			if score > best_score:
				best_score = score
				best = c
	return w.ground_point(best.x, best.z)


func _process(delta: float) -> void:
	if not active or _cam == null:
		return
	var real := delta / maxf(Engine.time_scale, 0.01)
	if Input.is_key_pressed(KEY_Q):
		_yaw -= real * 1.2
	if Input.is_key_pressed(KEY_E):
		_yaw += real * 1.2
	var alive: Array[Node3D] = []
	for n in _cast:
		if is_instance_valid(n) and not n.call("is_dead"):
			alive.append(n)
	var want := _site
	# the camera follows the fight itself — the ones biting, holding, held or down, and what they are on — not the
	# middle of everyone (in a hunt the rest of the herd runs off and the kill fell out of the frame)
	var focus: Array[Node3D] = []
	for n in alive:
		if n is Animal:
			var an := n as Animal
			if an.state == Animal.State.ATTACK or an.grip.on != null or not an.grip.held_by.is_empty() \
					or an._tumble != Animal.Tumble.NONE:
				focus.append(an)
				if an.threat and is_instance_valid(an.threat) and not an.threat in focus:
					focus.append(an.threat)
	for n in alive:   # a body going down is the thing to watch: the camera takes it alone
		if n is Animal and (n as Animal)._tumble != Animal.Tumble.NONE:
			focus = [n]
			break
	if focus.is_empty():
		focus = alive
	if not focus.is_empty():
		want = Vector3.ZERO
		for n in focus:
			want += n.global_position
		want /= focus.size()
	_focus = _focus.lerp(want, 1.0 - exp(-real * (2.0 + minf(_focus.distance_to(want), 6.0))))   # (faster when the fight runs off)
	var w := _session.world
	var eye := _focus + Vector3(sin(_yaw), 0, cos(_yaw)) * _dist
	eye.y = maxf(w.height_at(eye.x, eye.z) + 1.5, _focus.y + _dist * 0.38)
	_cam.global_position = eye
	_cam.look_at(_focus + Vector3.UP * 0.8)
	_judge(delta)
	_update_label()


func _update_label() -> void:
	var t := "BEAST ARENA  (%s, 1-9 0 - = match, R restart, Q/E turn, wheel zoom, Space slow-mo)\n" \
		% ("ENTER = RING: YOU AGAINST PEOPLE, F9 step in yourself, O rocks, Esc menu" if _empty else "F9 close, O rocks")
	for i in matches.size():
		t += ("> " if i == match_i else "   ") + "%d  %s\n" % [i + 1, matches[i].name]
	if result != "":
		t += "\nRESULT  " + result.replace(" | ", "\n   ") + "\n"
	t += "\n"
	for n in _cast:
		if not is_instance_valid(n):
			continue
		if n is Animal:
			var a := n as Animal
			var to := "  -> %.1f m" % a.threat.global_position.distance_to(a.global_position) if a.threat and is_instance_valid(a.threat) else ""
			var fall: String = ["", "  THROWN", "  DOWN", "  GETTING UP", "  DOWN (limp)"][a._tumble]
			var wind := "  WINDED" if a.stamina.winded() else ""
			if a.is_predator() and a._herd_members().size() > 1 and a.state in [Animal.State.CHASE, Animal.State.ATTACK, Animal.State.HUNT_PREY]:
				wind += "  [%s]" % AnimalPack.NAMES[AnimalPack.role_of(a)]
			t += "%-9s %4d/%-4d  st %3d%%  %s%s%s%s\n" % [a.species, int(a.health), int(a.max_health),
				int(a.stamina.fraction() * 100.0), Animal.State.keys()[a.state], to, fall, wind]
		elif n is HumanNPC:
			var h := n as HumanNPC
			t += "%-9s %4d/%-4d  %s\n" % ["hunter", int(h.health), int(h.max_health), HumanNPC.State.keys()[h.state]]
	_label.text = t
