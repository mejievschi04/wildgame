extends CanvasLayer
## DEV TOOL — Beast Arena: stage fights and watch them, to tune how animals fight each other and people
## (Far Cry Primal style: packs on a bear, cats on bulls, hunters on wolves).
##
##   F9          open / close (in the game): picks open level ground near you, you watch from a free camera
##   1 … 9       start a match (the list on screen); R  restart it
##   Q / E       turn the camera round the fight;  mouse wheel  closer / further;  Space  slow motion
##
## While it is open the player is a spectator (Player.spectating: nothing perceives or hunts them), the wildlife
## director and raids are off, and every fighter is removed again on restart or close.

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
]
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
var _was := {}


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.position = Vector2(16, 60)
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
		else:
			open()
		get_viewport().set_input_as_handled()
	elif active and k >= KEY_1 and k <= KEY_9:
		start(int(k - KEY_1))
		get_viewport().set_input_as_handled()
	elif active and k == KEY_R and match_i >= 0:
		start(match_i)
	elif active and k == KEY_SPACE:
		_slow = not _slow
		Engine.time_scale = 0.3 if _slow else 1.0


## Opens the arena near the player (false when no game is running).
func open() -> bool:
	_session = get_tree().current_scene as GameSession
	if _session == null or _session.world == null:
		return false
	var w := _session.world
	_site = _find_site(w, _session.player.global_position)
	_was = {"wildlife": w.wildlife.enabled, "raids": w.raids.enabled}
	w.wildlife.enabled = false
	w.raids.enabled = false
	_session.player.spectating = true
	_session.player.set_process_unhandled_input(false)
	if _session.hud:
		_session.hud.visible = false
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


func close() -> void:
	_clear()
	if _session and is_instance_valid(_session):
		var w := _session.world
		w.wildlife.enabled = bool(_was.get("wildlife", true))
		w.raids.enabled = bool(_was.get("raids", true))
		_session.player.spectating = false
		_session.player.set_process_unhandled_input(true)
		if _session.hud:
			_session.hud.visible = true
		_session.player.camera.make_current()
		_session.player.capture_mouse()
	if _cam:
		_cam.queue_free()
		_cam = null
	Engine.time_scale = 1.0
	_slow = false
	active = false
	visible = false
	match_i = -1


## Stages match `i`: the two sides 11 m apart facing each other, then sets them on.
func start(i: int) -> void:
	if not active or i < 0 or i >= MATCHES.size():
		return
	_clear()
	match_i = i
	var m: Dictionary = MATCHES[i]
	var w := _session.world
	var a := _spawn_side(m.a, _site + Vector3(-GAP * 0.5, 0, 0))
	var b := _spawn_side(m.b, _site + Vector3(GAP * 0.5, 0, 0))
	for n in a:
		_face(n, _site + Vector3(GAP, 0, 0))
	for n in b:
		_face(n, _site - Vector3(GAP, 0, 0))
	# one frame for everyone to be set up, then the fight starts
	await get_tree().process_frame
	if match_i != i:
		return
	_set_on(a, b, String(m.mode))
	_set_on(b, a, "answer" if String(m.mode) == "hunt" else String(m.mode))
	_update_label()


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
				an.threat = target
				an._set_state(Animal.State.CHASE)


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
	if not alive.is_empty():
		want = Vector3.ZERO
		for n in alive:
			want += n.global_position
		want /= alive.size()
	_focus = _focus.lerp(want, 1.0 - exp(-real * 2.0))
	var w := _session.world
	var eye := _focus + Vector3(sin(_yaw), 0, cos(_yaw)) * _dist
	eye.y = maxf(w.height_at(eye.x, eye.z) + 1.5, _focus.y + _dist * 0.38)
	_cam.global_position = eye
	_cam.look_at(_focus + Vector3.UP * 0.8)
	_update_label()


func _update_label() -> void:
	var t := "BEAST ARENA  (F9 close, 1-9 match, R restart, Q/E turn, wheel zoom, Space slow-mo)\n"
	for i in MATCHES.size():
		t += ("> " if i == match_i else "   ") + "%d  %s\n" % [i + 1, MATCHES[i].name]
	t += "\n"
	for n in _cast:
		if not is_instance_valid(n):
			continue
		if n is Animal:
			var a := n as Animal
			var to := "  -> %.1f m" % a.threat.global_position.distance_to(a.global_position) if a.threat and is_instance_valid(a.threat) else ""
			t += "%-9s %4d/%-4d  %s%s\n" % [a.species, int(a.health), int(a.max_health), Animal.State.keys()[a.state], to]
		elif n is HumanNPC:
			var h := n as HumanNPC
			t += "%-9s %4d/%-4d  %s\n" % ["hunter", int(h.health), int(h.max_health), HumanNPC.State.keys()[h.state]]
	_label.text = t
