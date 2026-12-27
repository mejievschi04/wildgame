class_name DayNight
extends Node3D
## Time of day, sun/moon, sky and ambient temperature.
## 1 game day = day_length_sec simulated seconds (default 24 real minutes).

signal new_day(day: int)

const SUNRISE := 6.0
const SUNSET := 20.0
## Lunar cycle in game days (shortened so phases are noticeable) and where the game starts in it (waxing gibbous).
const LUNAR_DAYS := 8.0
const LUNAR_START := 0.35
const MOON_MAX_ELEV := 55.0
## Sky objects ride on a dome around the camera (inside its far plane).
const MOON_DIST := 13000.0  # beyond the border mountains (Backdrop), inside the camera far plane
const MOON_SIZE_DEG := 3.2
const STAR_DIST := 13200.0
const STAR_COUNT := 1800

var time_hours := 12.0
var day := 1
var day_length_sec := 1440.0
var frozen := false

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var environment: Environment
var sky_material: ShaderMaterial
var cloud_cover := 0.1  # set by Weather
## CaveSystem: how deep under the hill the camera is (0 under the sky … 1 deep in, smoothed), the eye's adaptation
## to the dark (exposure multiplier), and whether the room it is in has any opening to the sky in sight.
var underground := 0.0
var cave_exposure := 1.0
var _canopy := 0.0   # smoothed canopy over the camera: the eyes open in the wood's shade (update_visuals)
var cave_sees_sky := true
var _cloud_offset := Vector2.ZERO
var _moon_disc: MeshInstance3D
var _moon_mat: ShaderMaterial
var _stars: MeshInstance3D
var _stars_mat: ShaderMaterial
var _shadow_dist := 65.0
## Fog density without the valley's own mist: what the border mountains are seen through (Backdrop).
var air_density := 0.0012
## Smoothed climate of the air around the camera. The open valley is the base; these pull away from it.
var _b_ready := false
var _b_k := 0.0
var _b_day_top := Color(0.10, 0.28, 0.66)
var _b_day_hor := Color(0.50, 0.70, 0.93)
var _b_night_top := Color(0.05, 0.075, 0.17)
var _b_night_hor := Color(0.20, 0.26, 0.40)
var _b_fog := Color(0.45, 0.58, 0.78)
var _b_sun := Color(1.0, 0.97, 0.90)
var _b_sun_e := 1.0
var _b_fog_mul := 1.0
var _b_amb := 1.0
var _b_mist := 0.0
## The low air AtmosphereFX draws (air_veil.gdshader): shafts through the crowns and mist on the valley floor.
var ray_strength := 0.0
var ray_color := Color(1.0, 0.85, 0.6)
var mist_density := 0.0
var mist_color := Color(0.7, 0.76, 0.82)
var _paint_due := 0.1  # the first playing frame paints; after that, ten times a second
## Climate colours, built once. Weights are filled in per sample.
static var _looks: Array[Dictionary] = []


func _ready() -> void:
	sky_material = ShaderMaterial.new()
	sky_material.shader = preload("res://world/shaders/sky.gdshader")
	var cn := NoiseTexture2D.new()
	cn.width = 512
	cn.height = 512
	cn.seamless = true
	cn.generate_mipmaps = true
	var noise := FastNoiseLite.new()
	noise.seed = ForestWorld.SEED + 9
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	cn.noise = noise
	sky_material.set_shader_parameter("cloud_noise", cn)
	RenderingServer.global_shader_parameter_set(&"cloud_noise", cn)
	var sky := Sky.new()
	sky.sky_material = sky_material
	# The clouds drift every frame, so the sky's radiance (the ambient light and reflections it gives) would be
	# re-rendered and re-filtered every frame. Spread that over several frames at a smaller size: ambient sky light is
	# soft, and nobody can tell 128 from 256 in it.
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# A third of the shade's light is the ground and the leaves handing the sun back, not the blue sky (update_visuals
	# paints its colour). All sky, the woods went navy.
	environment.ambient_light_sky_contribution = 0.66
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.1
	# A little over neutral AgX. With the grade's own contrast on top, 1.36 still put the shade under a spruce and its
	# trunk at black; shade in daylight is lit by the whole sky and should read (a natural, not a crushed, image).
	environment.tonemap_agx_contrast = 1.24
	environment.ssao_enabled = true
	environment.ssao_radius = 1.0
	environment.ssao_intensity = 1.32
	environment.ssao_light_affect = 0.26  # contact shadows also in sunlight: grass roots, rocks and trunks sit in the ground
	environment.ssao_detail = 0.38
	# Bounced light stays off. SSAO is the one screen pass the quality preset turns on (medium and high).
	environment.ssil_enabled = false
	environment.ssil_radius = 4.0
	environment.ssil_intensity = 0.8
	environment.sdfgi_use_occlusion = true
	environment.sdfgi_cascades = 4
	environment.sdfgi_min_cell_size = 0.2
	environment.sdfgi_energy = 1.2  # light bounced off the sunlit ground and trunks fills the shade under a canopy
	# Film-like grade (as in Far Cry Primal / The Forest): warm sunlit highlights, near-neutral shade, olive greens.
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.06
	environment.adjustment_saturation = 1.03
	environment.adjustment_color_correction = _grade_lut()
	environment.volumetric_fog_enabled = true
	environment.volumetric_fog_density = 0.006
	environment.volumetric_fog_length = 140.0
	environment.volumetric_fog_anisotropy = 0.82  # forward scatter: shafts of light through the canopy toward the sun
	environment.volumetric_fog_ambient_inject = 0.12  # the shaft is the sun, not a white veil
	environment.volumetric_fog_sky_affect = 0.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.6
	environment.glow_bloom = 0.05
	environment.glow_hdr_threshold = 1.0  # sunlit snow, water glints and fire bloom softly
	environment.fog_enabled = true
	environment.fog_density = 0.006
	environment.fog_sky_affect = 0.35
	environment.fog_sun_scatter = 0.55  # the haze glows warm toward the sun
	environment.fog_aerial_perspective = 1.0  # distant hills dissolve into the sky colour: layers of depth
	# No height fog: Godot's ignores distance, so everything on the valley floor, even the hand in front of the eye,
	# was a quarter (at dusk half) haze. The valley mist is in fog_density (update_visuals), which grows with distance.
	environment.fog_height_density = 0.0
	var we := WorldEnvironment.new()
	_camera_attributes = CameraAttributesPractical.new()
	we.camera_attributes = _camera_attributes
	we.environment = environment
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.shadow_blur = 1.8   # soft, dappled canopy shade, not cut-out black
	sun.directional_shadow_blend_splits = true
	sun.light_angular_distance = 0.6
	add_child(sun)
	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.78, 0.84, 0.96)  # silver, not lamp-blue: the sky supplies the blue fill
	moon.shadow_enabled = false
	moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(moon)
	_build_night_sky()
	_apply_settings()
	Settings.changed.connect(func(_s: String, _k: String) -> void: _apply_settings())
	update_visuals()


## 3D colour-grading LUT (32³): split toning (shade a touch cool, highlights warm), and natural greens: real leaves are
## olive and rather dull, so a strong green is pulled toward yellow and loses some saturation.
static func _grade_lut(n := 32) -> ImageTexture3D:
	var layers: Array[Image] = []
	for b in n:
		var img := Image.create_empty(n, n, false, Image.FORMAT_RGB8)
		for g in n:
			for r in n:
				var c := Color(r / float(n - 1), g / float(n - 1), b / float(n - 1))
				var lum := c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
				var shadow := clampf(1.0 - lum * 2.2, 0.0, 1.0)
				var high := clampf((lum - 0.45) * 1.8, 0.0, 1.0)
				# (the tint fades out at black, or the darkest shade turns navy)
				var tint := shadow * clampf(lum * 8.0, 0.0, 1.0)
				c = Color(c.r - 0.008 * tint + 0.026 * high, c.g + 0.01 * high, c.b + 0.01 * tint - 0.03 * high)
				var greenness := clampf((c.g - maxf(c.r, c.b)) * 5.5, 0.0, 1.0)
				if greenness > 0.0:
					var h := c.h
					c = Color.from_hsv(lerpf(h, 0.225, 0.42 * greenness), c.s * (1.0 - 0.2 * greenness), c.v)
				img.set_pixel(r, g, Color(clampf(c.r, 0, 1), clampf(c.g, 0, 1), clampf(c.b, 0, 1)))
		layers.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, n, n, n, false, layers)
	return tex


## 0 night … 1 full sun, for systems that only matter in the dark (FireFX shadows).
static var daylight := 0.0
var _camera_attributes: CameraAttributesPractical
var _grain: CanvasLayer


## Optional depth of field (far ridges soften a little, never what you are looking at near by) and film grain.
func _apply_post() -> void:
	var dof := bool(Settings.get_value("video", "dof"))
	if _camera_attributes:
		_camera_attributes.dof_blur_far_enabled = dof
		_camera_attributes.dof_blur_far_distance = 180.0
		_camera_attributes.dof_blur_far_transition = 260.0
		_camera_attributes.dof_blur_amount = 0.05
	var grain := bool(Settings.get_value("video", "grain"))
	if grain and _grain == null and DisplayServer.get_name() != "headless":
		_grain = CanvasLayer.new()
		_grain.layer = 0  # over the 3D view, under the HUD (layer 1)
		var r := ColorRect.new()
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = preload("res://world/shaders/film_grain.gdshader")
		r.material = m
		_grain.add_child(r)
		add_child(_grain)
	if _grain:
		_grain.visible = grain


func _apply_settings() -> void:
	_apply_post()
	day_length_sec = maxf(float(Settings.get_value("gameplay", "day_length_min")), 4.0) * 60.0
	sun.shadow_enabled = bool(Settings.get_value("video", "shadows"))
	var q := Settings.quality()
	_shadow_dist = float(q.shadow_dist)
	sun.directional_shadow_max_distance = _shadow_dist
	RenderingServer.directional_shadow_atlas_set_size(int(q.shadow_atlas), true)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if int(q.splits) == 2 \
		else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	environment.volumetric_fog_enabled = q.volfog
	environment.ssao_enabled = q.ssao
	environment.ssil_enabled = bool(q.get("ssil", false))
	environment.sdfgi_enabled = bool(q.get("sdfgi", false))
	# Occlusion pass quality by preset: half resolution up to medium (most of the look for half the cost), full above.
	var lvl := Settings.quality_level()
	RenderingServer.environment_set_ssao_quality(
		[RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, RenderingServer.ENV_SSAO_QUALITY_LOW,
			RenderingServer.ENV_SSAO_QUALITY_MEDIUM, RenderingServer.ENV_SSAO_QUALITY_HIGH][lvl],
		lvl <= 1, 0.5, 2, 50.0, 300.0)
	environment.ssr_enabled = bool(q.get("ssr", false))
	environment.ssr_max_steps = 48
	environment.ssr_fade_in = 0.2
	environment.ssr_fade_out = 2.5
	environment.ssr_depth_tolerance = 0.4
	# a penumbra from the sun's disc on high / ultra: branch shadows sharp at the foot, soft further from it
	sun.light_angular_distance = float(q.get("soft", 0.0))


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"day_night", int(Time.get_ticks_usec() - t0))


func _process_work(delta: float) -> void:
	if not frozen:
		advance(delta)
	# The moon and the stars ride on the camera. Everything else (sun, fog, biome air) moves slowly.
	_follow_eye()
	if sky_material:
		sky_material.set_shader_parameter("cloud_offset", _cloud_offset)
	RenderingServer.global_shader_parameter_set(&"cloud_offset", _cloud_offset)
	_paint_due += delta
	if _paint_due < 0.1:
		return
	var step := _paint_due
	_paint_due = 0.0
	update_visuals(step)


func advance(sim_seconds: float) -> void:
	var w: Weather = get_parent().get("weather") if get_parent() else null
	var wd := w.wind_dir if w else Vector2(0.8, 0.6)
	_cloud_offset += wd * (0.002 + 0.006 * (w.wind if w else 0.2)) * minf(sim_seconds, 1.0)  # drifting with the wind
	time_hours += sim_seconds * 24.0 / day_length_sec
	while time_hours >= 24.0:
		time_hours -= 24.0
		day += 1
		DayPressure.enter(self)
		new_day.emit(day)
	if sim_seconds >= 1.0:  # a sleep skip: the sky should already be the morning on the next frame
		_paint_due = 0.1


## Simulated seconds until the given clock hour (always in the future, < 24 h).
func seconds_until(hour: float) -> float:
	var dh := fposmod(hour - time_hours, 24.0)
	return dh * day_length_sec / 24.0


func is_night() -> bool:
	return time_hours < SUNRISE - 0.5 or time_hours > SUNSET + 0.5


## Ambient air temperature (°C): ~16 at 15:00, ~-2 at 03:00 on day 1.
## Later nights sit lower. DayPressure.night_cold is 0 at 15:00.
func ambient_temperature() -> float:
	return 7.0 + 9.0 * cos((time_hours - 15.0) / 24.0 * TAU) - DayPressure.night_cold(day, time_hours)


## Position in the lunar cycle: 0 new, 0.5 full.
func moon_phase() -> float:
	return fposmod(LUNAR_START + ((day - 1) + time_hours / 24.0) / LUNAR_DAYS, 1.0)


## 0 at new moon, 1 at full moon.
func moon_fullness() -> float:
	return 0.5 - 0.5 * cos(moon_phase() * TAU)


## Fraction of the moon's arc: rises an hour before sunset, sets an hour after sunrise.
func _moon_t() -> float:
	var arc := 24.0 - (SUNSET - SUNRISE) + 2.0
	return fposmod(time_hours - (SUNSET - 1.0), 24.0) / arc


## -1..1, >0 while the moon is above the horizon.
func moon_elevation() -> float:
	var t := _moon_t()
	return sin(t * PI) if t <= 1.0 else -0.5


func moon_azimuth() -> float:
	return lerpf(100.0, -100.0, clampf(_moon_t(), 0.0, 1.0))


static func _sky_euler(elev: float, azimuth_deg: float) -> Vector3:
	return Vector3(deg_to_rad(-maxf(elev, -0.2) * MOON_MAX_ELEV), deg_to_rad(azimuth_deg), 0.0)


## Unit vector from the viewer towards the moon.
func moon_direction() -> Vector3:
	return Basis.from_euler(_sky_euler(moon_elevation(), moon_azimuth())) * Vector3(0, 0, 1)


## -1..1, >0 while the sun is above the horizon.
func sun_elevation() -> float:
	var t := (time_hours - SUNRISE) / (SUNSET - SUNRISE)
	if t >= 0.0 and t <= 1.0:
		return sin(t * PI)
	# Night: below horizon, deepest at midnight-ish.
	var night_len := 24.0 - (SUNSET - SUNRISE)
	var tn := fposmod(time_hours - SUNSET, 24.0) / night_len
	return -sin(tn * PI)


## Where the eye is. The climate maps are the same ones the ground uses.
func _view_xz() -> Vector2:
	if is_inside_tree():
		var cam := get_viewport().get_camera_3d()
		if cam:
			return Vector2(cam.global_position.x, cam.global_position.z)
	var world := get_parent()
	var player: Node = world.get("player") if world else null
	if player is Node3D:
		return Vector2((player as Node3D).global_position.x, (player as Node3D).global_position.z)
	return Vector2.ZERO


## Blend the local climate into the sky. Painted forest only fills what no other climate claims,
## so a jungle that is also wooded stays a jungle.
static func _biome_looks() -> Array[Dictionary]:
	if not _looks.is_empty():
		return _looks
	_looks = [
		{"day_top": Color(0.14, 0.34, 0.74), "day_hor": Color(0.68, 0.80, 0.94),
			"night_top": Color(0.03, 0.055, 0.16), "night_hor": Color(0.14, 0.22, 0.42), "fog": Color(0.62, 0.74, 0.90),
			"sun": Color(1.0, 0.97, 0.92), "sun_e": 0.94, "fog_mul": 0.42, "amb": 1.0, "mist": 0.0},
		{"day_top": Color(0.20, 0.38, 0.72), "day_hor": Color(0.78, 0.84, 0.90),
			"night_top": Color(0.04, 0.06, 0.15), "night_hor": Color(0.18, 0.24, 0.38), "fog": Color(0.74, 0.80, 0.88),
			"sun": Color(1.0, 0.97, 0.92), "sun_e": 0.96, "fog_mul": 0.3, "amb": 1.02, "mist": 0.0},
		{"day_top": Color(0.08, 0.22, 0.42), "day_hor": Color(0.42, 0.58, 0.50),
			"night_top": Color(0.02, 0.05, 0.09), "night_hor": Color(0.07, 0.12, 0.11), "fog": Color(0.36, 0.50, 0.42),
			"sun": Color(1.0, 0.90, 0.68), "sun_e": 0.86, "fog_mul": 1.65, "amb": 1.12, "mist": 0.016},
		{"day_top": Color(0.12, 0.16, 0.18), "day_hor": Color(0.44, 0.48, 0.36),
			"night_top": Color(0.02, 0.035, 0.04), "night_hor": Color(0.08, 0.11, 0.08), "fog": Color(0.34, 0.40, 0.30),
			"sun": Color(0.82, 0.86, 0.72), "sun_e": 0.76, "fog_mul": 2.6, "amb": 1.22, "mist": 0.04},
		{"day_top": Color(0.22, 0.38, 0.64), "day_hor": Color(0.84, 0.72, 0.50),
			"night_top": Color(0.06, 0.05, 0.10), "night_hor": Color(0.28, 0.20, 0.16), "fog": Color(0.72, 0.64, 0.46),
			"sun": Color(1.0, 0.86, 0.64), "sun_e": 1.04, "fog_mul": 1.35, "amb": 0.92, "mist": 0.0},
		{"day_top": Color(0.12, 0.30, 0.70), "day_hor": Color(0.64, 0.72, 0.86),
			"night_top": Color(0.04, 0.05, 0.14), "night_hor": Color(0.20, 0.16, 0.22), "fog": Color(0.60, 0.58, 0.62),
			"sun": Color(1.0, 0.70, 0.42), "sun_e": 1.1, "fog_mul": 1.2, "amb": 0.86, "mist": 0.0},
		{"day_top": Color(0.24, 0.40, 0.68), "day_hor": Color(0.90, 0.82, 0.66),
			"night_top": Color(0.06, 0.05, 0.09), "night_hor": Color(0.30, 0.22, 0.16), "fog": Color(0.82, 0.74, 0.56),
			"sun": Color(1.0, 0.93, 0.78), "sun_e": 1.1, "fog_mul": 1.15, "amb": 0.9, "mist": 0.0},
		{"day_top": Color(0.07, 0.22, 0.46), "day_hor": Color(0.46, 0.64, 0.74),
			"night_top": Color(0.02, 0.04, 0.09), "night_hor": Color(0.08, 0.12, 0.16), "fog": Color(0.40, 0.52, 0.48),
			"sun": Color(0.96, 0.98, 0.88), "sun_e": 0.9, "fog_mul": 1.55, "amb": 1.1, "mist": 0.012},
	]
	return _looks


## How much canopy stands over the camera (0 open … 1 closed wood), read between the mask's 16 m texels.
func _canopy_at(p: Vector2) -> float:
	var mask: Image = get_parent().get("forest_mask") if get_parent() else null
	if mask == null:
		return 0.0
	var n := mask.get_width()
	var at := ((p / ForestWorld.SIZE + Vector2(0.5, 0.5)) * n - Vector2(0.5, 0.5)).clamp(Vector2.ZERO, Vector2.ONE * (n - 2))
	var x := int(at.x)
	var y := int(at.y)
	var top := lerpf(mask.get_pixel(x, y).r, mask.get_pixel(x + 1, y).r, at.x - x)
	return lerpf(top, lerpf(mask.get_pixel(x, y + 1).r, mask.get_pixel(x + 1, y + 1).r, at.x - x), at.y - y)


func _blend_biome(delta: float) -> void:
	var p := _view_xz()
	_canopy = lerpf(_canopy, smoothstep(0.15, 0.7, _canopy_at(p)), 1.0 if not _b_ready else 1.0 - exp(-delta * 0.9))
	var rows := _biome_looks()
	var weights: Array[float] = [
		ForestWorld.taiga_at(p.x, p.y), ForestWorld.tundra_at(p.x, p.y), ForestWorld.jungle_at(p.x, p.y),
		ForestWorld.swamp_at(p.x, p.y), ForestWorld.steppe_at(p.x, p.y), ForestWorld.redrock_at(p.x, p.y),
		ForestWorld.sand_at(p.x, p.y),
	]
	var sum := 0.0
	for w in weights:
		sum += w
	var woods := ForestWorld.painted_forest_at(p.x, p.y) * clampf(1.0 - sum, 0.0, 1.0)
	weights.append(woods if woods > 0.02 else 0.0)
	sum += weights[7]
	# 0.12 of the way per frame at 60 fps, so a slower refresh still arrives in the same moment.
	var f := 1.0 if not _b_ready else clampf(1.0 - pow(0.88, delta * 60.0), 0.0, 1.0)
	_b_ready = true
	if sum < 0.02:
		_b_k = lerpf(_b_k, 0.0, f)
		return
	var inv := 1.0 / sum
	var top := Color(0, 0, 0)
	var hor := Color(0, 0, 0)
	var ntop := Color(0, 0, 0)
	var nhor := Color(0, 0, 0)
	var fog := Color(0, 0, 0)
	var sun_c := Color(0, 0, 0)
	var sun_e := 0.0
	var fog_mul := 0.0
	var amb := 0.0
	var mist := 0.0
	for i in rows.size():
		var row: Dictionary = rows[i]
		var w := weights[i]
		if w <= 0.0:
			continue
		top += (row.day_top as Color) * w
		hor += (row.day_hor as Color) * w
		ntop += (row.night_top as Color) * w
		nhor += (row.night_hor as Color) * w
		fog += (row.fog as Color) * w
		sun_c += (row.sun as Color) * w
		sun_e += float(row.sun_e) * w
		fog_mul += float(row.fog_mul) * w
		amb += float(row.amb) * w
		mist += float(row.mist) * w
	_b_k = lerpf(_b_k, clampf(sum, 0.0, 1.0), f)
	_b_day_top = _b_day_top.lerp(top * inv, f)
	_b_day_hor = _b_day_hor.lerp(hor * inv, f)
	_b_night_top = _b_night_top.lerp(ntop * inv, f)
	_b_night_hor = _b_night_hor.lerp(nhor * inv, f)
	_b_fog = _b_fog.lerp(fog * inv, f)
	_b_sun = _b_sun.lerp(sun_c * inv, f)
	_b_sun_e = lerpf(_b_sun_e, sun_e * inv, f)
	_b_fog_mul = lerpf(_b_fog_mul, fog_mul * inv, f)
	_b_amb = lerpf(_b_amb, amb * inv, f)
	_b_mist = lerpf(_b_mist, mist * inv, f)


func update_visuals(step := 1.0) -> void:
	var w: Weather = get_parent().get("weather") if get_parent() else null
	var cloud := w.cloud if w else 0.0
	var fog_extra := w.fog_extra if w else 0.0
	var elev := sun_elevation()
	var t := clampf((time_hours - SUNRISE) / (SUNSET - SUNRISE), 0.0, 1.0)
	var elev_deg := maxf(elev, 0.02) * 62.0
	sun.rotation = Vector3(deg_to_rad(-elev_deg), deg_to_rad(lerpf(100.0, -100.0, t)), 0.0)
	var day_k := smoothstep(-0.08, 0.3, elev)  # 0 night … 1 day
	daylight = day_k * (1.0 - 0.6 * smoothstep(0.55, 0.95, cloud_cover))
	sun.visible = elev > -0.05
	# A low sun is still daylight, but its shadow map stretches across the whole forest and the frame dies
	# well before night. The light stays; the map shrinks, then switches off near the horizon.
	var shadow_k := smoothstep(0.12, 0.36, elev)
	sun.shadow_enabled = bool(Settings.get_value("video", "shadows")) and shadow_k > 0.08 and not PerfMonitor.is_off(&"shadows")
	# At grazing angles short cascades retain contact detail without rendering the entire valley.
	var reach := lerpf(minf(_shadow_dist, 72.0), _shadow_dist, smoothstep(0.35, 0.76, elev))
	sun.directional_shadow_max_distance = reach * maxf(shadow_k, 0.08)
	# Noon stays nearly white, so a meadow stays green. The gold arrives while the sun is still well up:
	# a long afternoon, not a flash at the horizon.
	sun.light_energy = lerpf(2.75, 2.05, clampf(elev, 0.0, 1.0)) * day_k * (1.0 - 0.75 * cloud)
	# Keep overcast lighting diffuse and give clear afternoons warmer highlights.
	var clear_light := smoothstep(0.08, 0.5, elev) * (1.0 - cloud)
	sun.light_energy *= 1.0 + 0.16 * clear_light
	var low_sun := smoothstep(0.85, 0.12, elev)
	var dawn_k := clampf(1.0 - absf(time_hours - 7.2) / 2.0, 0.0, 1.0)
	var murk := smoothstep(0.005, 0.016, fog_extra)  # fog weather: the sky goes with the land, no blue holes over it
	var sunlight := Color(1.0, 0.96, 0.90).lerp(Color(1.0, 0.91, 0.79), clear_light * 0.38)
	# Gold first, and the ember red only at the rim. Red from mid afternoon painted the whole ground one orange.
	# The morning sun is a paler gold than the evening's: washed air, not the dust of the day.
	sunlight = sunlight.lerp(Color(1.0, 0.74, 0.46), pow(low_sun, 1.35))
	sunlight = sunlight.lerp(Color(1.0, 0.50, 0.21), smoothstep(0.24, 0.02, elev) * (1.0 - 0.6 * dawn_k))
	sun.light_color = sunlight.lerp(Color(1.0, 0.86, 0.67), dawn_k * 0.6)
	sun.light_energy *= 1.0 - 0.55 * murk
	# Moon: crosses the sky through the night, light and brightness follow its phase.
	var m_elev := moon_elevation()
	var m_up := smoothstep(-0.02, 0.1, m_elev)
	var full := moon_fullness()
	moon.rotation = _sky_euler(m_elev, moon_azimuth())
	moon.visible = day_k < 0.6 and m_elev > 0.0
	moon.light_energy = (0.20 + 0.34 * full) * (1.0 - day_k) * m_up * (1.0 - 0.7 * cloud)
	_update_night_sky(day_k, cloud, m_elev, m_up)

	# Clear night: indigo overhead, a brighter blue-teal airglow on the horizon so ridges stay readable.
	var night_top := Color(0.05, 0.075, 0.17)
	var night_hor := Color(0.20, 0.26, 0.40)
	# Blue hour: deep cobalt overhead, a luminous blue horizon, and only a thin warmth while the sun is still at the rim.
	var blue := smoothstep(-0.55, -0.04, elev) * (1.0 - day_k)
	night_top = night_top.lerp(Color(0.07, 0.11, 0.26), blue * 0.85)
	var warm := smoothstep(-0.22, 0.04, elev)
	var blue_hor := Color(0.28, 0.36, 0.58).lerp(Color(0.75, 0.48, 0.32), warm * 0.35)
	night_hor = night_hor.lerp(blue_hor, blue)
	# Three stops, and they move with the clock. One pale blue from morning until late afternoon is a backdrop:
	# noon is deep overhead and luminous at the rim, morning has a rose edge, the afternoon warms from the
	# horizon up, and the zenith stays blue. Cobalt overhead and a saturated rim read as a poster.
	var noon := clampf(1.0 - absf(time_hours - 13.0) / 4.5, 0.0, 1.0) * day_k
	var morning_k := clampf(1.0 - absf(time_hours - 7.2) / 2.0, 0.0, 1.0) * day_k
	var afternoon := smoothstep(14.2, 18.6, time_hours) * (1.0 - smoothstep(19.5, 20.3, time_hours)) * day_k
	var day_top := Color(0.18, 0.36, 0.68)
	day_top = day_top.lerp(Color(0.11, 0.26, 0.55), noon * 0.7)
	day_top = day_top.lerp(Color(0.15, 0.28, 0.55), afternoon * 0.28)
	var day_mid := Color(0.40, 0.58, 0.82)
	day_mid = day_mid.lerp(Color(0.50, 0.68, 0.88), noon * 0.35)
	day_mid = day_mid.lerp(Color(0.66, 0.74, 0.82), morning_k * 0.5)
	# cream, not a saturated orange: orange against the blue zenith is what paints the mountains mauve
	day_mid = day_mid.lerp(Color(0.80, 0.72, 0.62), afternoon * 0.6)
	var day_hor := Color(0.72, 0.82, 0.92)
	day_hor = day_hor.lerp(Color(0.82, 0.88, 0.94), noon * 0.4)
	day_hor = day_hor.lerp(Color(0.95, 0.84, 0.70), morning_k * 0.6)
	day_hor = day_hor.lerp(Color(0.98, 0.66, 0.40), afternoon * 0.82)
	var gold := smoothstep(0.55, 0.04, elev) * day_k
	_blend_biome(step)
	var bk := _b_k
	# A climate tints the air. Replacing the hour with the biome's noon colour froze the sky, so sunset in the
	# woods was the same sky as midday.
	var air := bk * 0.42
	day_top = day_top.lerp(_b_day_top, air)
	day_mid = day_mid.lerp(_b_day_hor.lerp(_b_day_top, 0.4), air)
	day_hor = day_hor.lerp(_b_day_hor, air * 0.7)
	night_top = night_top.lerp(_b_night_top, bk * 0.45)
	night_hor = night_hor.lerp(_b_night_hor, bk * 0.55)
	sun.light_color = sun.light_color.lerp(_b_sun, bk * day_k * (1.0 - 0.75 * low_sun))
	sun.light_energy *= lerpf(1.0, _b_sun_e, bk)
	# Overcast: a flat grey lid, darker the heavier it hangs (rain cloud is slate, not white).
	var overcast := maxf(smoothstep(0.55, 0.95, cloud), murk * 0.9)
	day_top = day_top.lerp(Color(0.42, 0.45, 0.48), cloud * 0.8).lerp(Color(0.33, 0.35, 0.37), overcast * 0.9)
	day_mid = day_mid.lerp(Color(0.48, 0.50, 0.52), cloud * 0.75).lerp(Color(0.40, 0.42, 0.44), overcast * 0.85)
	day_hor = day_hor.lerp(Color(0.55, 0.57, 0.58), cloud * 0.8).lerp(Color(0.47, 0.49, 0.5), overcast * 0.9)
	sky_material.set_shader_parameter("overcast", overcast)
	sky_material.set_shader_parameter("cloud_lit", Color(1.0, 0.98, 0.94).lerp(Color(0.6, 0.62, 0.64), overcast))
	sun.shadow_opacity = lerpf(1.0, 0.35, overcast)  # under a lid of cloud the shadows go soft and faint
	sky_material.set_shader_parameter("top_color", night_top.lerp(day_top, day_k))
	var hor := night_hor.lerp(day_hor, day_k)
	var night_mid := night_top.lerp(night_hor, 0.42)
	sky_material.set_shader_parameter("mid_color", night_mid.lerp(day_mid, day_k))
	sky_material.set_shader_parameter("sun_warmth", clampf(afternoon * 0.8 + morning_k * 0.22 + gold * 0.4, 0.0, 1.0) * (1.0 - overcast))
	sky_material.set_shader_parameter("horizon_color", hor)
	# Away from a low sun the sky is the land's own shadow: slate blue. The haze takes the sky's colour by direction
	# (aerial perspective), so the cool side of the valley stays cool while the sun's side burns.
	var away := hor.lerp(Color(0.50, 0.58, 0.72), clampf(gold * 0.85 + afternoon * 0.35, 0.0, 0.9) * (1.0 - overcast))
	sky_material.set_shader_parameter("horizon_away", away)
	sky_material.set_shader_parameter("mid_away", night_mid.lerp(day_mid.lerp(day_top.lerp(away, 0.55), gold * (1.0 - overcast)), day_k))
	sky_material.set_shader_parameter("ground_horizon", hor.darkened(0.2))
	sky_material.set_shader_parameter("ground_bottom", Color(0.08, 0.09, 0.07).lerp(Color(0.2, 0.22, 0.17), day_k))
	sky_material.set_shader_parameter("energy", maxf(lerpf(0.78, 1.0, day_k), blue * 0.9))
	sky_material.set_shader_parameter("day", day_k)
	var moon_vis := full * m_up * (1.0 - day_k) * (1.0 - 0.85 * cloud)
	sky_material.set_shader_parameter("moon_dir", moon_direction())
	sky_material.set_shader_parameter("moon_glow", moon_vis)
	sky_material.set_shader_parameter("milky", (1.0 - day_k) * (1.0 - cloud) * (1.0 - 0.55 * full * m_up))
	# The sky and the projected cloud shadows share a 1500 m layer.
	var eye := get_viewport().get_camera_3d() if is_inside_tree() else null
	if eye:
		sky_material.set_shader_parameter("cloud_origin", Vector2(eye.global_position.x, eye.global_position.z) * (0.055 / 1500.0))
	sky_material.set_shader_parameter("cloud_cover", cloud_cover)
	sky_material.set_shader_parameter("cloud_offset", _cloud_offset)
	RenderingServer.global_shader_parameter_set(&"cloud_offset", _cloud_offset)
	RenderingServer.global_shader_parameter_set(&"cloud_cover", cloud_cover * smoothstep(0.0, 0.3, day_k))
	RenderingServer.global_shader_parameter_set(&"cloud_sun_dir", sun.global_transform.basis.z if sun.is_inside_tree() else Vector3.UP)
	# Overcast: the cloud undersides go a heavier grey.
	sky_material.set_shader_parameter("cloud_shade", Color(0.52, 0.58, 0.68).lerp(Color(0.42, 0.45, 0.5), cloud))
	# Overcast days lose the sun but gain sky light. Day fill is a step under the old 0.95, so shade under a crown
	# is the blue sky and the sunlit face stays warm. 0.62 by day put a spruce trunk at black.
	# Night keeps enough blue fill to tell a man from a trunk at twenty metres without a torch: 0.6 left it black.
	environment.ambient_light_energy = lerpf(1.7, 2.0, day_k) * (1.0 + 0.49 * cloud - 0.25 * overcast) * lerpf(1.0, _b_amb, _b_k)
	# the bounce: sunlit earth and grass by day, warmer with a low sun; a dim blue at night
	var bounce := Color(0.66, 0.63, 0.5).lerp(Color(0.64, 0.57, 0.54), low_sun * 0.6).lerp(Color(0.5, 0.52, 0.53), overcast)
	environment.ambient_light_color = Color(0.17, 0.22, 0.34).lerp(bounce, day_k)
	# Warm gold through a leaf when the sun is low, yellow-green at noon, gone at night and under a closed lid.
	var transmit := Color(0.58, 0.70, 0.26).lerp(Color(1.2, 0.55, 0.14), clampf(low_sun * 1.15, 0.0, 1.0))
	transmit *= day_k * (1.0 - 0.82 * overcast)
	RenderingServer.global_shader_parameter_set(&"canopy_transmit", Vector3(transmit.r, transmit.g, transmit.b))
	environment.glow_intensity = lerpf(0.4, 0.58, day_k) + gold * 0.2
	environment.glow_hdr_threshold = lerpf(1.02, 0.86, maxf(gold, low_sun * 0.4))
	# Distance takes the sky's blue (aerial perspective). Near sunset that far air warms with the low sun.
	# Aerial perspective: a distant ridge goes paler and greyer-blue (the air between lights it), toward the horizon's
	# milky blue, never toward the zenith's deep blue (that turned the ranges a saturated cobalt).
	var far_air := hor.lerp(Color(0.70, 0.73, 0.75), 0.6).lerp(Color(0.90, 0.74, 0.62), gold * 0.25)
	environment.fog_light_color = hor.lerp(far_air, 0.65 * day_k).lerp(_b_fog, _b_k * 0.4)
	environment.fog_sun_scatter = lerpf(0.27, 0.46, maxf(gold, low_sun * 0.75))
	# A warm fog painted across the sky (the old 0.35) turned the blue zenith mauve at the end of the day.
	# The haze stays on the land; the sky keeps its own gradient.
	environment.fog_sky_affect = lerpf(0.2, 0.05, clampf(afternoon * 0.85 + gold, 0.0, 1.0))
	environment.fog_sky_affect = lerpf(environment.fog_sky_affect, 0.9, murk)
	environment.fog_light_color = environment.fog_light_color.lerp(Color(0.66, 0.70, 0.73) * lerpf(0.16, 1.0, day_k), murk * 0.8)
	# The river takes the same sky as the ridges: blue in the body, the horizon on the glint.
	var zenith := night_top.lerp(day_top, day_k)
	var glint: Color = sun.light_color if elev > 0.02 else Color(0.78, 0.84, 0.96)
	RenderingServer.global_shader_parameter_set(&"water_zenith", Vector3(zenith.r, zenith.g, zenith.b))
	RenderingServer.global_shader_parameter_set(&"water_horizon", Vector3(hor.r, hor.g, hor.b))
	RenderingServer.global_shader_parameter_set(&"water_glint", Vector3(glint.r, glint.g, glint.b))
	RenderingServer.global_shader_parameter_set(&"water_moon_dir", moon_direction())
	# day: a light haze that layers the distance (near trees crisp, far ridges paling into blue), still kilometres
	# denser than before: the second range is already paler than the first, the far one almost sky (depth layers)
	# A clear night is the clearest air of the day: distant ridges stay as blue silhouettes. Cloud and weather still thicken it.
	environment.fog_density = (lerpf(0.00155, 0.00118, day_k) + 0.00032 * gold + 0.0004 * morning_k + fog_extra + cloud * 0.0015) * lerpf(1.0, _b_fog_mul, _b_k)
	# a snow storm in the north closes the horizon: the ridge, the sky and the ground become one white
	var blow := 0.0
	if w != null and w.rain > 0.35:
		var where := _view_xz()
		blow = w.rain * ForestWorld.cold_at(where.x, where.y)
	environment.fog_density += blow * 0.01
	environment.fog_light_color = environment.fog_light_color.lerp(Color(0.86, 0.89, 0.93), blow * 0.75)
	environment.volumetric_fog_albedo = Color(0.62, 0.74, 0.90).lerp(Color(1.0, 0.64, 0.30), clampf(gold * 0.8 + low_sun * 0.45, 0.0, 1.0)).lerp(_b_fog, _b_k * 0.3)
	# Shafts only while the sun is high. At a low angle the same pass walks every tree and is what stalls the evening.
	# The warm light after that is the leaf translucency and the sun-scatter in the valley mist, which are cheap.
	var want_shafts := bool(Settings.quality().volfog) and elev > 0.45
	environment.volumetric_fog_enabled = want_shafts
	environment.volumetric_fog_density = lerpf(0.0018, 0.0042, clampf(low_sun * 2.0, 0.0, 1.0)) * smoothstep(0.45, 0.56, elev)
	environment.volumetric_fog_length = lerpf(100.0, 140.0, smoothstep(0.45, 0.75, elev))
	environment.volumetric_fog_anisotropy = 0.86
	# Valley mist, thick at the ends of the day and in the wet climates. Not on the far ranges (air_density).
	var morning := clampf(1.0 - absf(time_hours - 6.5) / 3.0, 0.0, 1.0)
	var evening := clampf(1.0 - absf(time_hours - 20.0) / 2.5, 0.0, 1.0)
	air_density = environment.fog_density
	environment.fog_density += 0.0005 * morning + 0.0004 * evening * day_k + _b_mist * _b_k * 0.14
	# The low air. Shafts need a sun that is neither overhead nor behind cloud; the volumetric pass does its own at noon.
	ray_strength = smoothstep(0.0, 0.12, elev) * lerpf(1.0, 0.3, smoothstep(0.35, 0.85, elev)) * (1.0 - smoothstep(0.3, 0.8, cloud))
	ray_strength *= 0.55 * (0.4 if want_shafts else 1.0)
	ray_color = sun.light_color
	var soaked := w.ground_wet if w else 0.0
	mist_density = 0.0085 * morning + 0.003 * evening + 0.0018 * (1.0 - day_k) + 0.003 * soaked + 0.008 * murk + _b_mist * _b_k * 0.1
	mist_density *= 1.0 - underground
	var veil := hor.lerp(Color(0.66, 0.72, 0.78), 0.55 * day_k)
	mist_color = veil.lerp(environment.fog_light_color, maxf(murk, overcast)).darkened(0.35 * (1.0 - day_k))
	_apply_underground()


## Under the hill: the sky's light does not reach (ambient and reflections go), the sun only where an opening is in
## sight (the rock shader masks it per surface), the fog is still air lit by nothing, and the eyes open up.
func _apply_underground() -> void:
	var ug := underground
	# by day the eyes open in the shade of a wood, as they do in a cave; night and the open land keep their light
	# (over snow they do not: the sunlit patches between the spruces already light the wood, and burned out white)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var snowy := ForestWorld.cold_at(cam.global_position.x, cam.global_position.z) if cam else 0.0
	var shade_eyes := 1.0 + 0.5 * _canopy * daylight * (1.0 - ug) * (1.0 - 0.85 * snowy)
	if ug <= 0.001 and cave_exposure <= 1.001:
		environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		if _camera_attributes:
			_camera_attributes.exposure_multiplier = shade_eyes
		return
	# The cave rock takes the sky's ambient off itself where the bake says no sky is seen (its AO), and what stands in
	# a cave room (props, water, animals, hands, dust) sits in that room's dark interior probe (CaveDressing._darkness).
	# So the world's own ambient is cut only when no opening is in view: with a mouth or the shaft in sight the hillside
	# out there keeps all its daylight, and with the eyes opened to the dark it glares, as it does from a real cave.
	var cut := 0.0 if cave_sees_sky else ug
	environment.ambient_light_energy *= lerpf(1.0, 0.025, cut)
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED if cut > 0.6 else Environment.REFLECTION_SOURCE_SKY
	# the air in the cave is dark: no lit haze between the eye and the rock (the depth fog would glow sky-blue)
	environment.fog_density *= lerpf(1.0, 0.25, ug)
	environment.fog_light_color = environment.fog_light_color.lerp(Color(0.02, 0.02, 0.02), ug)
	environment.fog_sun_scatter *= 1.0 - ug
	if ug > 0.3:
		environment.volumetric_fog_enabled = false
	if not cave_sees_sky:
		sun.visible = false
		moon.visible = false
	if _camera_attributes:
		_camera_attributes.exposure_multiplier = maxf(cave_exposure, shade_eyes)

# ---------------------------------------------------------------- night sky

func _build_night_sky() -> void:
	_moon_mat = ShaderMaterial.new()
	_moon_mat.shader = preload("res://world/shaders/moon.gdshader")
	var quad := QuadMesh.new()
	var size := 2.0 * MOON_DIST * tan(deg_to_rad(MOON_SIZE_DEG * 0.5))
	quad.size = Vector2(size, size)
	_moon_disc = MeshInstance3D.new()
	_moon_disc.name = "MoonDisc"
	_moon_disc.mesh = quad
	_moon_disc.material_override = _moon_mat
	_moon_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_moon_disc.extra_cull_margin = 16384.0
	add_child(_moon_disc)
	# Stars: points on the upper dome, a few bright ones, most faint; slightly blue or warm.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	for i in STAR_COUNT:
		var d := Vector3(rng.randfn(), absf(rng.randfn()) + 0.05, rng.randfn()).normalized()
		verts.append(d * STAR_DIST)
		var warm := rng.randf()
		cols.append(Color(0.8 + 0.2 * warm, 0.85 + 0.1 * warm, 1.0 - 0.25 * warm, pow(rng.randf(), 3.0)))
		uvs.append(Vector2(rng.randf(), 0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays)
	mesh.custom_aabb = AABB(Vector3.ONE * -STAR_DIST, Vector3.ONE * STAR_DIST * 2.0)
	_stars_mat = ShaderMaterial.new()
	_stars_mat.shader = preload("res://world/shaders/stars.gdshader")
	_stars = MeshInstance3D.new()
	_stars.name = "Stars"
	_stars.mesh = mesh
	_stars.material_override = _stars_mat
	_stars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_stars)


## Keeps the moon and the stars glued to the eye. Their brightness is painted with the rest of the sky.
func _follow_eye() -> void:
	if _moon_disc == null or not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	_moon_disc.global_position = eye + moon_direction() * MOON_DIST
	_stars.global_position = eye


func _update_night_sky(day_k: float, cloud: float, m_elev: float, m_up: float) -> void:
	if _moon_disc == null:
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := cam.global_position if cam else Vector3.ZERO
	var dir := moon_direction()
	_moon_disc.global_position = eye + dir * MOON_DIST
	_moon_disc.visible = m_elev > -0.05
	_moon_mat.set_shader_parameter("phase", moon_phase())
	_moon_mat.set_shader_parameter("low", clampf(1.0 - m_elev, 0.0, 1.0))
	# A pale day moon when it lingers after sunrise; clouds veil it.
	_moon_mat.set_shader_parameter("visibility", m_up * lerpf(0.2, 1.0, 1.0 - day_k) * (1.0 - 0.8 * cloud))
	_stars.global_position = eye
	# Stars fade in after dusk, vanish under cloud, and wash out around a bright full moon.
	var night := (1.0 - smoothstep(0.0, 0.35, day_k)) * (1.0 - cloud) * (1.0 - 0.2 * moon_fullness() * m_up)
	_stars.visible = night > 0.01
	_stars_mat.set_shader_parameter("night", night)
