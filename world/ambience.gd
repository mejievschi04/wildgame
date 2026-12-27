class_name Ambience
extends Node
## The valley around the listener: beds that follow the hour, the land and the weather (wind in the trees or over open
## grass, the birds of dawn and of day, crickets), and now and then one voice from far off: an owl, a raven, a kite,
## a branch. The music is in music.gd, the water in water_fx.gd, the rain in weather.gd.

## Linear loudness of each bed at its fullest (the recordings are all mastered alike).
const WIND := 0.42
const GRASS := 0.4
const BIRDS := 0.3
const DAWN := 0.36
const CRICKETS := 0.22
const FAR := Vector2(35.0, 80.0)  # m: how far off the single voices are
const REST := Vector2(18.0, 55.0)  # s between them

var day_night: DayNight
var world: ForestWorld
var _beds: Dictionary = {}  # name -> AudioStreamPlayer
var _gain: Dictionary = {}  # name -> what it is now, linear
var _far: AudioStreamPlayer3D
var _rest := 12.0
var _look := 0.0
var _open := 0.0  # 0 among trees .. 1 on open ground
var _cold := 0.0


func _ready() -> void:
	for n: StringName in [&"wind_loop", &"grass_wind_loop", &"birds_loop", &"dawn_birds_loop", &"crickets_loop"]:
		var p := AudioStreamPlayer.new()
		p.stream = Sfx.stream(n)
		p.bus = &"Ambience"
		p.volume_db = -80.0
		add_child(p)
		p.play(randf() * 20.0)
		_beds[n] = p
		_gain[n] = 0.0
	_far = AudioStreamPlayer3D.new()
	_far.bus = &"Ambience"
	_far.unit_size = 22.0
	_far.max_distance = 160.0
	_far.attenuation_filter_cutoff_hz = 5000.0
	add_child(_far)


func _process(delta: float) -> void:
	if day_night == null:
		return
	var sun := day_night.sun_elevation()
	var day := smoothstep(-0.1, 0.25, sun)
	var dawn := smoothstep(-0.12, 0.02, sun) * (1.0 - smoothstep(0.18, 0.42, sun)) if day_night.time_hours < 12.0 else 0.0
	_look -= delta
	if _look <= 0.0:
		_look = 0.7
		_read_land()
	var blow := 0.25
	var wet := 0.0
	if world and world.weather:
		blow = world.weather.wind
		wet = world.weather.rain
	# under the hill the outside fades (CaveAudio also dulls it); in the rain the small voices fall silent
	var out := 1.0 - 0.92 * day_night.underground
	var dry := (1.0 - smoothstep(0.05, 0.5, wet)) * (1.0 - 0.75 * _cold)
	var gust := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.00021) * sin(Time.get_ticks_msec() * 0.00013 + 1.0)
	var wind := lerpf(0.3, 1.0, clampf(blow, 0.0, 1.0)) * gust * out
	_mix(&"wind_loop", WIND * wind * (1.0 - 0.55 * _open), delta)
	_mix(&"grass_wind_loop", GRASS * wind * _open, delta)
	_mix(&"dawn_birds_loop", DAWN * dawn * dry * out * (1.0 - 0.5 * _open), delta)
	_mix(&"birds_loop", BIRDS * day * (1.0 - dawn) * dry * out * (1.0 - 0.45 * _open), delta)
	_mix(&"crickets_loop", CRICKETS * (1.0 - day) * dry * out, delta)
	_rest -= delta
	if _rest <= 0.0:
		_rest = randf_range(REST.x, REST.y)
		if out > 0.6 and wet < 0.3:
			_call_out(day)


func _mix(n: StringName, to: float, delta: float) -> void:
	var k: float = move_toward(_gain[n], to, delta * 0.12)
	_gain[n] = k
	(_beds[n] as AudioStreamPlayer).volume_db = linear_to_db(maxf(k, 0.0001))


func _read_land() -> void:
	var cam := get_viewport().get_camera_3d()
	if world == null or cam == null:
		return
	var p := cam.global_position
	_cold = ForestWorld.cold_at(p.x, p.z)
	_open = clampf(maxf(maxf(ForestWorld.steppe_at(p.x, p.z), _cold), ForestWorld.redrock_at(p.x, p.z)), 0.0, 1.0)


## One voice from somewhere out there. Never a wolf: a howl in this valley means wolves (see Wildlife).
func _call_out(day: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var who := &"far_branch"
	var roll := randf()
	if day < 0.35:
		if _open < 0.6 and roll < 0.75:
			who = &"far_owl"
	elif _open > 0.5 or _cold > 0.4:
		who = &"far_kite" if roll < 0.55 else &"far_raven"
	elif roll < 0.6:
		who = &"far_raven"
	elif roll < 0.75:
		who = &"far_kite"
	var s := Sfx.variant(who)
	if s == null:
		return
	var a := randf() * TAU
	var up := 4.0 if who == &"far_branch" else 14.0
	_far.stream = s
	_far.global_position = cam.global_position + Vector3(cos(a), 0.0, sin(a)) * randf_range(FAR.x, FAR.y) + Vector3.UP * up
	_far.volume_db = randf_range(-5.0, 0.0)
	_far.pitch_scale = randf_range(0.94, 1.05)
	_far.play()
