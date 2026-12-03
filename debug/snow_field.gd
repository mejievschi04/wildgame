extends GameSession
## An interactive winter field. SNOW_BENCH_SECONDS drives the same walking loop on both builds.
const RIDGE_ROUTE := Vector2(500.0, -2960.0)
const CLEARING := Vector2(1060.0, -3170.0)
var field_origin := CLEARING
var _start_ms := 0
var _seconds := 0
var _next_sample := 1
var _report: FileAccess
var _leg := 0
var _stall := 0.0
var _travel := 0.0

func _ready() -> void:
	set_meta("no_focus_pause", true)
	super()
	_seconds = int(OS.get_environment("SNOW_BENCH_SECONDS"))
	field_origin = RIDGE_ROUTE if _seconds > 0 else CLEARING
	player.global_position = world.ground_point(field_origin.x,field_origin.y) + Vector3.UP * 0.2
	player.head.rotation.x = -0.35
	world.weather.set_state(&"storm", true)
	world.weather.state_left = 86400
	world.day_night.frozen = true
	world.wildlife.enabled = false
	for spec in [[&"wolf", Vector2(6,-3)], [&"mammoth", Vector2(13,-12) if _seconds > 0 else Vector2(7,-4)]]:
		var at: Vector2 = field_origin + spec[1]
		var beast := world.wildlife.spawn(spec[0], world.ground_point(at.x, at.y))
		beast.calm_until = 1e9
	_review_tracks.call_deferred()
	if _seconds > 0:
		_report = FileAccess.open(OS.get_environment("SNOW_BENCH_CSV"), FileAccess.WRITE)
		_report.store_line("seconds,fps,cpu_render_ms,gpu_render_ms,engine_ram_bytes,video_bytes,distance_m,contacts,tiles,history")
		_start_ms = Time.get_ticks_msec()

func _process(delta: float) -> void:
	# Keep this fixture's inventory and survival state out of normal autosaves.
	if not _report:
		return
	var elapsed := (Time.get_ticks_msec() - _start_ms) / 1000.0
	var goals := [Vector2(0,-8), Vector2(6,-8), Vector2(6,0), Vector2.ZERO]
	var offset: Vector2 = field_origin + goals[_leg] - Vector2(player.position.x, player.position.z)
	_stall = _stall+delta if player.get_real_velocity().length()<0.3 else 0.0
	if offset.length() < 1.2 or _stall > 1.0:
		_stall = 0
		_leg = (_leg + 1) % goals.size()
	player.rotation.y = atan2(-offset.x, -offset.y)
	Input.action_press("move_forward")
	player.stats.health = 100
	_travel += Vector2(player.get_real_velocity().x, player.get_real_velocity().z).length() * delta
	if elapsed >= _next_sample:
		_next_sample = int(elapsed) + 1
		_report.store_csv_line(PackedStringArray([str(elapsed),str(Engine.get_frames_per_second()),str(PerfMonitor._cpu_ms()),str(PerfMonitor._gpu_ms()),str(OS.get_static_memory_usage()),str(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)),str(_travel),str(world.snow.contacts if world.snow else 0),str(world.snow.active.size() if world.snow else 0),str(world.snow.history.size() if world.snow else 0)]))
		_report.flush()
	if elapsed >= _seconds:
		Input.action_release("move_forward")
		get_tree().quit()

## Opt-in captures of actual planted steps at grazing and overhead angles.
func _review_tracks() -> void:
	var folder := OS.get_environment("SNOW_REVIEW_DIR")
	if folder.is_empty() or not world.snow:
		return
	for i in 45:
		await get_tree().physics_frame
	var before := world.snow.contacts
	var start := player.global_position
	player.rotation.y = 0
	Input.action_press("move_forward")
	for i in 60:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	var along := player.global_position-start
	along.y = 0
	var mid := start + along*0.55
	mid = world.ground_point(mid.x,mid.z)
	var camera := Camera3D.new()
	camera.fov = 52
	add_child(camera)
	camera.current = true
	hud.hide()
	for layer: CanvasLayer in get_tree().root.find_children("*","CanvasLayer",true,false):
		layer.hide()
	for label: String in ["lateral","overhead"]:
		var offset := Vector3(1.4,0.60,0.65) if label=="lateral" else Vector3(0.2,2.8,0.35)
		camera.global_position = world.ground_point(mid.x+offset.x,mid.z+offset.z)+Vector3.UP*offset.y
		camera.look_at(mid+Vector3.UP*0.08)
		for i in 12:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(folder.path_join("snow_"+label+".png"))
	print("Snow review: ",world.snow.contacts-before," bone contacts, walked ",along.length()," m")
	get_tree().quit()
