extends Node
## Sound service: imported assets with procedural fallbacks + pooled 2D/3D players on the SFX bus.
## Important sounds emit a caption for the subtitles accessibility option (GDD §12).

signal caption(text: String)

## The recordings: name -> SFX_<this>_<NN>.wav in AUDIO_DIR, every number that is there is a variant (one is picked at
## random, never the same twice running). All are mastered to a common loudness, so callers only set distance and mood.
const AUDIO_DIR := "res://assets/audio"
const FILES := {
	&"step_grass": "Step_Grass", &"step_leaves": "Step_Leaves", &"step_dirt": "Step_Dirt",
	&"step_gravel": "Step_Gravel", &"step_sand": "Step_Sand", &"step_mud": "Step_Mud", &"step_stone": "Step_Rock",
	&"step_snow": "Step_Snow", &"step_wood": "Step_Wood", &"step_water": "Step_Water", &"hit_club": "Hit_Club",
	&"hit_stab": "Hit_Stab", &"hit_axe": "Hit_Axe", &"hit_bone": "Hit_Bone", &"body_fall": "Body_Fall",
	&"parry": "Parry", &"whoosh": "Whoosh", &"whoosh_heavy": "Whoosh_Heavy", &"bow_draw": "Bow_Draw",
	&"bow_release": "Bow_Release", &"arrow_wood": "Arrow_Wood", &"arrow_ground": "Arrow_Ground",
	&"spear_ground": "Spear_Ground", &"axe_chop": "Axe_Chop", &"axe_glance": "Axe_Glance", &"chop": "Wood_Hit",
	&"branch_break": "Branch_Break", &"tree_creak": "Tree_Creak", &"tree_rush": "Tree_Rush",
	&"tree_landing": "Tree_Landing", &"stone_knock": "Stone_Knock", &"stone_break": "Stone_Break",
	&"rockslide": "Rockslide", &"dig": "Dig", &"rustle": "Rustle", &"pop": "Pickup", &"cloth": "Cloth",
	&"butcher": "Butcher", &"craft": "Craft_Wood", &"craft_stone": "Craft_Stone", &"craft_hide": "Craft_Hide",
	&"craft_fiber": "Craft_Fiber", &"place": "Place", &"build": "Build", &"dismantle": "Dismantle",
	&"collapse": "Collapse", &"door": "Door", &"tool_break": "Tool_Break", &"eat": "Eat", &"drink": "Drink",
	&"fire_ignite": "Fire_Ignite", &"fire_crackle": "Fire_Crackle", &"fire_hiss": "Fire_Hiss", &"hurt": "Hurt",
	&"hurt_woman": "Hurt_Woman", &"shout": "Shout", &"shout_woman": "Shout_Woman", &"death": "Death",
	&"death_woman": "Death_Woman", &"raid_cry": "Raid_Cry", &"raid_call": "Raid_Call",
	&"raid_chatter": "Raid_Chatter", &"raid_scream": "Raid_Scream", &"ui_click": "UI_Click",
	&"ui_open": "UI_Open", &"ui_craft": "UI_Craft", &"far_owl": "Far_Owl", &"far_raven": "Far_Raven",
	&"far_kite": "Far_Kite", &"far_branch": "Far_Branch", &"thunder": "Thunder", &"cave_drip": "Cave_Drip",
}
## Beds that go round without a seam: name -> AMB_<this>_Loop.wav. All at the same loudness; the game sets the mix.
const BEDS := {
	&"fire_loop": "Campfire", &"fire_hiss_loop": "Fire_Hiss", &"wind_loop": "Wind",
	&"grass_wind_loop": "Grass_Wind", &"birds_loop": "Birds", &"dawn_birds_loop": "Dawn_Birds",
	&"crickets_loop": "Crickets", &"rain_loop": "Rain", &"rain_leaves_loop": "Rain_Leaves",
	&"stream_loop": "Stream", &"river_loop": "River", &"waterfall_loop": "Waterfall",
	&"cave_waterfall": "Waterfall", &"cave_stream": "Cave_Stream", &"cave_sump": "Cave_Sump",
	&"cave_wind": "Cave_Wind", &"cave_wind_high": "Cave_Wind_High",
}
## Every sound the game may ask for by name (raider voices and the caves' own included).
static var NAMES: Array = FILES.keys() + BEDS.keys()
const CAPTIONS := {
	&"fire_ignite": "CAPTION_FIRE", &"tool_break": "CAPTION_TOOL_BREAK",
	&"collapse": "CAPTION_COLLAPSE", &"hurt": "CAPTION_HURT", &"door": "CAPTION_DOOR",
	&"tree_landing": "CAPTION_COLLAPSE",
}
## Animal voices: dropped into ANIMAL_DIR as <species>_<event>[_NN].(wav|ogg|mp3), e.g. wolf_howl_01.ogg,
## mammoth_stamp.wav; "any_<event>" serves every species without its own. Found at start-up, no code changes needed.
## Without a file nothing is heard, but the subtitle still says what the animal did (see play_animal).
const ANIMAL_DIR := "res://assets/audio/animals"
const ANIMAL_EVENTS := [&"howl", &"growl", &"roar", &"stamp", &"alarm", &"call", &"attack", &"hurt", &"death", &"eat", &"bite", &"strike", &"fall", &"step"]
## How far each event carries (m) and how loud it is — howls and roars are heard across a valley.
const ANIMAL_RANGE := {&"howl": 400.0, &"roar": 250.0, &"call": 90.0, &"alarm": 80.0, &"growl": 35.0, &"stamp": 45.0,
	&"attack": 40.0, &"hurt": 50.0, &"death": 50.0, &"eat": 15.0,
	&"bite": 30.0, &"strike": 40.0, &"fall": 45.0, &"step": 35.0}
## Events worth a subtitle (the quiet ones aren't).
const ANIMAL_CAPTIONED := [&"howl", &"roar", &"growl", &"stamp", &"alarm", &"call"]
const POOL_3D := 16
const POOL_2D := 6

var streams: Dictionary = {}
var _variants: Dictionary = {}
var _last_variant: Dictionary = {}
var _pool3d: Array[AudioStreamPlayer3D] = []
var _pool2d: Array[AudioStreamPlayer] = []
var _next3d := 0
var _next2d := 0
var animal_sounds: Dictionary = {}  # "wolf_howl" -> Array[AudioStream]


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var found: Dictionary = {}  # "Step_Grass" -> its files in order
	var listing := Array(ResourceLoader.list_directory(AUDIO_DIR))
	listing.sort()
	for f: String in listing:
		if f.begins_with("SFX_") and f.ends_with(".wav"):
			var key := f.get_basename().trim_prefix("SFX_")
			key = key.left(key.rfind("_"))
			if not found.has(key):
				found[key] = []
			found[key].append(AUDIO_DIR.path_join(f))
	for n: StringName in FILES:
		var loaded: Array = []
		for path: String in found.get(FILES[n], []):
			var st := load(path) as AudioStream
			if st:
				loaded.append(st)
		if loaded.is_empty():
			if n in SoundSynth.VOICE_NAMES:
				for k in 4:
					loaded.append(SoundSynth.to_stream(SoundSynth.build_voice(n, k)))
			else:
				loaded.append(SoundSynth.to_stream(SoundSynth.build(n)))
		streams[n] = loaded[0]
		_variants[n] = loaded
	for n: StringName in BEDS:
		var bed := load(AUDIO_DIR.path_join("AMB_%s_Loop.wav" % BEDS[n])) as AudioStreamWAV
		if bed == null:
			streams[n] = SoundSynth.to_stream(SoundSynth.build(n), true)
			continue
		bed.loop_mode = AudioStreamWAV.LOOP_FORWARD
		bed.loop_begin = 0
		# Imported WAVs may be compressed or stereo. The loop uses sample frames.
		bed.loop_end = roundi(bed.get_length() * bed.mix_rate)
		streams[n] = bed
	if AudioServer.get_bus_effect_count(0) == 0:  # a roar on top of a storm must not crack the speakers
		var ceiling := AudioEffectHardLimiter.new()
		ceiling.ceiling_db = -0.5
		AudioServer.add_bus_effect(0, ceiling)
	_load_animal_sounds()
	print_verbose("Sfx: prepared %d sounds in %d ms" % [streams.size(), Time.get_ticks_msec() - t0])
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = &"SFX"
		p.unit_size = 6.0
		p.max_distance = 45.0
		p.attenuation_filter_cutoff_hz = 9000.0
		add_child(p)
		_pool3d.append(p)
	for i in POOL_2D:
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		p.process_mode = Node.PROCESS_MODE_ALWAYS  # UI clicks while paused
		add_child(p)
		_pool2d.append(p)


func stream(name: StringName) -> AudioStream:
	return streams.get(name)


## One of a sound's takes, for a caller with a player of its own.
func variant(name: StringName) -> AudioStream:
	var takes: Array = _variants.get(name, [])
	return takes[randi() % takes.size()] if not takes.is_empty() else streams.get(name)


## Adds a sound made at run time (the caves synthesise theirs) with its variants; a recording already loaded under
## that name wins.
func add_variants(name: StringName, list: Array) -> void:
	if list.is_empty() or (streams.has(name) and _variants.has(name)):
		return
	streams[name] = list[0]
	_variants[name] = list


## Plays a one-shot. pos = null → 2D (UI / first-person); otherwise positional.
func play(name: StringName, pos: Variant = null, volume_db: float = 0.0, pitch_var: float = 0.08, pitch: float = 1.0) -> void:
	var s: AudioStream = streams.get(name)
	if s == null:
		return
	var choices: Array = _variants.get(name, [])
	if choices.size() > 1:
		var variant := randi_range(0, choices.size() - 1)
		if variant == int(_last_variant.get(name, -1)):
			variant = (variant + 1) % choices.size()
		_last_variant[name] = variant
		s = choices[variant]
	var pitched := pitch + randf_range(-pitch_var, pitch_var)
	if pos is Vector3:
		var p := _pool3d[_next3d]
		_next3d = (_next3d + 1) % POOL_3D
		p.max_distance = 45.0
		p.unit_size = 6.0
		p.stream = s
		p.global_position = pos
		p.volume_db = volume_db
		p.pitch_scale = pitched
		p.play()
	else:
		var p := _pool2d[_next2d]
		_next2d = (_next2d + 1) % POOL_2D
		p.stream = s
		p.volume_db = volume_db
		p.pitch_scale = pitched
		p.play()
	if CAPTIONS.has(name) and bool(Settings.get_value("accessibility", "subtitles")):
		caption.emit(Loc.t(CAPTIONS[name]))


func _load_animal_sounds() -> void:
	animal_sounds.clear()
	if not DirAccess.dir_exists_absolute(ANIMAL_DIR):
		return
	for f: String in ResourceLoader.list_directory(ANIMAL_DIR):
		if not (f.ends_with(".wav") or f.ends_with(".ogg") or f.ends_with(".mp3")):
			continue
		var key := animal_key(f)
		if key == "":
			continue
		var st := load(ANIMAL_DIR.path_join(f)) as AudioStream
		if st:
			if not animal_sounds.has(key):
				animal_sounds[key] = []
			animal_sounds[key].append(st)


## "wolf_howl_02.ogg" → "wolf_howl" (species + a known event; numbering and extension dropped), else "".
static func animal_key(file: String) -> String:
	var parts := file.get_basename().to_lower().split("_")
	for i in range(1, parts.size()):
		if StringName(parts[i]) in ANIMAL_EVENTS:
			return "_".join(parts.slice(0, i)) + "_" + parts[i]
	return ""


## What a weapon sounds like going into a body: a club thuds, an edge cuts, a point goes in, a fist is a dull slap.
static func body_hit(item: ItemData) -> StringName:
	if item == null or item.has_tag(&"blunt"):
		return &"hit_club"
	if item.has_tag(&"tool_axe"):
		return &"hit_axe"
	return &"hit_stab" if item.has_tag(&"spear") or item.has_tag(&"tool_knife") else &"hit_club"


## An animal makes a sound: a recorded variant if one was dropped in (species-specific, then "any_"), and a
## subtitle for the loud ones when the player is close enough to hear it.
func play_animal(species: StringName, event: StringName, pos: Vector3, volume_db: float = 0.0) -> void:
	var range: float = ANIMAL_RANGE.get(event, 40.0)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var dist := cam.global_position.distance_to(pos) if cam else 0.0
	if dist > range:
		return
	var list: Array = animal_sounds.get("%s_%s" % [species, event], [])
	var own := not list.is_empty()
	if list.is_empty():
		list = animal_sounds.get("any_%s" % event, [])
	if list.is_empty():
		list = _borrowed_voice(species, event)
	if list.is_empty() and IMPACT_STAND_IN.has(event):
		# no recording yet: a stand-in from the game's own sounds, lower for a heavier animal
		var st: Array = IMPACT_STAND_IN[event]
		var heavy := clampf(HitPhysics.species_mass(species) / 600.0, 0.0, 1.0)
		_play_pitched(StringName(st[0]), pos, volume_db + float(st[1]), lerpf(1.15, 0.7, heavy), range)
		return
	if not list.is_empty():
		var pitch := 1.0 + randf_range(-0.06, 0.06)
		if not own:
			var mass := HitPhysics.species_mass(species)
			pitch *= clampf(pow(180.0 / maxf(mass, 40.0), 0.35), 0.55, 1.35)
		var p := _pool3d[_next3d]
		_next3d = (_next3d + 1) % POOL_3D
		p.stream = list[randi() % list.size()]
		p.global_position = pos
		p.volume_db = volume_db
		p.max_distance = range
		p.unit_size = range * 0.12
		p.pitch_scale = pitch
		p.play()
	if event in ANIMAL_CAPTIONED and bool(Settings.get_value("accessibility", "subtitles")):
		caption.emit(Loc.t("CAPTION_ANIMAL", {"animal": Loc.t("ANIMAL_%s" % String(species).to_upper()),
			"sound": Loc.t("ANIMAL_SOUND_%s" % String(event).to_upper())}))


## Impact events with no recording fall back to these (stream, dB): drop <species>_bite / _strike / _fall / _step
## files into assets/audio/animals to replace them.
const IMPACT_STAND_IN := {&"bite": [&"hit_stab", -3.0], &"strike": [&"hit_club", 0.0], &"fall": [&"body_fall", 0.0],
	&"step": [&"step_dirt", 2.0]}
## A species with no file of its own borrows a relative's recording (pitched by body weight).
const VOICE_DONORS := {
	&"roar": [&"bear", &"lion", &"wolf"],
	&"growl": [&"bear", &"wolf", &"boar"],
	&"howl": [&"wolf"],
	&"stamp": [&"boar"],
	&"alarm": [&"deer", &"horse", &"megaloceros", &"roe", &"reindeer", &"fox"],
	&"call": [&"deer", &"horse", &"megaloceros", &"roe", &"reindeer", &"boar", &"fox"],
	&"attack": [&"bear", &"wolf", &"boar"],
	&"hurt": [&"deer", &"boar", &"horse", &"fox"],
	&"death": [&"deer", &"boar", &"fox"],
	&"eat": [&"boar", &"bear", &"wolf"],
}
const EVENT_BORROW := {&"eat": &"growl"}


func _borrowed_voice(species: StringName, event: StringName) -> Array:
	var heard: StringName = EVENT_BORROW.get(event, event)
	for donor: StringName in VOICE_DONORS.get(heard, []):
		if donor == species:
			continue
		var list: Array = animal_sounds.get("%s_%s" % [donor, heard], [])
		if not list.is_empty():
			return list
	return []


## A voice heard far off (raider calls carry through the forest): one of the variants, positional, long range.
## `voice_index` picks the same man again for the same raider (-1: any).
func play_voice(name: StringName, pos: Vector3, range: float, volume_db: float = 0.0, voice_index := -1,
		pitch := 1.0) -> void:
	var choices: Array = _variants.get(name, [])
	if choices.is_empty():
		return
	var s: AudioStream = choices[(voice_index if voice_index >= 0 else randi()) % choices.size()]
	var p := _pool3d[_next3d]
	_next3d = (_next3d + 1) % POOL_3D
	p.stream = s
	p.global_position = pos
	p.volume_db = volume_db
	p.max_distance = range
	p.unit_size = range * 0.16
	p.pitch_scale = pitch * (1.0 + randf_range(-0.05, 0.05))
	p.play()


func _play_pitched(name: StringName, pos: Vector3, volume_db: float, pitch: float, range: float) -> void:
	var s: AudioStream = streams.get(name)
	if s == null:
		return
	var p := _pool3d[_next3d]
	_next3d = (_next3d + 1) % POOL_3D
	p.stream = s
	p.global_position = pos
	p.volume_db = volume_db
	p.max_distance = range
	p.unit_size = range * 0.12
	p.pitch_scale = pitch * (1.0 + randf_range(-0.07, 0.07))
	p.play()


func play_snow_contact(index: int, pos: Vector3, volume: float, pitch: float) -> void:
	var samples: Array = _variants.get(&"step_snow", [])
	if samples.is_empty():
		return
	var p := _pool3d[_next3d]
	_next3d = (_next3d + 1) % POOL_3D
	p.stream = samples[mini(index,samples.size()-1)]
	p.global_position = pos
	p.volume_db = volume
	p.max_distance = 35
	p.unit_size = 4
	p.pitch_scale = pitch * randf_range(0.96,1.04)
	p.play()


func ui_click() -> void:
	play(&"ui_click", null, -6.0, 0.03)


## A positional looping player owned by the caller (e.g. campfire crackle).
func make_loop_3d(name: StringName, volume_db: float = 0.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = streams.get(name)
	p.bus = &"SFX"
	p.volume_db = volume_db
	p.unit_size = 4.0
	p.max_distance = 30.0
	return p
