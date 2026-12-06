class_name DynamicResolution
extends Node
## Holds the frame rate by moving the internal 3D resolution (Settings video.dyn_res). The game is fill-rate
## bound (alpha-cut leaves, grass cards, the terrain splat): half the pixels saved ~9 ms of ~28 at the camp, so
## dropping resolution a little on a heavy view is the cheapest way to keep 60. It never goes above the player's
## own render scale, and never below FLOOR (with FSR2: about its "balanced" mode; a plain bilinear upscale
## blurs sooner, so its floor is higher).
##
## Every WINDOW seconds it compares the mean GPU time with the frame budget (vsync's refresh or max_fps):
## over 92 % of it -> a step down; under 72 % -> a smaller step up. Steps are small and the window is half a
## second, so a change is not seen as a pop.

const WINDOW := 0.5
const FLOOR_FSR2 := 0.58   # temporal upscalers (FSR2, MetalFX) rebuild detail from past frames
const FLOOR_FSR1 := 0.62   # FSR 1.0 sharpens one frame only
const FLOOR_BILINEAR := 0.72
const STEP_DOWN := 0.04
const STEP_UP := 0.02

var _t := 0.0
var _sum := 0.0
var _n := 0
var scale := -1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	Settings.changed.connect(func(s: String, _k: String) -> void:
		if s == "video":
			scale = -1.0)


func _enabled() -> bool:
	return bool(Settings.get_value("video", "dyn_res")) and DisplayServer.get_name() != "headless"


func _ceiling() -> float:
	return clampf(float(Settings.get_value("video", "render_scale")), 0.5, 1.0)


func _floor() -> float:
	var up := int(Settings.get_value("video", "upscaler"))
	var f := FLOOR_BILINEAR if up == 0 else (FLOOR_FSR1 if up == 3 else FLOOR_FSR2)
	return minf(f, _ceiling())


func _budget_ms() -> float:
	var fps := int(Settings.get_value("video", "max_fps"))
	if fps <= 0:
		fps = int(round(DisplayServer.screen_get_refresh_rate())) if DisplayServer.screen_get_refresh_rate() > 1.0 else 60
	return 1000.0 / float(clampi(fps, 30, 240))


func _process(delta: float) -> void:
	var root := get_tree().root
	if not _enabled():
		if scale >= 0.0:
			root.scaling_3d_scale = _ceiling()
			scale = -1.0
		return
	if scale < 0.0:
		scale = _ceiling()
		root.scaling_3d_scale = scale
	_sum += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	_n += 1
	_t += delta
	if _t < WINDOW:
		return
	var gpu := _sum / float(maxi(_n, 1))
	_t = 0.0
	_sum = 0.0
	_n = 0
	var budget := _budget_ms()
	var next := scale
	if gpu > budget * 0.92:
		next = maxf(scale - STEP_DOWN, _floor())
	elif gpu < budget * 0.72:
		next = minf(scale + STEP_UP, _ceiling())
	if not is_equal_approx(next, scale):
		scale = next
		root.scaling_3d_scale = scale


func _exit_tree() -> void:
	get_tree().root.scaling_3d_scale = _ceiling()  # the menus after a session get the player's own scale back
