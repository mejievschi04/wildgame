extends Node
## Developer overlay and CSV log (user://perf_log.csv, rewritten each launch). Active in debug builds, or when
## PERF_LOG / PERF_SOAK is set.
## F3 shows or hides the overlay. PERF_SOAK=1 plays ten minutes standing still, then ten minutes
## walking, writes user://perf_soak.csv and quits.

const PHASE_SEC_DEFAULT := 600.0
const LOG_STEP := 1.0

var _on := false
var _layer: CanvasLayer
var _label: Label
var _log: FileAccess
var _log_t := 0.0
var _fps_sum := 0.0
var _fps_n := 0
var _fps_min := 10000.0
var _win_sum := 0.0
var _win_n := 0
var _win_min := 10000.0
var _spike := 0
var _soak := false
var _phase := ""
var _phase_t := 0.0
var _walk_t := 0.0
var _heading := 0.0
var _session_t := 0.0
var _phase_sec := PHASE_SEC_DEFAULT
var _last_cpu := 0.0
var _last_gpu := 0.0
var _frames_mark := 0
var _ticks_mark := 0

static var bucket_usec: Dictionary = {}
## Longest single piece of work per bucket in the logging window, with what it was (e.g. the vegetation step):
## an average hides the one 40 ms step that is the hitch.
static var bucket_max: Dictionary = {}   # bucket -> [usec, label]
## The same, kept until a benchmark resets it (the tour reads it per stop; the log window clears bucket_max).
static var run_max: Dictionary = {}
var _over33 := 0
## Diagnostic switches. Empty means every subsystem runs as shipped. F5–F12 (overlay visible) flip these.
static var disabled_subsystems: Dictionary = {}

var _census := false
var _census_wait := 0.0
var _census_done := false
var _hooks: Dictionary = {}
var _hook_session: Node
var _flag_on: Dictionary = {}
var _census_line := ""


static func add_usec(bucket: StringName, usec: int) -> void:
	bucket_usec[bucket] = int(bucket_usec.get(bucket, 0)) + usec


static func add_max(bucket: StringName, usec: int, label: String = "") -> void:
	var cur: Array = bucket_max.get(bucket, [0, ""])
	if usec > int(cur[0]):
		bucket_max[bucket] = [usec, label]
	var run: Array = run_max.get(bucket, [0, ""])
	if usec > int(run[0]):
		run_max[bucket] = [usec, label]


static func is_off(id: StringName) -> bool:
	return bool(disabled_subsystems.get(id, false))


func _ready() -> void:
	_soak = OS.get_environment("PERF_SOAK") == "1"
	_census = OS.get_environment("PERF_CENSUS") == "1"
	var phase_env := OS.get_environment("PERF_PHASE_SEC")
	if phase_env.is_valid_float() and float(phase_env) >= 5.0:
		_phase_sec = float(phase_env)
	_on = OS.is_debug_build() or _soak or _census or OS.get_environment("PERF_LOG") == "1"
	if not _on:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var vp := get_viewport()
	if vp:
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	_build_overlay()
	# A census run must not rewrite the play log from a session that is already open.
	if not _census:
		_open_log()
	if _soak:
		call_deferred("_begin_soak")
	elif _census:
		call_deferred("_begin_census")


func _begin_soak() -> void:
	_phase = "boot"
	await get_tree().process_frame
	Game.new_game()


func _begin_census() -> void:
	_phase = "census"
	await get_tree().process_frame
	Game.new_game()


func _build_overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 128
	_layer.visible = false  # F3 opens the diagnostic overlay.
	add_child(_layer)
	_label = Label.new()
	_label.position = Vector2(12, 12)
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", Color(0.85, 0.95, 0.75))
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	_layer.add_child(_label)


func _open_log() -> void:
	if OS.get_environment("PERF_LOG") == "0":
		return  # a side run (a headless check, a test) must not truncate the log of a session being played
	var path := "user://perf_soak.csv" if _soak else "user://perf_log.csv"
	_log = FileAccess.open(path, FileAccess.WRITE)
	if _log == null:
		push_warning("Perf: cannot open %s" % path)
		return
	_log.store_line("t_sec,phase,fps,fps_avg,fps_min,cpu_ms,gpu_ms,script_ms,physics_ms,ram_mb,vram_mb,nodes,orphans,terrain_chunks,veg_chunks,npcs,animals,physics,draw_calls,primitives,spike,hour,sun_elev,buckets")


func _unhandled_input(event: InputEvent) -> void:
	if not _on:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key := event as InputEventKey
	if key.keycode == KEY_F3:
		_layer.visible = not _layer.visible
		get_viewport().set_input_as_handled()
		return
	# Toggles only while the overlay is up, so gameplay keys stay free.
	if _layer == null or not _layer.visible:
		return
	var id: StringName = &""
	if key.keycode == KEY_F5 and key.shift_pressed:
		id = &"terrain"
	elif key.keycode == KEY_F5:
		id = &"grass"
	elif key.keycode == KEY_F6:
		id = &"vegetation"
	elif key.keycode == KEY_F7:
		id = &"animals"
	elif key.keycode == KEY_F8:
		id = &"npcs"
	elif key.keycode == KEY_F9:
		id = &"birds"
	elif key.keycode == KEY_F10:
		id = &"far_forest"
	elif key.keycode == KEY_F11:
		id = &"shadows"
	elif key.keycode == KEY_F12:
		id = &"weather"
	if id == &"":
		return
	disabled_subsystems[id] = not is_off(id)
	print("Perf toggle %s %s" % [id, "OFF" if is_off(id) else "ON"])
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _on:
		return
	var fps := Engine.get_frames_per_second()
	_fps_sum += fps
	_fps_n += 1
	_fps_min = minf(_fps_min, fps)
	_win_sum += fps
	_win_n += 1
	_win_min = minf(_win_min, fps)
	if delta > 0.05:
		_spike += 1
	if delta > 0.0334:
		_over33 += 1
	_session_t += delta
	if _soak:
		_drive(delta)
	_tick_census(delta)
	_sync_flags()
	_log_t += delta
	if _log_t < LOG_STEP:
		_paint(fps, delta)
		return
	_log_t = 0.0
	_last_cpu = _cpu_ms()
	_last_gpu = _gpu_ms()
	var row := _sample(fps)
	_paint_row(row)
	if _log:
		_log.store_line(row)
		_log.flush()
	_win_sum = 0.0
	_win_n = 0
	_win_min = 10000.0
	_spike = 0


func _drive(delta: float) -> void:
	var session := _session()
	if session == null or session.player == null:
		return
	if _phase == "boot":
		_phase = "stationary"
		_phase_t = 0.0
		print("Perf soak: stationary for %.0f s" % _phase_sec)
	_phase_t += delta
	if _phase == "stationary" and _phase_t >= _phase_sec:
		_phase = "explore"
		_phase_t = 0.0
		_heading = 0.0
		print("Perf soak: explore for %.0f s" % _phase_sec)
	elif _phase == "explore" and _phase_t >= _phase_sec:
		_finish()
		return
	if _phase != "explore":
		return
	_walk_t -= delta
	if _walk_t > 0.0:
		return
	_walk_t = 1.5
	_heading += 0.45
	var p := session.player
	var step := Vector3(cos(_heading), 0.0, sin(_heading)) * 32.0
	var at := p.global_position + step
	var g: Vector3 = session.world.ground_point(at.x, at.z)
	p.global_position = g + Vector3.UP * 0.3
	p.velocity = Vector3.ZERO


func _finish() -> void:
	if _log:
		_log.flush()
		_log.close()
		_log = null
	print("Perf soak done: %s" % OS.get_user_data_dir())
	get_tree().quit()


func _session() -> GameSession:
	var n := get_tree().root.find_child("GameSession", true, false)
	return n as GameSession


func _sample(fps: float) -> String:
	var session := _session()
	var hour := 0.0
	var elev := 0.0
	var terrain := 0
	var veg := 0
	var npcs := 0
	var animals := 0
	var near_trees := 0
	var far_trees := 0
	if session and session.world:
		var w := session.world
		if w.day_night:
			hour = w.day_night.time_hours
			elev = w.day_night.sun_elevation()
		if w.terrain_lod:
			terrain = w.terrain_lod.loaded_chunk_count()
		var vegetation := w.find_child("Vegetation", true, false)
		if vegetation and vegetation.has_method("loaded_chunk_count"):
			veg = int(vegetation.loaded_chunk_count())
			near_trees = int(vegetation.get("trees_loaded")) if "trees_loaded" in vegetation else 0
		var far := w.find_child("FarForest", true, false)
		if far:
			far_trees = int(far.get("instances"))
		npcs = get_tree().get_nodes_in_group("npc").size()
		animals = get_tree().get_nodes_in_group("animal").size()
	var script_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var frames := maxi(Engine.get_process_frames() - _frames_mark, 1)
	_frames_mark = Engine.get_process_frames()
	var ticks := Engine.get_physics_frames() - _ticks_mark
	_ticks_mark = Engine.get_physics_frames()
	var parts: PackedStringArray = ["steps:%.2f" % (float(ticks) / float(frames))]
	parts.append("trees:%d" % near_trees)
	parts.append("far:%d" % far_trees)
	for k: StringName in bucket_usec:
		parts.append("%s:%.2f" % [k, float(bucket_usec[k]) / 1000.0 / float(frames)])
	bucket_usec.clear()
	for k: StringName in bucket_max:
		var m: Array = bucket_max[k]
		parts.append("%s_max:%.2f%s" % [k, float(m[0]) / 1000.0, ("(" + String(m[1]) + ")") if String(m[1]) != "" else ""])
	bucket_max.clear()
	parts.append("over33:%d" % _over33)
	_over33 = 0
	var ram := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	var vram := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var physics := int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var avg := _win_sum / maxf(_win_n, 1.0)
	var spike := 1 if _spike > 0 else 0
	return "%.1f,%s,%.0f,%.0f,%.0f,%.2f,%.2f,%.2f,%.2f,%.0f,%.0f,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.2f,%.3f,%s" % [
		_session_t, _phase if _phase != "" else "play", fps, avg, _win_min, _last_cpu, _last_gpu,
		script_ms, physics_ms, ram, vram, nodes, orphans, terrain, veg, npcs, animals, physics, draws, prims,
		spike, hour, elev, "|".join(parts)]


func _paint(fps: float, delta: float) -> void:
	if _label == null or not _layer.visible:
		return
	var ft := delta * 1000.0
	_label.text = "FPS %.0f   frame %.1f ms   avg %.0f   min %.0f\nCPU %.1f ms   GPU %.1f ms\n%s\n%s" % [
		fps, ft, _fps_sum / maxf(_fps_n, 1.0), _fps_min, _last_cpu, _last_gpu,
		_vsync_line(ft), _toggle_line()]


func _paint_row(row: String) -> void:
	if _label == null or not _layer.visible:
		return
	var p := row.split(",")
	if p.size() < 21:
		return
	var fps := float(p[2])
	var frame_ms := 1000.0 / maxf(fps, 0.001)
	var objects := int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	_label.text = "FPS %s   frame %.1f ms   avg %s   min %s\nCPU %s ms   GPU %s ms   script %s ms   physics %s ms\nRAM %s MB   VRAM %s MB\nnodes %s   orphans %s\nterrain %s   veg %s   npc %s   animals %s\nbodies %s   draws %s   tris %s   objects %d\n%s\n%s   t=%ss   hour %s\n%s\n%s" % [
		p[2], frame_ms, p[3], p[4], p[5], p[6], p[7], p[8], p[9], p[10], p[11], p[12],
		p[13], p[14], p[15], p[16], p[17], p[18], p[19], objects,
		_vsync_line(frame_ms), p[1], p[0], p[21],
		p[23] if p.size() > 23 else "", _toggle_line()]


func _tick_census(delta: float) -> void:
	if not _census or _census_done:
		return
	var session := _session()
	if session == null or session.player == null:
		if _session_t > 150.0:
			_dump_census("timeout before the world was ready")
		return
	_census_wait += delta
	if _census_wait >= 8.0 or _session_t > 150.0:
		_dump_census("ok")


func _dump_census(why: String) -> void:
	_census_done = true
	var text := "CENSUS %s headless=%s\n%s\nSAMPLE %s\n" % [
		why, DisplayServer.get_name() == "headless", _census_text(), _sample(Engine.get_frames_per_second())]
	print(text)
	var f := FileAccess.open("user://perf_census.txt", FileAccess.WRITE)
	if f:
		f.store_string(text)
		f.flush()
		f.close()
	get_tree().quit()


func _census_text() -> String:
	var lines: PackedStringArray = []
	lines.append("monitor_nodes %d orphans %d ram_mb %.0f" % [
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
	lines.append("ROOT")
	for row in _subtree_rows(get_tree().root):
		lines.append("  %s %d" % [row[1], row[0]])
	var session := _session()
	if session:
		lines.append("SESSION")
		for row in _subtree_rows(session):
			lines.append("  %s %d" % [row[1], row[0]])
		if session.world:
			lines.append("WORLD")
			for row in _subtree_rows(session.world):
				lines.append("  %s %d" % [row[1], row[0]])
	var stats := _walk_stats()
	lines.append("walked %d" % int(stats.n))
	lines.append("classes " + _top(stats.classes, 16))
	lines.append("scripts " + _top(stats.scripts, 16))
	return "\n".join(lines)


func _subtree_rows(node: Node) -> Array:
	var rows: Array = []
	for ch in node.get_children():
		rows.append([_count_subtree(ch), str(ch.name)])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
	return rows


func _count_subtree(node: Node) -> int:
	var n := 1
	var stack: Array = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		var kids := cur.get_children()
		n += kids.size()
		for i in kids.size():
			stack.append(kids[i])
	return n


func _walk_stats() -> Dictionary:
	var classes := {}
	var scripts := {}
	var n := 0
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		n += 1
		var c := node.get_class()
		classes[c] = int(classes.get(c, 0)) + 1
		var sc: Script = node.get_script() as Script
		if sc and sc.resource_path != "":
			var fn := sc.resource_path.get_file()
			scripts[fn] = int(scripts.get(fn, 0)) + 1
		var kids := node.get_children()
		for i in kids.size():
			stack.append(kids[i])
	return {"n": n, "classes": classes, "scripts": scripts}


func _top(d: Dictionary, k: int) -> String:
	var rows: Array = []
	for key in d.keys():
		rows.append([int(d[key]), str(key)])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
	var parts: PackedStringArray = []
	for i in mini(k, rows.size()):
		parts.append("%s=%d" % [rows[i][1], rows[i][0]])
	return " ".join(parts)


func _vsync_line(frame_ms: float) -> String:
	var mode := DisplayServer.window_get_vsync_mode()
	var name := "off"
	if mode == DisplayServer.VSYNC_ENABLED:
		name = "on"
	elif mode == DisplayServer.VSYNC_ADAPTIVE:
		name = "adaptive"
	elif mode == DisplayServer.VSYNC_MAILBOX:
		name = "mailbox"
	var hz := DisplayServer.screen_get_refresh_rate()
	var note := ""
	if mode != DisplayServer.VSYNC_DISABLED and hz >= 50.0 and frame_ms > (1000.0 / hz) * 1.2:
		note = "   frame over 1/%d, vsync holds the next refresh" % int(round(hz))
	return "vsync %s   refresh %.0f Hz%s" % [name, hz, note]


func _toggle_line() -> String:
	var off: PackedStringArray = []
	for id: StringName in [&"grass", &"vegetation", &"animals", &"npcs", &"birds", &"far_forest", &"shadows", &"weather", &"terrain"]:
		if is_off(id):
			off.append(String(id))
	var state := "all on" if off.is_empty() else "OFF " + ", ".join(off)
	return "F3 hide | F5 grass  F6 veg  F7 animals  F8 npc  F9 birds  F10 far  F11 shadows  F12 weather  Shift+F5 terrain\n%s%s" % [
		state, "" if _census_line == "" else "\n" + _census_line]


func _sync_flags() -> void:
	var session := _session()
	if session == null or session.world == null:
		return
	if session != _hook_session:
		_hook_session = session
		_hooks.clear()
		_flag_on.clear()
		var w := session.world
		_hooks = {
			&"grass": w.meadow_grass,
			&"vegetation": w.get_node_or_null("Vegetation"),
			&"birds": w.get_node_or_null("Birds"),
			&"far_forest": w.far_forest,
			&"weather": w.weather,
			&"terrain": w.terrain_lod,
		}
	for id: StringName in _hooks:
		var node: Node = _hooks[id]
		if node == null:
			continue
		var off := is_off(id)
		if bool(_flag_on.get(id, false)) == off:
			continue
		_flag_on[id] = off
		node.visible = not off
		if id != &"far_forest":
			node.set_process(not off)
	_sync_bodies(&"animals", &"animal")
	_sync_bodies(&"npcs", &"npc")


func _sync_bodies(id: StringName, group: StringName) -> void:
	var off := is_off(id)
	if bool(_flag_on.get(id, false)) == off:
		return
	_flag_on[id] = off
	for body in get_tree().get_nodes_in_group(group):
		if body.has_method("set_live"):
			body.set_live(not off)


func _cpu_ms() -> float:
	var vp := get_viewport()
	if vp == null:
		return Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	return RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid()) \
		+ RenderingServer.get_frame_setup_time_cpu()


func _gpu_ms() -> float:
	var vp := get_viewport()
	if vp == null:
		return 0.0
	return RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
