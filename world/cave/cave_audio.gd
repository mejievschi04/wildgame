class_name CaveAudio
extends Node
## How the underground sounds:
##  · reverb on the SFX bus (steps, blows, voices, the torch, the cave's own sources) shaped by the room the camera
##    is in (its size, how damp and how hard its walls are, from the bake's rooms_meta), eased from room to room;
##  · the world outside (wind, birds, rain on the Ambience bus) dulled and faded the deeper one goes;
##  · the cave's own sources (the fall, the stream, the sumps, drips, the draught in the mouths and the chimney,
##    bats): positional players for the nearest few in the rooms in earshot. A source in a room the camera's room
##    cannot see into is heard round the corner: quieter and muffled. Which rooms see which is baked (room PVS), so
##    there is no per-frame raycast per source.
## The sounds are synthesised (SoundSynth) on a worker thread the first time a cave loads; the user's recordings
## can replace them by name in Sfx (cave_waterfall, cave_stream, cave_sump, cave_drip, cave_wind, cave_bats).

const MAX_VOICES := 8
const LOOPS := [&"cave_waterfall", &"cave_stream", &"cave_sump", &"cave_wind", &"cave_wind_high"]
const SHOTS := [&"cave_drip", &"cave_bats"]
const RANGE := {&"waterfall": 55.0, &"stream": 26.0, &"sump": 18.0, &"drip": 14.0, &"wind": 30.0, &"wind_high": 40.0, &"bats": 25.0}
const GAIN := {&"waterfall": -2.0, &"stream": -8.0, &"sump": -12.0, &"drip": -14.0, &"wind": -14.0, &"wind_high": -16.0, &"bats": -18.0}

var system: CaveSystem
var _streams: Dictionary = {}
var _synth_task := -1
var _synth_out: Dictionary = {}
var _steps_out: Dictionary = {}  # footsteps synthesised with the rest, handed to Sfx
var _reverb: AudioEffectReverb
var _reverb_idx := -1
var _lowpass: AudioEffectLowPassFilter
var _lowpass_idx := -1
var _voices: Array[AudioStreamPlayer3D] = []
var _voice_src: Array = []        # per voice: the emitter dictionary it plays (or null)
var _shot_t: Array[float] = []
var _pick_t := 0.0
var _target := {"size": 0.3, "damp": 0.5, "wet": 0.0, "pre": 20.0}
var _cur := {"size": 0.3, "damp": 0.5, "wet": 0.0, "pre": 20.0}
var _amb_base := 0.0


func _ready() -> void:
	_bus_effects()
	for i in MAX_VOICES:
		var p := AudioStreamPlayer3D.new()
		p.bus = &"SFX"
		p.unit_size = 4.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.panning_strength = 0.8
		add_child(p)
		_voices.append(p)
		_voice_src.append(null)
		_shot_t.append(0.0)


func _bus_effects() -> void:
	var sfx := AudioServer.get_bus_index(&"SFX")
	if sfx >= 0:
		_reverb = AudioEffectReverb.new()
		_reverb.dry = 1.0
		_reverb.wet = 0.0
		_reverb.hipass = 0.15
		_reverb.spread = 0.8
		AudioServer.add_bus_effect(sfx, _reverb)
		_reverb_idx = AudioServer.get_bus_effect_count(sfx) - 1
		AudioServer.set_bus_effect_enabled(sfx, _reverb_idx, false)
	var amb := AudioServer.get_bus_index(&"Ambience")
	if amb >= 0:
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(amb, _lowpass)
		_lowpass_idx = AudioServer.get_bus_effect_count(amb) - 1
		AudioServer.set_bus_effect_enabled(amb, _lowpass_idx, false)


func _exit_tree() -> void:
	if _synth_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_synth_task)
	# take our effects off the shared buses again (a new session builds its own)
	var sfx := AudioServer.get_bus_index(&"SFX")
	if sfx >= 0 and _reverb_idx >= 0 and _reverb_idx < AudioServer.get_bus_effect_count(sfx) \
			and AudioServer.get_bus_effect(sfx, _reverb_idx) == _reverb:
		AudioServer.remove_bus_effect(sfx, _reverb_idx)
	var amb := AudioServer.get_bus_index(&"Ambience")
	if amb >= 0 and _lowpass_idx >= 0 and _lowpass_idx < AudioServer.get_bus_effect_count(amb) \
			and AudioServer.get_bus_effect(amb, _lowpass_idx) == _lowpass:
		AudioServer.remove_bus_effect(amb, _lowpass_idx)


## Footsteps on the cave's floors, four takes each (worker thread): bare rock a dry scuff and a knock, gravel a
## crunch of many small grains, mud a soft suck, sand a hiss.
static func _synth_steps() -> Dictionary:
	var out := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 120
	for kind: StringName in [&"step_stone", &"step_gravel", &"step_mud", &"step_sand"]:
		var takes: Array = []
		for k in 4:
			var sd := 130 + k * 7 + takes.size()
			var buf: PackedFloat32Array
			match kind:
				&"step_stone":
					buf = SoundSynth.noise(0.11, rng.randf_range(2600, 4200), 250.0, 0.001, 0.035, 0.7, sd)
					SoundSynth.mix(buf, SoundSynth.tone(0.06, rng.randf_range(150, 210), 110.0, 0.001, 0.022, 0.45))
				&"step_gravel":
					buf = SoundSynth.silence(0.18)
					for g in 14:
						SoundSynth.mix(buf, SoundSynth.noise(0.014, rng.randf_range(4500, 7500), 1100.0, 0.0005, 0.006,
								rng.randf_range(0.3, 0.8), sd * 31 + g), rng.randf_range(0.0, 0.14))
				&"step_mud":
					buf = SoundSynth.noise(0.22, rng.randf_range(550, 800), 60.0, 0.02, 0.09, 0.8, sd)
					SoundSynth.mix(buf, SoundSynth.tone(0.12, rng.randf_range(260, 340), 110.0, 0.015, 0.05, 0.3), 0.03)
				_:
					buf = SoundSynth.noise(0.16, rng.randf_range(2200, 3000), 380.0, 0.012, 0.07, 0.5, sd)
			takes.append(SoundSynth.to_stream(SoundSynth.normalize(buf, 0.8)))
		out[kind] = takes
	return out


## Synthesised placeholders (worker thread): no scene or server calls in here.
func _synth() -> void:
	var out := {}
	var rain := SoundSynth.noise(4.0, 2600.0, 110.0, 0.01, 1000.0, 0.7, 101)
	SoundSynth.mix(rain, SoundSynth.noise(4.0, 320.0, 30.0, 0.01, 1000.0, 0.8, 102))
	out[&"cave_waterfall"] = SoundSynth.to_stream(SoundSynth.make_loop(SoundSynth.normalize(rain, 0.8), 0.4), true)
	var babble := SoundSynth.noise(5.0, 1700.0, 260.0, 0.01, 1000.0, 0.8, 103)
	var slow := SoundSynth.noise(5.0, 6.0, 0.0, 0.01, 1000.0, 1.0, 104)
	for i in babble.size():
		babble[i] *= 0.45 + 2.5 * absf(slow[i])
	out[&"cave_stream"] = SoundSynth.to_stream(SoundSynth.make_loop(SoundSynth.normalize(babble, 0.7), 0.4), true)
	var sump := SoundSynth.noise(6.0, 420.0, 50.0, 0.01, 1000.0, 0.8, 105)
	var gl := SoundSynth.noise(6.0, 2.5, 0.0, 0.01, 1000.0, 1.0, 106)
	for i in sump.size():
		sump[i] *= 0.3 + 3.0 * maxf(gl[i], 0.0)
	out[&"cave_sump"] = SoundSynth.to_stream(SoundSynth.make_loop(SoundSynth.normalize(sump, 0.6), 0.5), true)
	var wind := SoundSynth.noise(7.0, 650.0, 70.0, 0.01, 1000.0, 0.8, 107)
	var swell := SoundSynth.noise(7.0, 0.8, 0.0, 0.01, 1000.0, 1.0, 108)
	for i in wind.size():
		wind[i] *= 0.4 + 4.0 * absf(swell[i])
	out[&"cave_wind"] = SoundSynth.to_stream(SoundSynth.make_loop(SoundSynth.normalize(wind, 0.6), 0.8), true)
	var high := SoundSynth.noise(7.0, 1500.0, 420.0, 0.01, 1000.0, 0.8, 109)
	for i in high.size():
		high[i] *= 0.3 + 4.0 * absf(swell[(i + 40000) % swell.size()])
	out[&"cave_wind_high"] = SoundSynth.to_stream(SoundSynth.make_loop(SoundSynth.normalize(high, 0.5), 0.8), true)
	var drip := SoundSynth.tone(0.22, 1500.0, 850.0, 0.0008, 0.045, 0.8, 0.2)
	SoundSynth.mix(drip, SoundSynth.noise(0.02, 5000.0, 1500.0, 0.0005, 0.006, 0.4, 110))
	out[&"cave_drip"] = SoundSynth.to_stream(SoundSynth.normalize(drip, 0.7))
	var bats := SoundSynth.silence(1.2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 111
	for k in 9:
		var f := rng.randf_range(5200.0, 7600.0)
		SoundSynth.mix(bats, SoundSynth.tone(0.035, f, f * 0.62, 0.002, 0.012, 0.5), rng.randf_range(0.0, 1.1))
	SoundSynth.mix(bats, SoundSynth.noise(1.2, 3000.0, 800.0, 0.2, 0.4, 0.15, 112))
	out[&"cave_bats"] = SoundSynth.to_stream(SoundSynth.normalize(bats, 0.5))
	_synth_out = out
	_steps_out = _synth_steps()


func _stream(name: StringName) -> AudioStream:
	if _streams.has(name):
		return _streams[name]
	var s: AudioStream = Sfx.stream(name)  # a recording, when there is one
	if s:
		_streams[name] = s
	return s


func _process(delta: float) -> void:
	if system == null:
		return
	var t0 := Time.get_ticks_usec()
	var cave := system.camera_cave()
	if _streams.is_empty() and _synth_task < 0:
		for c in system.caves:
			if c.is_loaded():
				_synth_task = WorkerThreadPool.add_task(_synth, false, "cave sounds")
				break
	if _synth_task >= 0 and WorkerThreadPool.is_task_completed(_synth_task):
		WorkerThreadPool.wait_for_task_completion(_synth_task)
		_synth_task = -1
		for k: StringName in _synth_out:
			if Sfx.stream(k) == null:
				_streams[k] = _synth_out[k]
		_synth_out = {}
		for k: StringName in _steps_out:
			Sfx.add_variants(k, _steps_out[k])
		_steps_out = {}
	_room_reverb(cave, delta)
	_outside(delta)
	_pick_t -= delta
	if _pick_t <= 0.0:
		_pick_t = 0.5
		_pick_sources()
	_shots(delta)
	PerfMonitor.add_usec(&"cave_audio", int(Time.get_ticks_usec() - t0))


## Reverb of the room the camera is in, eased in over a second (no jump at a doorway).
func _room_reverb(cave: UndergroundCave, delta: float) -> void:
	var ug := system.underground
	if cave and cave.camera_room() >= 0:
		var room: Dictionary = cave.rooms[cave.camera_room()]
		var rv: Array = room.get("reverb", [0.4, 0.4, 0.2])
		_target.size = float(rv[0])
		_target.damp = float(rv[1])
		_target.wet = float(rv[2]) * clampf(ug * 1.5 + 0.25, 0.0, 1.0)
		_target.pre = lerpf(15.0, 110.0, float(rv[0]))
	else:
		_target.wet = 0.0
	var k := clampf(delta * 1.5, 0.0, 1.0)
	for key: String in _cur:
		_cur[key] = lerpf(_cur[key], _target[key], k)
	if _reverb:
		var on: bool = _cur.wet > 0.01
		var sfx := AudioServer.get_bus_index(&"SFX")
		if sfx >= 0 and _reverb_idx >= 0 and _reverb_idx < AudioServer.get_bus_effect_count(sfx):
			AudioServer.set_bus_effect_enabled(sfx, _reverb_idx, on)
		_reverb.room_size = _cur.size
		_reverb.damping = _cur.damp
		_reverb.wet = _cur.wet
		_reverb.predelay_msec = _cur.pre
		_reverb.predelay_feedback = 0.25 + 0.3 * _cur.size


## The world outside heard from under the hill: muffled, then gone.
func _outside(_delta: float) -> void:
	var ug := system.underground
	if _lowpass == null:
		return
	var amb := AudioServer.get_bus_index(&"Ambience")
	if amb < 0 or _lowpass_idx < 0 or _lowpass_idx >= AudioServer.get_bus_effect_count(amb):
		return
	AudioServer.set_bus_effect_enabled(amb, _lowpass_idx, ug > 0.02)
	_lowpass.cutoff_hz = lerpf(18000.0, 380.0, pow(ug, 0.6))
	# the Ambience slider sets the bus volume; take the depth off on top of it through the filter's gain
	_lowpass.resonance = 0.5
	_lowpass.db = AudioEffectFilter.FILTER_24DB if ug > 0.5 else AudioEffectFilter.FILTER_12DB


## The nearest sources in earshot get the voices; the rest are silent.
func _pick_sources() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _streams.is_empty():
		return
	var at := cam.global_position
	var cands: Array = []
	for cave in system.caves:
		if not cave.is_loaded() or cave.distance_to(at) > 60.0:
			continue
		var cam_room := cave.camera_room()
		var pvs: Array = cave.rooms[cam_room].pvs if cam_room >= 0 else []
		for e: Dictionary in cave.meta.emitters:
			var kind := StringName(e.type)
			var p := Vector3(float(e.pos[0]), float(e.pos[1]), float(e.pos[2]))
			var d := p.distance_to(at)
			if d > float(RANGE.get(kind, 20.0)):
				continue
			var seen := cam_room < 0 or pvs.has(e.get("room", ""))
			if cam_room < 0 and not cave.camera_inside():
				seen = kind in [&"wind", &"wind_high"]  # from outside only the draught of the mouth carries
				if not seen and d > 12.0:
					continue
			cands.append([d * (1.0 if seen else 2.0), e, seen, p])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	cands = cands.slice(0, MAX_VOICES)
	# keep voices already on a chosen source; give free ones to the rest
	var wanted: Dictionary = {}
	for c: Array in cands:
		wanted[c[1]] = c
	for i in MAX_VOICES:
		var src: Variant = _voice_src[i]
		if src != null and not wanted.has(src):
			_voices[i].stop()
			_voice_src[i] = null
	for c: Array in cands:
		var e: Dictionary = c[1]
		var slot := _voice_src.find(e)
		if slot < 0:
			slot = _voice_src.find(null)
			if slot < 0:
				continue
			_voice_src[slot] = e
			var v := _voices[slot]
			var kind := StringName(e.type)
			v.global_position = c[3]
			v.max_distance = float(RANGE.get(kind, 20.0))
			v.unit_size = 2.0 if kind in [&"drip", &"bats", &"sump"] else 5.0
			var name := StringName("cave_" + String(kind))
			v.stream = _stream(name)
			v.pitch_scale = 1.0
			if name in LOOPS and v.stream:
				v.play(randf() * 2.0)
			_shot_t[slot] = randf_range(0.2, 2.0)
		var v := _voices[slot]
		var base := float(GAIN.get(StringName(e.type), -10.0))
		# heard round a corner: quieter, the highs lost in the rock
		v.volume_db = base + (0.0 if c[2] else -9.0)
		v.attenuation_filter_cutoff_hz = 9000.0 if c[2] else 900.0


## Drips and bats: one-shots at uneven intervals.
func _shots(delta: float) -> void:
	for i in MAX_VOICES:
		var e: Variant = _voice_src[i]
		if e == null:
			continue
		var kind := StringName((e as Dictionary).type)
		if kind != &"drip" and kind != &"bats":
			continue
		_shot_t[i] -= delta
		if _shot_t[i] > 0.0:
			continue
		var v := _voices[i]
		if kind == &"drip":
			v.stream = Sfx.variant(&"cave_drip")
		elif v.stream == null:
			v.stream = _stream(StringName("cave_" + String(kind)))
		v.pitch_scale = randf_range(0.8, 1.25)
		v.play()
		_shot_t[i] = randf_range(1.2, 4.5) if kind == &"drip" else randf_range(8.0, 25.0)
