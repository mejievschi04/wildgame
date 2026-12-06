extends Node
## Persistent user settings (user://settings.cfg) + applying them to the engine.

signal changed(section: String, key: String)

const PATH := "user://settings.cfg"
const DEFAULTS := {
	"video": {"fullscreen": false, "vsync": true, "fov": 80.0, "render_scale": 0.77, "shadows": true, "max_fps": 0,
		"quality": 1, "water": 2, "aa": 2, "upscaler": 3,
		# per-feature overrides of the preset: -1 = as the preset says, else a level (see Settings.quality)
		"shadow_q": -1, "view_dist": -1, "veg_q": -1, "tex_q": -1, "gi": -1, "volfog": -1, "ssr": -1, "particles": -1,
		"dof": false, "grain": false, "dyn_res": true},
	"audio": {"master": 0.8, "music": 0.6, "ambience": 0.65, "sfx": 0.9},
	"gameplay": {
		"mouse_sensitivity": 1.0, "invert_y": false, "difficulty": 1, "toggle_sprint": false,
		"toggle_crouch": true, "day_length_min": 24.0, "language": "ru", "gore": true,
	},
	"accessibility": {"hud_scale": 1.0, "high_contrast": false, "reduce_motion": false, "subtitles": true},
}
const DIFFICULTY_MULT := [0.6, 1.0, 1.45]
## Graphics presets (video.quality): 0 low · 1 medium · 2 high · 3 ultra. A preset is a level for each feature
## below; every feature can also be set on its own (video.<key> >= 0 overrides the preset). Nothing here changes
## gameplay: ranges only decide what is drawn, never what exists or can be gathered.
## Defaults render at 77% and upscale with FSR 1.0 (spatial), anti-aliased by TAA: the forest's alpha-cut leaves make
## the game fill-rate bound, so fewer pixels is the biggest single win; render_scale 1.0 restores native. FSR2 is
## sharper in motion but measured 5.4 ms at 1080p on the reference GPU (vs. ~0 for FSR 1.0): an option, not the default.
## Upscaler values: 0 bilinear, 1 FSR2, 2 MetalFX, 3 FSR 1.0.
const QUALITY_LEVELS := 4
## shadow_q: the sun's shadow reach, atlas and cascades; soft = penumbra from the sun's disc (PCSS)
const SHADOW := [
	{"shadow_dist": 40.0, "shadow_atlas": 2048, "splits": 2, "soft": 0.0},
	{"shadow_dist": 65.0, "shadow_atlas": 2048, "splits": 2, "soft": 0.4},
	{"shadow_dist": 120.0, "shadow_atlas": 4096, "splits": 4, "soft": 0.5},
	{"shadow_dist": 170.0, "shadow_atlas": 4096, "splits": 4, "soft": 0.6},
]
## view_dist: undergrowth and loose props (fern_range), the painted forest on the horizon (far_end), and where a
## tree hands over from its detailed model to its LOD (tree_lod); lod_px = the screen error (pixels) the automatic
## mesh LOD may make (Godot's default is 1)
const VIEW := [
	{"fern_range": 40.0, "far_end": 700.0, "tree_lod": 26.0, "lod_px": 3.0},
	{"fern_range": 55.0, "far_end": 900.0, "tree_lod": 34.0, "lod_px": 2.0},
	{"fern_range": 80.0, "far_end": 1200.0, "tree_lod": 42.0, "lod_px": 1.0},
	{"fern_range": 105.0, "far_end": 1500.0, "tree_lod": 55.0, "lod_px": 0.75},
]
## veg_q: the GPU sward round the player (MeadowGrass level) and the short grass cards' reach
const VEG := [
	{"grass_level": 0, "grass_range": 24.0},
	{"grass_level": 1, "grass_range": 34.0},
	{"grass_level": 2, "grass_range": 50.0},
	{"grass_level": 3, "grass_range": 62.0},
]
## tex_q: mipmap bias (positive = blurrier, less bandwidth)
const TEX_BIAS := [1.0, 0.0, -0.2, -0.4]
## gi: 0 none · 1 SSAO · 2 SSAO + screen-space bounce (SSIL) · 3 SSAO + SSIL + SDFGI (heavy: an option, never a preset)
## Particles: a multiplier on every weather / air / fire emitter's count.
const PARTICLES := [0.4, 0.7, 1.0, 1.0]
## preset -> level of each feature. Medium has no SSAO: on the reference GPU it measured 3.7 ms of a ~27 ms frame;
## the materials' own occlusion (bark, terrain, crown and grass-root darkening) carries the contact shade there.
## Default AA is SMAA: TAA's motion-vector pass measured 3.3 ms more (TAA stays an option).
const PRESETS := [
	{"shadow_q": 0, "view_dist": 0, "veg_q": 0, "tex_q": 0, "gi": 0, "volfog": 0, "ssr": 0, "particles": 0},
	{"shadow_q": 1, "view_dist": 1, "veg_q": 1, "tex_q": 1, "gi": 0, "volfog": 0, "ssr": 0, "particles": 1},
	{"shadow_q": 2, "view_dist": 2, "veg_q": 2, "tex_q": 2, "gi": 1, "volfog": 1, "ssr": 0, "particles": 2},
	{"shadow_q": 3, "view_dist": 3, "veg_q": 3, "tex_q": 3, "gi": 2, "volfog": 1, "ssr": 1, "particles": 3},
]
const FEATURES := ["shadow_q", "view_dist", "veg_q", "tex_q", "gi", "volfog", "ssr", "particles"]
const AUDIO_BUSES := ["Music", "Ambience", "SFX"]

var _cfg := ConfigFile.new()


func _ready() -> void:
	_ensure_audio_buses()
	InputSetup.register_defaults()
	load_settings()
	apply_all()


func load_settings() -> void:
	_cfg = ConfigFile.new()
	_cfg.load(PATH)  # missing file is fine → defaults
	_migrate()
	var bindings: Dictionary = _cfg.get_value("controls", "bindings", {})
	for action: String in bindings.keys():
		var ev := InputSetup.deserialize(bindings[action])
		if ev != null and InputMap.has_action(action):
			InputSetup.rebind(StringName(action), ev)


## Settings files written before the 2026-12 graphics revision stored the old default AA (TAA, 3), which measured
## 3.3 ms more than SMAA at the same view. A file that still holds exactly that old default moves to the new one;
## any other choice the player made is kept. The revision is remembered with the next save.
func _migrate() -> void:
	if int(_cfg.get_value("video", "rev", 1)) >= 2:
		return
	if _cfg.has_section_key("video", "aa") and int(_cfg.get_value("video", "aa")) == 3:
		_cfg.erase_section_key("video", "aa")
	if _cfg.has_section_key("video", "upscaler") and int(_cfg.get_value("video", "upscaler")) == 1:
		_cfg.erase_section_key("video", "upscaler")  # FSR2, the old default: 5.4 ms; FSR 1.0 is the new one
	_cfg.set_value("video", "rev", 2)


func save_settings() -> void:
	var err := _cfg.save(PATH)
	if err != OK:
		push_warning("Settings: could not save (%s)" % error_string(err))


func get_value(section: String, key: String) -> Variant:
	var def: Variant = DEFAULTS.get(section, {}).get(key)
	return _cfg.get_value(section, key, def)


func set_value(section: String, key: String, value: Variant, persist: bool = true) -> void:
	_cfg.set_value(section, key, value)
	_apply(section, key)
	if persist:
		save_settings()
	changed.emit(section, key)
	Events.settings_applied.emit()


func set_binding(action: StringName, ev: InputEvent) -> void:
	InputSetup.rebind(action, ev)
	var bindings: Dictionary = _cfg.get_value("controls", "bindings", {})
	bindings[String(action)] = InputSetup.serialize(ev)
	_cfg.set_value("controls", "bindings", bindings)
	save_settings()
	changed.emit("controls", String(action))


func reset_bindings() -> void:
	InputSetup.register_defaults()
	if _cfg.has_section("controls"):
		_cfg.erase_section("controls")
	save_settings()
	changed.emit("controls", "")


## The preset's index, 0 low .. 3 ultra.
func quality_level() -> int:
	return clampi(int(get_value("video", "quality")), 0, QUALITY_LEVELS - 1)


## A feature's level: its own setting when set, else the preset's.
func feature(key: String) -> int:
	var own := int(get_value("video", key))
	if own >= 0:
		return own
	return int(PRESETS[quality_level()][key])


## Everything the renderer reads, resolved from the preset and the per-feature overrides.
func quality() -> Dictionary:
	var q := {}
	q.merge(SHADOW[clampi(feature("shadow_q"), 0, 3)])
	q.merge(VIEW[clampi(feature("view_dist"), 0, 3)])
	q.merge(VEG[clampi(feature("veg_q"), 0, 3)])
	var gi := clampi(feature("gi"), 0, 3)
	q["ssao"] = gi >= 1
	q["ssil"] = gi >= 2
	q["sdfgi"] = gi >= 3
	q["volfog"] = feature("volfog") >= 1
	q["ssr"] = feature("ssr") >= 1
	q["particles"] = float(PARTICLES[clampi(feature("particles"), 0, 3)])
	q["tex_bias"] = float(TEX_BIAS[clampi(feature("tex_q"), 0, 3)])
	return q


## Scales an emitter's count by the particles setting (never below one).
func particle_amount(n: int) -> int:
	return maxi(1, int(round(float(n) * float(quality().particles))))


func difficulty_mult() -> float:
	return DIFFICULTY_MULT[clampi(int(get_value("gameplay", "difficulty")), 0, 2)]


func apply_all() -> void:
	for section: String in DEFAULTS.keys():
		for key: String in DEFAULTS[section].keys():
			_apply(section, key)


func _apply(section: String, key: String) -> void:
	var v: Variant = get_value(section, key)
	match [section, key]:
		["video", "fullscreen"]:
			if DisplayServer.get_name() != "headless":
				DisplayServer.window_set_mode(
					DisplayServer.WINDOW_MODE_FULLSCREEN if v else DisplayServer.WINDOW_MODE_WINDOWED)
		["video", "vsync"]:
			DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if v else DisplayServer.VSYNC_DISABLED)
		["video", "render_scale"]:
			get_tree().root.scaling_3d_scale = clampf(float(v), 0.5, 1.0)
		["video", "aa"]:
			var vp := get_tree().root
			var mode := int(v)  # 0 off, 1 FXAA, 2 SMAA, 3 TAA, 4 MSAA 2x
			vp.use_taa = mode == 3 and int(get_value("video", "upscaler")) in [0, 3]  # FSR2/MetalFX do their own
			vp.msaa_3d = Viewport.MSAA_2X if mode == 4 else Viewport.MSAA_DISABLED
			vp.screen_space_aa = [Viewport.SCREEN_SPACE_AA_DISABLED, Viewport.SCREEN_SPACE_AA_FXAA,
				Viewport.SCREEN_SPACE_AA_SMAA, Viewport.SCREEN_SPACE_AA_DISABLED, Viewport.SCREEN_SPACE_AA_DISABLED][clampi(mode, 0, 4)]
		["video", "upscaler"]:
			get_tree().root.scaling_3d_mode = [Viewport.SCALING_3D_MODE_BILINEAR, Viewport.SCALING_3D_MODE_FSR2,
				Viewport.SCALING_3D_MODE_METALFX_TEMPORAL, Viewport.SCALING_3D_MODE_FSR][clampi(int(v), 0, 3)]
			_apply("video", "aa")
		["video", "tex_q"], ["video", "quality"], ["video", "view_dist"]:
			get_tree().root.texture_mipmap_bias = float(quality().tex_bias)
			get_tree().root.mesh_lod_threshold = float(quality().lod_px)
		["video", "max_fps"]:
			Engine.max_fps = int(v)
		["video", "water"]:
			RenderingServer.global_shader_parameter_set(&"water_quality", float(v))
		["audio", "master"]:
			_set_bus_volume("Master", float(v))
		["audio", "music"]:
			_set_bus_volume("Music", float(v))
		["audio", "ambience"]:
			_set_bus_volume("Ambience", float(v))
		["audio", "sfx"]:
			_set_bus_volume("SFX", float(v))
		["gameplay", "language"]:
			TranslationServer.set_locale(str(v))
		["accessibility", "hud_scale"]:
			get_tree().root.content_scale_factor = clampf(float(v), 0.75, 1.5)


func _set_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
		AudioServer.set_bus_mute(idx, linear <= 0.001)


func _ensure_audio_buses() -> void:
	for bus_name: String in AUDIO_BUSES:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
