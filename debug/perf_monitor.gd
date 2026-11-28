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
var _rows: Array[String] = []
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


static func add_usec(bucket: StringName, usec: int) -> void:
	bucket_usec[bucket] = int(bucket_usec.get(bucket, 0)) + usec


func _ready() -> void:
	_soak = OS.get_environment("PERF_SOAK") == "1"
	var phase_env := OS.get_environment("PERF_PHASE_SEC")
	if phase_env.is_valid_float() and float(phase_env) >= 5.0:
		_phase_sec = float(phase_env)
	_on = OS.is_debug_build() or _soak or OS.get_environment("PERF_LOG") == "1"
	if not _on:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var vp := get_viewport()
	if vp:
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	_build_overlay()
	_open_log()
	if _soak:
		call_deferred("_begin_soak")


func _begin_soak() -> void:
	_phase = "boot"
	await get_tree().process_frame
	Game.new_game(false)


func _build_overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 128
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
	var path := "user://perf_soak.csv" if _soak else "user://perf_log.csv"
	_log = FileAccess.open(path, FileAccess.WRITE)
	if _log == null:
		push_warning("Perf: cannot open %s" % path)
		return
	_log.store_line("t_sec,phase,fps,fps_avg,fps_min,cpu_ms,gpu_ms,script_ms,physics_ms,ram_mb,vram_mb,nodes,orphans,terrain_chunks,veg_chunks,npcs,animals,physics,draw_calls,primitives,spike,hour,sun_elev,buckets")


func _unhandled_input(event: InputEvent) -> void:
	if not _on:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		_layer.visible = not _layer.visible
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
	_session_t += delta
	if _soak:
		_drive(delta)
	_log_t += delta
	if _log_t < LOG_STEP:
		_paint(fps)
		return
	_log_t = 0.0
	_last_cpu = _cpu_ms()
	_last_gpu = _gpu_ms()
	var row := _sample(fps)
	_paint_row(row)
	if _log:
		_log.store_line(row)
		_log.flush()
	_rows.append(row)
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


func _paint(fps: float) -> void:
	if _label == null or not _layer.visible:
		return
	_label.text = "FPS %.0f  avg %.0f  min %.0f\nCPU %.1f ms  GPU %.1f ms\n%s" % [
		fps, _fps_sum / maxf(_fps_n, 1.0), _fps_min, _last_cpu, _last_gpu,
		"F3 hide  " + (_phase if _phase != "" else "")]


func _paint_row(row: String) -> void:
	if _label == null or not _layer.visible:
		return
	var p := row.split(",")
	if p.size() < 19:
		return
	_label.text = "FPS %s  avg %s  min %s\nCPU %s ms  GPU %s ms\nscript %s ms  physics %s ms\nRAM %s MB  VRAM %s MB\nnodes %s  orphans %s\nterrain %s  veg %s\nnpc %s  animals %s  bodies %s\ndraws %s  prims %s  spike %s\n%s  t=%ss  hour %s\n%s" % [
		p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9], p[10], p[11], p[12], p[13], p[14], p[15], p[16], p[17], p[18], p[19], p[20],
		p[1], p[0], p[21], p[23] if p.size() > 23 else ""]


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
