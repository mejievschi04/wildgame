class_name LionArena
extends CanvasLayer
## DEV TOOL — the Cave Lion Combat Arena (scenes/lion_combat_arena.tscn): the Beast Arena with the lion's own match
## list, time controls and a view into what each lion is doing and why.
##
##   1 … 7     lion vs lion / wolf / deer / you / bison / rhino / two hunters   R  restart
##   T         speed: 1× → 0.5× → 0.25× → 0.1× (slow motion)      P  pause      N  one physics frame (paused)
##   H         hit spheres on the paws, jaw and chest (green live, red landed) and the planned leap
##   Q / E, wheel   turn / zoom the camera;  F9 step into the fight yourself;  Esc menu
##
## Lion vs player (4) hands you the controls at once: the lion squares up to you.
## Headless bench: SHOT_BENCH=1,2,3 godot --headless --path . res://scenes/lion_combat_arena.tscn -- \
##     --autoshot=C:/tmp/x.png --shot-scenario=arena --shot-frames=99999999

const MATCHES := [
	{"name": "Lion vs Lion", "a": [["lion", 1]], "b": [["lion", 1]], "mode": "fight"},
	{"name": "Lion vs Wolf", "a": [["lion", 1]], "b": [["wolf", 1]], "mode": "fight"},
	{"name": "Lion vs Deer", "a": [["lion", 1]], "b": [["deer", 1]], "mode": "hunt"},
	{"name": "Lion vs Player", "a": [["lion", 1]], "b": [], "mode": "player"},
	{"name": "Lion vs Bison (ride, not hold)", "a": [["lion", 1]], "b": [["bison", 1]], "mode": "fight"},
	{"name": "Lion vs Rhino (dodge the charge)", "a": [["lion", 1]], "b": [["rhino", 1]], "mode": "fight"},
	{"name": "Lion vs Hunters x2", "a": [["lion", 1]], "b": [["npc", 2]], "mode": "fight"},
]
const SPEEDS := [1.0, 0.5, 0.25, 0.1]

var _speed_i := 0
var _paused := false
var _label: Label
var _lines: MeshInstance3D
var _mesh := ImmediateMesh.new()


func _ready() -> void:
	layer = 51
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.anchor_left = 1.0
	_label.anchor_right = 1.0
	_label.offset_left = -560.0
	_label.offset_top = 16.0
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 5)
	add_child(_label)
	var arena := _arena()
	if arena:
		arena.matches = MATCHES


func _exit_tree() -> void:
	var arena := _arena()
	if arena:
		arena.matches = arena.MATCHES
	LionFighter.show_contacts = false
	get_tree().paused = false
	Engine.time_scale = 1.0


func _arena() -> Node:
	return get_node_or_null("/root/BeastArena")


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match (event as InputEventKey).keycode:
		KEY_T:
			_speed_i = (_speed_i + 1) % SPEEDS.size()
			Engine.time_scale = SPEEDS[_speed_i]
		KEY_P:
			_paused = not _paused
			get_tree().paused = _paused
		KEY_N:
			if _paused:
				_step()
		KEY_H:
			LionFighter.show_contacts = not LionFighter.show_contacts
		_:
			return
	get_viewport().set_input_as_handled()


## One physics frame forward, then paused again.
func _step() -> void:
	get_tree().paused = false
	await get_tree().physics_frame
	await get_tree().process_frame
	get_tree().paused = true


func _process(_delta: float) -> void:
	var arena := _arena()
	var t := "CAVE LION COMBAT ARENA   speed %.2fx%s   [T speed, P pause, N step, H hit spheres]\n" \
		% [Engine.time_scale, "  PAUSED" if _paused else ""]
	var lions: Array[Animal] = []
	if arena:
		for n: Node in arena._cast:
			if is_instance_valid(n) and n is Animal and (n as Animal).lion:
				lions.append(n as Animal)
	for an in lions:
		var l := an.lion
		t += "\nlion  %s  hp %d  st %d%%  %s%s\n" % [["", "POUNCE", "REAR", "GRAPPLE", "DODGE", "HOP BACK"][l.act],
			int(an.health), int(an.stamina.fraction() * 100.0), Animal.State.keys()[an.state],
			("  " + ["crouch", "air", "land", "miss"][l.leap]) if l.act == LionFighter.Act.POUNCE else ""]
		t += "  clip %s   lead %s   tactic %s\n" % [an._cur_anim, l.lead, l._tactic]
		t += "  why: %s\n" % l.reason
		t += "  last: %s\n" % ", ".join(l.history.map(func(c: String) -> String: return c.trim_prefix("x/")))
		t += "  " + stats_line(l) + "\n"
	_label.text = t
	_draw(lions)


## The planned leap: a line from the lion to where it means to land.
func _draw(lions: Array[Animal]) -> void:
	if _lines == null:
		var arena := _arena()
		if arena == null or arena._session == null or not is_instance_valid(arena._session) or arena._session.world == null:
			return
		_lines = MeshInstance3D.new()
		_lines.mesh = _mesh
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1, 0.6, 0.1)
		mat.no_depth_test = true
		_lines.material_override = mat
		arena._session.world.add_child(_lines)
	_mesh.clear_surfaces()
	if not LionFighter.show_contacts:
		return
	var any := false
	for an in lions:
		if an.lion.land_at == Vector3.INF:
			continue
		if not any:
			_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
			any = true
		var from := an.global_position + Vector3.UP * 0.6
		var to: Vector3 = an.lion.land_at + Vector3.UP * 0.1
		_mesh.surface_add_vertex(from)
		_mesh.surface_add_vertex(to)
		_mesh.surface_add_vertex(to + Vector3(-0.3, 0, 0))
		_mesh.surface_add_vertex(to + Vector3(0.3, 0, 0))
		_mesh.surface_add_vertex(to + Vector3(0, 0, -0.3))
		_mesh.surface_add_vertex(to + Vector3(0, 0, 0.3))
	if any:
		_mesh.surface_end()


static func stats_line(l: LionFighter) -> String:
	var s: Dictionary = l.stats
	return "swipes %d bites %d | pounce %d (hit %d, miss %d) | rear %d (clinch %d) | grapple %d, takedown %d, broken %d | dodge %d hop %d | landed %d | hit %d, falls %d" \
		% [s.swipes, s.bites, s.pounces, s.pounce_hits, s.pounce_misses, s.rears, s.clinches, s.grapples, s.takedowns,
			s.holds_broken, s.dodges, s.hops, s.landed, s.hits_taken, s.falls]
