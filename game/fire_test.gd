extends Node3D
## Fire test scene (scenes/fire_test.tscn): one or many fires on open ground, for looking at the fire up close and
## for measuring what fires cost. Runs on its own (no world, no player).
##
##   godot --path . res://scenes/fire_test.tscn -- [options]
##     --fire-view=close|mid|far|top   camera (default close: 2.6 m, at eye height)
##     --fire-hour=night|day|dusk      lighting (default night)
##     --fire-preset=campfire|torch|kiln|ceremonial|building
##     --fire-state=high|normal|low|igniting|dying|embers|wet|rain   (Campfire state; default normal)
##     --fire-wind=0..1                wind strength (default 0.3)
##     --fire-shot=out.png[:frames]    save a screenshot after `frames` frames (default 150) and quit
##     --fire-bench=1,10,30,100        benchmark: for each count, fires in a grid, camera orbiting; prints FPS,
##                                     frame time, draw calls, primitives, RAM, VRAM, LOD histogram, shadowed lights
##     --bench-seconds=20              seconds measured per count (after 3 s of warm-up)
##     --soak-minutes=20               then keep the last count running this long, sampling every 30 s
##
## Without --fire-bench a single fire burns at the origin and the keys 1-7 switch its state, R toggles rain,
## W wind, F/G cycle the camera views.

const VIEWS := {
	"close": [Vector3(0.0, 1.55, 2.6), Vector3(0, 0.45, 0)],
	"mid": [Vector3(4.0, 1.7, 9.0), Vector3(0, 0.8, 0)],
	"far": [Vector3(20.0, 4.0, 55.0), Vector3(0, 1.5, 0)],
	"top": [Vector3(0.4, 3.0, 0.9), Vector3(0, 0.2, 0)],
	"low": [Vector3(0.0, 0.6, 1.8), Vector3(0, 0.55, 0)],
}

var args := {}
var cam: Camera3D
var sun: DirectionalLight3D
var env: Environment
var weather: Weather
var fires: Array[Campfire] = []
var _frame := 0
var _shot_path := ""
var _shot_frames := 150
var _bench: Array = []
var _bench_i := -1
var _bench_t := 0.0
var _samples: Array = []
var _soak_left := 0.0
var _soak_t := 0.0
var _orbit := 0.0
var _view := "close"
var _out: Array[String] = []


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--") and "=" in a:
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1]
	_build_stage()
	_view = str(args.get("fire-view", "close"))
	_place_camera(_view)
	if args.has("fire-shot"):
		var s := str(args["fire-shot"]).rsplit(":", true, 1)
		_shot_path = s[0]
		if s.size() > 1 and s[1].is_valid_int():
			_shot_frames = int(s[1])
	if args.has("fire-bench"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)  # measure the real frame time
		Engine.max_fps = 0
		if args.has("fire-shadows"):
			FireManager.MAX_SHADOW_LIGHTS = int(args["fire-shadows"])
		for c in str(args["fire-bench"]).split(","):
			_bench.append(int(c))
		_soak_left = float(args.get("soak-minutes", "0")) * 60.0
		_next_bench()
	else:
		_spawn(1, str(args.get("fire-preset", "campfire")))
		_apply_state(str(args.get("fire-state", "normal")))


func _build_stage() -> void:
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-38, 35, 0)
	add_child(sun)
	var hour := str(args.get("fire-hour", "night"))
	match hour:
		"day":
			sun.light_energy = 1.4
			sm.sky_energy_multiplier = 1.0
			env.ambient_light_energy = 0.8
		"dusk":
			sun.light_energy = 0.35
			sun.light_color = Color(1.0, 0.6, 0.4)
			sun.rotation_degrees = Vector3(-6, 35, 0)
			sm.sky_energy_multiplier = 0.35
			env.ambient_light_energy = 0.3
		_:
			sun.light_energy = 0.03
			sun.light_color = Color(0.55, 0.65, 1.0)
			sm.sky_top_color = Color(0.01, 0.015, 0.03)
			sm.sky_horizon_color = Color(0.03, 0.035, 0.05)
			sm.ground_bottom_color = Color(0.0, 0.0, 0.0)
			sm.ground_horizon_color = Color(0.02, 0.02, 0.03)
			sm.sky_energy_multiplier = 0.3
			env.ambient_light_energy = 0.15
	# ground: mud with a few rocks and a log wall to catch the light and the shadows
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	var gm := Graybox.tex("Mud", Color(0.8, 0.78, 0.72), 1.0).duplicate() as StandardMaterial3D
	gm.uv1_scale = Vector3(120, 120, 1)
	ground.material_override = gm
	add_child(ground)
	for k in 6:
		var a := k * TAU / 6.0 + 0.4
		Graybox.part_mat(self, Graybox.sphere(0.35, 8), Graybox.tex("Rock"), Vector3(cos(a), 0.05, sin(a)) * 3.2, Vector3.ZERO, Vector3(1.2, 0.6, 1.0))
	Graybox.part_mat(self, Graybox.box(Vector3(4.0, 2.2, 0.3)), Graybox.tex("Log"), Vector3(0, 1.1, -3.0))
	weather = Weather.new()
	weather.name = "Weather"
	add_child(weather)
	weather.set_state(&"clear", true)
	weather.state_left = 1.0e9
	weather.wind = float(args.get("fire-wind", "0.3"))
	cam = Camera3D.new()
	cam.fov = 70.0
	add_child(cam)
	cam.current = true


func _place_camera(v: String) -> void:
	var e: Array = VIEWS.get(v, VIEWS["close"])
	cam.position = e[0]
	cam.look_at(e[1])


func _spawn(count: int, p: String) -> void:
	for f in fires:
		f.queue_free()
	fires.clear()
	var side := ceili(sqrt(float(count)))
	for i in count:
		var f: Campfire = load("res://world/campfire.gd").new()
		var at := Vector3.ZERO
		if count > 1:
			at = Vector3((i % side) - (side - 1) * 0.5, 0, floorf(float(i) / side) - (side - 1) * 0.5) * 9.0
		f.position = at
		f.fx_preset = StringName(p)
		if args.has("fire-nolight"):
			f.fx_light_off = true
		add_child(f)
		# benchmark fires are tended (never run out), so a long soak measures burning fires, not cooling coals
		f.load_state({"fuel": Campfire.MAX_FUEL * 0.4, "state": Campfire.FireState.BURNING_NORMAL, "ember_heat": 1.0, "eternal": _bench_i >= 0})
		fires.append(f)


func _apply_state(s: String) -> void:
	for f in fires:
		match s:
			"high":
				f.load_state({"fuel": Campfire.MAX_FUEL, "state": Campfire.FireState.BURNING_HIGH, "ember_heat": 1.0})
			"low":
				f.load_state({"fuel": 100.0, "state": Campfire.FireState.BURNING_LOW, "ember_heat": 0.8})
			"igniting":
				f.load_state({"fuel": 400.0, "state": Campfire.FireState.EXTINGUISHED})
				f.ignite()
			"dying":
				f.load_state({"fuel": 100.0, "state": Campfire.FireState.BURNING_LOW, "ember_heat": 1.0})
				f.extinguish()
			"embers":
				f.load_state({"fuel": 0.0, "state": Campfire.FireState.EMBERS, "ember_heat": 0.9})
			"wet":
				f.load_state({"fuel": 600.0, "state": Campfire.FireState.BURNING_NORMAL, "ember_heat": 1.0, "wetness": 0.8})
			"rain":
				weather.set_state(&"storm", true)
				weather.state_left = 1.0e9
			_:
				f.load_state({"fuel": 600.0, "state": Campfire.FireState.BURNING_NORMAL, "ember_heat": 1.0})


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed):
		return
	var k := (e as InputEventKey).keycode
	var states := ["igniting", "low", "normal", "high", "dying", "embers", "wet"]
	if k >= KEY_1 and k <= KEY_7:
		_apply_state(states[k - KEY_1])
	elif k == KEY_R:
		weather.set_state(&"clear" if weather.rain > 0.3 else &"storm", true)
	elif k == KEY_W:
		weather.wind = 0.0 if weather.wind > 0.5 else 1.0
	elif k == KEY_F or k == KEY_G:
		var keys := VIEWS.keys()
		_view = keys[(keys.find(_view) + (1 if k == KEY_F else -1) + keys.size()) % keys.size()]
		_place_camera(_view)


func _process(delta: float) -> void:
	_frame += 1
	if _shot_path != "" and _frame == _shot_frames:
		get_viewport().get_texture().get_image().save_png(_shot_path)
		print("FIRETEST shot ", _shot_path, " lod=", FireManager.lod_histogram(), " fires=", FireManager.fire_count())
		get_tree().quit()
	if _bench_i >= 0:
		_bench_step(delta)


# ---------------------------------------------------------------- benchmark

func _next_bench() -> void:
	_bench_i += 1
	if _bench_i >= _bench.size():
		if _soak_left > 0.0 and not _bench.is_empty():
			_bench_i = _bench.size() - 1  # stay on the last count
			_soak_t = 0.0
			_say("SOAK start: %d fires for %.0f min" % [fires.size(), _soak_left / 60.0])
			return
		_finish()
		return
	_spawn(_bench[_bench_i], str(args.get("fire-preset", "campfire")))
	_bench_t = 0.0
	_samples.clear()


func _bench_step(delta: float) -> void:
	# orbit at 14 m so the fires spread over the LOD levels as in play
	_orbit += delta * 0.15
	var r := 14.0 + 4.0 * float(_bench[_bench_i]) / 20.0
	cam.position = Vector3(cos(_orbit) * r, 2.2, sin(_orbit) * r)
	cam.look_at(Vector3(0, 0.6, 0))
	_bench_t += delta
	if _soak_left > 0.0 and _bench_i == _bench.size() - 1 and _bench_t > float(args.get("bench-seconds", "20")) + 3.0:
		_soak(delta)
		return
	if _bench_t < 3.0:
		return
	_samples.append(delta)
	if _bench_t >= float(args.get("bench-seconds", "20")) + 3.0:
		_report("BENCH", _bench[_bench_i])
		if not (_soak_left > 0.0 and _bench_i == _bench.size() - 1):
			_next_bench()


func _soak(delta: float) -> void:
	_samples.append(delta)
	_soak_t += delta
	_soak_left -= delta
	if _soak_t >= 30.0:
		_soak_t = 0.0
		_report("SOAK", fires.size())
		_samples.clear()
	if _soak_left <= 0.0:
		_finish()


func _report(tag: String, count: int) -> void:
	var n := _samples.size()
	if n == 0:
		return
	var sorted := _samples.duplicate()
	sorted.sort()
	var avg := 0.0
	for s: float in _samples:
		avg += s
	avg /= n
	var p99: float = sorted[mini(int(n * 0.99), n - 1)]
	var rs := RenderingServer
	var vp := get_viewport().get_viewport_rid()
	_say("%s fires=%d frames=%d avg_ms=%.2f fps=%.1f p99_ms=%.2f draw_calls=%d prims=%d objects=%d ram_mb=%.1f vram_mb=%.1f tex_mb=%.1f nodes=%d lod=%s shadowed=%d" % [
		tag, count, n, avg * 1000.0, 1.0 / avg, p99 * 1000.0,
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0,
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		str(FireManager.lod_histogram()), FireManager.shadowed_count()])
	if vp.is_valid():
		pass


func _say(s: String) -> void:
	print(s)
	_out.append(s)


func _finish() -> void:
	var path := str(args.get("bench-out", ""))
	if path != "":
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string("\n".join(_out) + "\n")
	_say("BENCH done")
	get_tree().quit()
