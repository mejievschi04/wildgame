extends Node
## The opening of the valley, one beat at a time.
## First night: three fires catch on the far bank of the river Atek faces. A short while later the middle
## one goes out before the other two — the warning he remembers from Enar. At 05:30, if Atek is alive
## and the canopy he built is standing, chisel cuts lead inland from those pits to a hideout. Enar waits
## there with two survivors. The second thing he says is the pendant. A lit hearth and a
## meal make it the first camp. Then the ford: slip the prisoners out through the reeds, or clear the
## garrison and hold it. The night they come back is remembered by the save. After that choice closes,
## the sacred hearth: Kavor sees Atek and runs. Follow the tracks toward the fortress, or stay and relight it.
## That choice has a price at the next fight. The road puts a watch on the ridge you just found: stop them
## or they report it. The flame calls a night attack on the ruins, and the people who came out meet the first.
## After that fight, the Ash Gate stands further along the ridge. Clear it and hold the night, and the road
## stays yours. Miss the night and the garrison comes back. A warned fortress holds it with three.
## Past that gate, the Stone Depot feeds the fortress. A gate you kept has already thinned it. Hold the
## depot through the night and the stone stays. Miss the night and they haul it on.
## A freed post is where he comes to after a death. The one he still holds furthest along wins. Miss the
## night and that post is lost, so the next death returns him to the last one he kept, or to camp.
## Then Tharok's fortress. The gate, the stone and the people from the hearth change how many stand
## with him. When he falls, Kavor is there to be spared or ended. After that, Meyra's reed ford
## waits in the southern marsh. Clear the bank and she opens a channel through the reeds.
## The channel ends at the Isle of Remedies. The healer there puts bandages in your bag.
## Once the bandages are yours, Ossara's dry ford shows on the eastern steppe. Clear the bed and she pulls the stakes.
## Past that ford, the Wind Mound watches the grass. Take the watch and the signal fire goes out.
## Once that fire is out, Tavren's deer path shows in the deep forest. Clear the watch and the trees hide the way.
## Past that path, the Old Oak reveals a flank. Take the watch under it and a side way opens through the trees.
## Once that flank is open, Kharum's stone pass shows on the ridge. Clear the watch and the boulders roll aside.
## Once the pass is open, the cave mouth shows further along the ridge. Clear the watch and the slab slides aside.
## Once that mouth is open, the hunters' hall shows under the stone. Clear the watch and the hearth goes out.
## Once that hall is taken, the cave under it opens. Clear the fall and the bear's den is there.
## Kill the cave bear. Then the last choice: seal the way, or leave it open.
## Sealing it wins the valley. Leaving it loses the valley. The screen says which.

const Layout := preload("res://world/world_layout.gd")
const StoryPerson := preload("res://world/story_person.gd")
const LINES: PackedStringArray = ["ENAR_LINE_1", "ENAR_LINE_2", "ENAR_LINE_3"]
const WITNESS_LINES: PackedStringArray = ["WITNESS_LINE"]
const WOUNDED_LINES: PackedStringArray = ["WOUNDED_LINE"]
const MALE := "res://assets/models/humans/SK_Human_SapiensM.gltf"
const FEMALE := "res://assets/models/humans/SK_Human_SapiensF.gltf"
const FORD_ALONG := 120.0
const REED_GAP := 54.0
const COUNTER_WINDOW := 2.0
const PRISONER_LINES: PackedStringArray = ["PRISONER_LINE"]
const RESCUED_LINES: PackedStringArray = ["RESCUED_LINE"]
const WATCH_LINES: PackedStringArray = ["WATCH_LINE"]
const KAVOR_LINES: PackedStringArray = ["KAVOR_LINE"]
const KAVOR_FACE_LINES: PackedStringArray = ["KAVOR_FACE"]
const REED_LINES: PackedStringArray = ["REED_LINE"]
const HEALER_LINES: PackedStringArray = ["HEALER_LINE"]
const TRAP_LINES: PackedStringArray = ["TRAP_LINE"]
const MOUND_LINES: PackedStringArray = ["MOUND_LINE"]
const DEER_LINES: PackedStringArray = ["DEER_LINE"]
const OAK_LINES: PackedStringArray = ["OAK_LINE"]
const PASS_LINES: PackedStringArray = ["PASS_LINE"]
const MOUTH_LINES: PackedStringArray = ["MOUTH_LINE"]
const HALL_LINES: PackedStringArray = ["HALL_LINE"]
const CAVE_LINES: PackedStringArray = ["CAVE_LINE"]
const MARSH := Vector2(972.0, -1643.0)
const LAKE := Vector2(226.0, -537.0)
const STEPPE := Vector2(2575.0, -759.0)
const TAVREN := Vector2(-2343.0, -2834.0)
const KHARUM := Vector2(-1624.0, -906.0)
const SAVED_LINES: PackedStringArray = ["SAVED_LINE"]
static var SPAWN: Vector2 = Layout.point("player_camp")
const NIGHT := 20.5          # game hours on day 1, matching DayNight.is_night()
const MIDDLE_AFTER := 0.5   # game hours the three burn together (~30 s) before the middle dies
const DAWN := 29.5          # 05:30 on day 2, when the remaining two go to coals
const SPACING := 26.0
const IDS: Array[String] = ["signal_south", "signal_mid", "signal_north"]

## 0 waiting for night, 1 three fires, 2 middle out, 3 coals (the beat is over).
var stage := 0
## The morning cuts exist only if 05:30 found Atek alive under the canopy he built.
## Old saves, a death, and a morning with no canopy stay without them.
var trail := false
## 0 not seen, 1 the first cut, 2 the hideout the cuts lead to.
var found := 0
## How many of Enar's lines Atek has heard. The second is the pendant.
var heard := 0
## The witness has said who taught the signal. The wounded one has eaten. The hearth is burning.
## raised: fire, food and the shelter already standing. That is the first camp.
var told := false
var fed := false
var hearth := false
var raised := false
## "" still a choice, "extracted" prisoners out and Varkai keep the ford, "held" waiting for the night,
## "kept" the night was beaten, "lost" they took it back because Atek was not there.
var ford := ""
var counter_at := -1.0
## Where a death brings him while this post is his, taken before its hut flattens the bank.
var _ford_wake := Vector3.INF
var _ash_wake := Vector3.INF
var _depot_wake := Vector3.INF
## Hut id -> the wake taken the first time that hut went up this run. A hut's pad stays in the bake after a
## rewind removes the hut, so a later search would stand on the flattened ground.
static var _pad_wakes: Dictionary = {}
## "" hidden, "open" the cold hearth, "seen" Kavor is running, "route" the tracks were followed,
## "lit" the flame is back and the people came out of the ruins.
var flame := ""
## "" not opened, "wait" the next fight is still ahead, "road" the ridge watch was stopped,
## "hearth" the ruins were held, "lost" the window passed.
var price := ""
## Route: -1 until Atek is on the ridge, then the hour the watch was met. Lit: the coming night.
var price_at := -1.0
## "" hidden, "open" the garrison holds it, "held" waiting for their night, "kept" the night was beaten,
## "lost" they took the gate back.
var ash := ""
var ash_at := -1.0
## "" hidden, "open" the stone is watched, "held" waiting for the carriers, "kept" the stone stayed,
## "lost" they hauled it to the fortress.
var depot := ""
var depot_at := -1.0
## "" hidden, "open" Tharok holds it, "kavor" he has fallen, "spared" Kavor was exiled, "dead" Kavor was ended.
var fort := ""
## "" hidden, "open" Varkai still stand on the bank, "cleared" the reeds are open.
var channel := ""
## "" hidden, "open" the healer has not given the bundle, "kept" the bandages are in the bag.
var isle := ""
## "" hidden, "open" Varkai still stand in the dry bed, "cleared" the stakes are pulled.
var dry := ""
## "" hidden, "open" the signal still burns, "quiet" the watch is down and the fire is out.
var mound := ""
## "" hidden, "open" a watch stands on the deer path, "hidden" the trees cover the way.
var deer := ""
## "" hidden, "open" a watch stands under the oak, "flank" the side way is open.
var oak := ""
## "" hidden, "blocked" boulders close the pass, "open" the stones are aside.
var gap := ""
## "" hidden, "shut" a slab covers the mouth, "open" the side way into the rock is clear.
var mouth := ""
## "" hidden, "held" Kharum hold the first hall, "taken" the hearth is out.
var hall := ""
## "" hidden, "shut" a fall blocks the cave, "open" the way into the den is clear.
var cave := ""
## "" hidden, "den" the cave bear holds it, "down" the bear is dead.
var bear := ""
## "" hidden, "choice" the last words are waiting, "won" the valley is kept, "lost" the cave took it.
var ending := ""
## Mouse mode before the ending card took it, or -1 while the card is down.
var _ending_mouse := -1
var _ford_group: TribeGroup
var _price_group: TribeGroup
var _ash_group: TribeGroup
var _depot_group: TribeGroup
var _fort_group: TribeGroup
var _channel_group: TribeGroup
var _dry_group: TribeGroup
var _mound_group: TribeGroup
var _deer_group: TribeGroup
var _oak_group: TribeGroup
var _gap_group: TribeGroup
var _mouth_group: TribeGroup
var _hall_group: TribeGroup
var _cave_group: TribeGroup
var _den_group: TribeGroup
var world
var _prev_clock := -1.0
const MARK_SEE := 6.5
const HIDE_SEE := 8.0
const PRICE_WINDOW := 2.0
const PRICE_REACH := 46.0


func _process(_delta: float) -> void:
	tick()


func clock() -> float:
	var dn: DayNight = world.day_night
	return float(dn.day - 1) * 24.0 + dn.time_hours


func tick() -> void:
	if world == null or world.menu_mode or world.day_night == null or world.day_night.frozen:
		return
	var now := clock()
	var skip := _prev_clock >= 0.0 and now - _prev_clock > 0.25
	var before := stage
	if stage == 0 and now >= NIGHT:
		_ensure_fires()
		_set_burning(true)
		stage = 1
		world.add_journal("JOURNAL_SIGNAL")
	if stage == 1 and now >= NIGHT + MIDDLE_AFTER:
		_douse(IDS[1])
		stage = 2
		world.add_journal("JOURNAL_SIGNAL_MID")
	if stage == 2 and now >= DAWN:
		for id in IDS:
			_douse(id)
		stage = 3
		if _morning_earned():
			trail = true
	if trail:
		_spawn_trail()
		_notice()
		_mind_camp()
		_mind_ford()
		_mind_flame()
		_mind_price()
		_mind_ash()
		_mind_depot()
		_mind_fort()
		_mind_channel()
		_mind_isle()
		_mind_dry()
		_mind_mound()
		_mind_deer()
		_mind_oak()
		_mind_gap()
		_mind_mouth()
		_mind_hall()
		_mind_cave()
		_mind_bear()
		_mind_ending()
	_dress()
	if stage != before:
		_announce(before, skip)
	_prev_clock = now


func save_state() -> Dictionary:
	var d := {"stage": stage, "clock": clock(), "trail": trail, "found": found, "heard": heard,
		"told": told, "fed": fed, "hearth": hearth, "raised": raised,
		"ford": ford, "counter_at": counter_at, "flame": flame,
		"price": price, "price_at": price_at, "ash": ash, "ash_at": ash_at,
		"depot": depot, "depot_at": depot_at, "fort": fort, "channel": channel,
		"isle": isle, "dry": dry, "mound": mound, "deer": deer, "oak": oak, "gap": gap,
		"mouth": mouth, "hall": hall, "cave": cave, "bear": bear, "ending": ending}
	_store_wake(d, "ford_wake", _ford_wake)
	_store_wake(d, "ash_wake", _ash_wake)
	_store_wake(d, "depot_wake", _depot_wake)
	return d


## A save from before this beat has no entry. If its first night is already underway, leave that world
## alone. A new game never comes through here, so the fires still catch on schedule.
func load_state(d: Dictionary) -> void:
	if not d.has("stage"):
		if clock() >= NIGHT:
			stage = 3
		trail = false
		found = 0
		heard = 0
		told = false
		fed = false
		hearth = false
		raised = false
		ford = ""
		counter_at = -1.0
		_ford_wake = Vector3.INF
		_ash_wake = Vector3.INF
		_depot_wake = Vector3.INF
		flame = ""
		price = ""
		price_at = -1.0
		ash = ""
		ash_at = -1.0
		depot = ""
		depot_at = -1.0
		fort = ""
		channel = ""
		isle = ""
		dry = ""
		mound = ""
		deer = ""
		oak = ""
		gap = ""
		mouth = ""
		hall = ""
		cave = ""
		bear = ""
		ending = ""
		_prev_clock = clock()
		_clear_price()
		_clear_ash()
		_clear_depot()
		_clear_fort()
		_clear_channel()
		_clear_isle()
		_clear_dry()
		_clear_mound()
		_clear_deer()
		_clear_oak()
		_clear_gap()
		_clear_mouth()
		_clear_hall()
		_clear_cave()
		_clear_bear()
		_clear_ending()
		return
	stage = clampi(int(d.stage), 0, 3)
	trail = bool(d.get("trail", false))
	found = clampi(int(d.get("found", 0)), 0, 2)
	heard = clampi(int(d.get("heard", 0)), 0, LINES.size())
	told = bool(d.get("told", false))
	fed = bool(d.get("fed", false))
	hearth = bool(d.get("hearth", false))
	raised = bool(d.get("raised", false))
	ford = str(d.get("ford", ""))
	counter_at = float(d.get("counter_at", -1.0))
	_ford_wake = _unpack_wake(d, "ford_wake")
	_ash_wake = _unpack_wake(d, "ash_wake")
	_depot_wake = _unpack_wake(d, "depot_wake")
	flame = str(d.get("flame", ""))
	price = str(d.get("price", ""))
	price_at = float(d.get("price_at", -1.0))
	ash = str(d.get("ash", ""))
	ash_at = float(d.get("ash_at", -1.0))
	depot = str(d.get("depot", ""))
	depot_at = float(d.get("depot_at", -1.0))
	fort = str(d.get("fort", ""))
	channel = str(d.get("channel", ""))
	isle = str(d.get("isle", ""))
	dry = str(d.get("dry", ""))
	mound = str(d.get("mound", ""))
	deer = str(d.get("deer", ""))
	oak = str(d.get("oak", ""))
	gap = str(d.get("gap", ""))
	mouth = str(d.get("mouth", ""))
	hall = str(d.get("hall", ""))
	cave = str(d.get("cave", ""))
	bear = str(d.get("bear", ""))
	ending = str(d.get("ending", ""))
	_prev_clock = float(d.get("clock", clock()))
	if trail:
		_spawn_trail()
	if raised:
		_lay_ford()
	if not _ford_closed() or flame == "":
		_clear_flame()
	else:
		_lay_flame()
	if flame != "route" and flame != "lit":
		price = ""
		price_at = -1.0
	_clear_price()
	if not _price_settled():
		ash = ""
		ash_at = -1.0
	_clear_ash()
	if ash != "":
		_lay_ash()
	if not _ash_settled():
		depot = ""
		depot_at = -1.0
	_clear_depot()
	if depot != "":
		_lay_depot()
	if not _depot_settled():
		fort = ""
	_clear_fort()
	if fort != "":
		_lay_fort()
	if fort != "spared" and fort != "dead":
		channel = ""
	_clear_channel()
	if channel != "":
		_lay_channel()
	if channel != "cleared":
		isle = ""
	_clear_isle()
	if isle != "":
		_lay_isle()
	if isle != "kept":
		dry = ""
	_clear_dry()
	if dry != "":
		_lay_dry()
	if dry != "cleared":
		mound = ""
	_clear_mound()
	if mound != "":
		_lay_mound()
	if mound != "quiet":
		deer = ""
	_clear_deer()
	if deer != "":
		_lay_deer()
	if deer != "hidden":
		oak = ""
	_clear_oak()
	if oak != "":
		_lay_oak()
	if oak != "flank":
		gap = ""
	_clear_gap()
	if gap != "":
		_lay_gap()
	if gap != "open":
		mouth = ""
	_clear_mouth()
	if mouth != "":
		_lay_mouth()
	if mouth != "open":
		hall = ""
	_clear_hall()
	if hall != "":
		_lay_hall()
	if hall != "taken":
		cave = ""
	_clear_cave()
	if cave != "":
		_lay_cave()
	if cave != "open":
		bear = ""
	_clear_bear()
	if bear != "":
		_lay_bear()
	if bear != "down":
		ending = ""
	_clear_ending()
	if ending != "":
		_lay_ending()
	_dress()


## Where the open beat of the valley story stands, for the map; Vector2.INF when it has no place.
## Same order as HUD.story_line(), so the place always belongs to the line the player reads.
func objective_spot() -> Vector2:
	if stage == 1 or stage == 2:
		var fire := signal_fire("signal_mid")
		return Vector2(fire.global_position.x, fire.global_position.z) if fire else Vector2.INF
	if found == 1:
		return Vector2.INF  # he follows the cuts himself
	if found == 2 and heard < 3:
		var enar := get_node_or_null("enar") as Node3D
		return Vector2(enar.global_position.x, enar.global_position.z) if enar else Vector2.INF
	if heard >= 3 and not raised:
		return Vector2.INF  # the camp goes where he chooses
	if raised and ford == "" or ford == "held":
		return _ford_spot(0.0)
	if flame == "open" or flame == "seen":
		return _hearth_at()
	if price == "wait":
		return _price_spot()
	if ash == "open" or ash == "held":
		return _ash_spot()
	if depot == "open" or depot == "held":
		return _depot_spot()
	if fort == "open" or fort == "kavor":
		return _fort_spot()
	if channel == "open":
		return _channel_bank()
	if isle == "open":
		return _isle_spot()
	if dry == "open":
		return _dry_bank()
	if mound == "open":
		return _mound_spot()
	if deer == "open":
		return _deer_bank()
	if oak == "open":
		return _oak_spot()
	if gap == "blocked":
		return _gap_bank()
	if mouth == "shut":
		return _mouth_spot()
	if hall == "held":
		return _hall_spot()
	return Vector2.INF


func signal_fire(id: String) -> Campfire:
	if world == null or world.structures_root == null:
		return null
	return world.structures_root.get_node_or_null(id) as Campfire


func far_bank(dz: float) -> Vector2:
	var river := _nearest_river()
	var z := SPAWN.y + dz
	var rx := Layout.river_x(river, z)
	var toward := signf(rx - SPAWN.x)
	if toward == 0.0:
		toward = 1.0
	var x := rx + toward * 10.0
	for _i in 18:
		if _dry(x, z):
			return Vector2(x, z)
		x += toward * 2.0
	return Vector2(x, z)


func _nearest_river() -> Dictionary:
	var best: Dictionary = Layout.data.rivers[0]
	var best_d := INF
	for river: Dictionary in Layout.data.rivers:
		var d := absf(Layout.river_x(river, SPAWN.y) - SPAWN.x)
		if d < best_d:
			best = river
			best_d = d
	return best


func _dry(x: float, z: float) -> bool:
	if world.height_at(x, z) < 1.15 or world.water_distance(x, z) < 8.0:
		return false
	if world.normal_at(x, z).y < 0.7:
		return false
	return not world.in_cave_cut(x, z, 4.0)


func _ensure_fires() -> void:
	for i in IDS.size():
		if signal_fire(IDS[i]) != null:
			continue
		var shift := 0.0
		var at := Vector2.ZERO
		for attempt in 7:
			shift = [0.0, 5.0, -5.0, 9.0, -9.0, 14.0, -14.0][attempt]
			at = far_bank([-SPACING, 0.0, SPACING][i] + shift)
			if world.is_scatter_site_free(at.x, at.y, 1.5):
				break
		var pos: Vector3 = world.ground_point(at.x, at.y)
		world.spawn_structure(&"campfire", Transform3D(Basis(), pos), {
			"fuel": Campfire.MAX_FUEL, "lit": true, "eternal": true,
			"fx_preset": "ceremonial", "fx_size": 1.8,
		}, IDS[i])
		world._occupy(at.x, at.y, 1.8)


func _set_burning(on: bool) -> void:
	for id in IDS:
		var fire := signal_fire(id)
		if fire == null:
			continue
		if on:
			fire.eternal = true
			fire.fuel = Campfire.MAX_FUEL
			fire.ignite()
		else:
			_douse(id)


func _douse(id: String) -> void:
	var fire := signal_fire(id)
	if fire == null or (not fire.lit and fire.fuel <= 0.0):
		return
	fire.eternal = false
	fire.fuel = 0.0
	fire.extinguish()


func _dress() -> void:
	for id in IDS:
		var fire := signal_fire(id)
		if fire == null or fire.fx == null:
			continue
		fire.fx.lod_bias = 3.2
		fire.fx.light_scale = 1.6


## 05:30 opens the cuts once. Atek has to be alive, and the canopy has to be one he placed.
## The hideout this trail builds is not that canopy. A shelter raised after this sunrise is too late.
func _morning_earned() -> bool:
	return _atek_alive() and _player_canopy()


func _atek_alive() -> bool:
	var who: Node = world.player
	if who == null or not is_instance_valid(who):
		return false
	var stats = who.get("stats")
	if stats == null:
		return false
	return not bool(stats.dead)


func _player_canopy() -> bool:
	if world.structures_root == null:
		return false
	for node: Node in world.structures_root.get_children():
		var piece := node as BuildingPiece
		if piece == null or not piece.built or piece.piece_id != &"canopy":
			continue
		if ForestWorld.is_player_structure(piece.structure_id):
			return true
	return false


## Cuts on the morning he earned. The first sits beside the cold fires; each next one is close
## enough to see from the last, and they end at a shelter. Nothing is marked on the map.
func _spawn_trail() -> void:
	if get_node_or_null("chisel_0") == null:
		var pts := _trail_points()
		for i in pts.size():
			var here: Vector2 = pts[i]
			var there: Vector2 = pts[i + 1] if i + 1 < pts.size() else _hide_point(pts)
			var toward := there - here
			if toward.length() < 0.2:
				toward = Vector2(1, 0)
			_place_mark(i, here, toward.normalized())
		if world.structures_root.get_node_or_null("hide_canopy") == null:
			_place_hideout(pts)
	_place_people()


func trail_mark(i: int) -> Node3D:
	return get_node_or_null("chisel_%d" % i) as Node3D


func _place_mark(i: int, at: Vector2, toward: Vector2) -> void:
	var n := Node3D.new()
	n.name = "chisel_%d" % i
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos + Vector3(0, 0.02, 0)
	n.look_at(n.global_position + Vector3(toward.x, 0, toward.y), Vector3.UP)
	var bark := Color(0.34, 0.22, 0.12)
	var fresh := Color(0.82, 0.7, 0.46)
	var log := Graybox.part(n, Graybox.cylinder(0.055, 0.075, 0.72), bark, Vector3(0, 0.08, 0), Vector3(90, 0, 0))
	var cut := Graybox.part(n, Graybox.box(Vector3(0.11, 0.06, 0.05)), fresh, Vector3(0, 0.09, 0.34))
	var chip := Graybox.part(n, Graybox.box(Vector3(0.04, 0.015, 0.09)), fresh, Vector3(0.1, 0.03, 0.2), Vector3(0, 25, 0))
	for mi: MeshInstance3D in [log, cut, chip]:
		mi.visibility_range_end = 22.0
		mi.visibility_range_end_margin = 3.0


func _place_hideout(pts: Array[Vector2]) -> void:
	var at := _hide_point(pts)
	var prev: Vector2 = pts[pts.size() - 1]
	var dir := at - prev
	if dir.length() < 0.2:
		dir = Vector2(1, 0)
	dir = dir.normalized()
	var side := Vector2(-dir.y, dir.x)
	var yaw := atan2(dir.x, dir.y)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	world.spawn_structure(&"piece", Transform3D(Basis(Vector3.UP, yaw), pos),
		{"piece": "canopy", "built": true}, "hide_canopy")
	var fire_at: Vector3 = world.ground_point(at.x + side.x * 2.4, at.y + side.y * 2.4)
	world.spawn_structure(&"campfire", Transform3D(Basis(), fire_at),
		{"fuel": 0.0, "lit": false, "ember_heat": 0.35}, "hide_fire")
	var bed_at: Vector3 = world.ground_point(at.x - dir.x * 1.1, at.y - dir.y * 1.1)
	world.spawn_structure(&"bed", Transform3D(Basis(Vector3.UP, yaw), bed_at), {}, "hide_bed")
	world._occupy(at.x, at.y, 3.0)


## Enar faces the cuts. The witness sits toward the cold pit, the wounded one by the bed.
func _place_people() -> void:
	var pts := _trail_points()
	var at := _hide_point(pts)
	var prev: Vector2 = pts[pts.size() - 1]
	var dir: Vector2 = at - prev
	if dir.length() < 0.2:
		dir = Vector2(1, 0)
	dir = dir.normalized()
	var side := Vector2(-dir.y, dir.x)
	_place_person("enar", "NPC_ENAR", LINES, MALE, at - side * 1.7, dir, false)
	_place_person("witness", "NPC_WITNESS", WITNESS_LINES, FEMALE, at + side * 1.3, dir, false)
	_place_person("wounded", "NPC_WOUNDED", WOUNDED_LINES, MALE, at - dir * 1.6, dir, true)
	var witness := get_node_or_null("witness")
	if witness:
		witness.set("quiet", heard < LINES.size())


func _place_person(id: String, name_key: String, lines: PackedStringArray, model: String,
		stand: Vector2, face: Vector2, food: bool) -> void:
	var existing := get_node_or_null(id)
	if existing != null:
		existing.set("lines", lines)
		existing.set("takes_food", food)
		if id == "enar":
			existing.set("heard", heard)
		elif id == "witness" and told:
			existing.set("heard", lines.size())
		if food:
			existing.set("fed", fed)
		return
	var pos: Vector3 = world.ground_point(stand.x, stand.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = id
	person.set("name_key", name_key)
	person.set("model_path", model)
	person.set("lines", lines)
	person.set("takes_food", food)
	if id == "enar":
		person.set("heard", heard)
		person.connect("spoke", _on_enar_spoke)
	elif id == "witness":
		if told:
			person.set("heard", lines.size())
		person.connect("spoke", _on_witness_spoke)
	elif food:
		person.set("fed", fed)
		person.connect("gave_food", _on_fed)
	add_child(person)
	person.global_position = pos
	if face.length() > 0.1:
		person.look_at(pos + Vector3(face.x, 0.0, face.y), Vector3.UP)


func _on_enar_spoke(step: int) -> void:
	heard = step
	if step >= LINES.size():
		world.add_journal("JOURNAL_ENAR")
	_mind_camp()


func _on_witness_spoke(step: int) -> void:
	if step < 1:
		return
	told = true
	world.add_journal("JOURNAL_KAVOR")


func _on_fed() -> void:
	fed = true
	Events.notify.emit(Loc.t("MSG_FED"), &"good")
	_mind_camp()


## The shelter is already up. The camp is raised once its hearth burns and the wounded one has eaten,
## and only after Enar knows who he is speaking to.
func _mind_camp() -> void:
	var witness := get_node_or_null("witness")
	if witness:
		witness.set("quiet", heard < LINES.size())
	var fire = world.structures_root.get_node_or_null("hide_fire") if world.structures_root else null
	var was := hearth
	if fire != null and fire.is_lit():
		hearth = true
	if hearth and not was:
		Events.notify.emit(Loc.t("MSG_HEARTH"), &"good")
	if hearth and fed and heard >= LINES.size() and not raised:
		raised = true
		world.add_journal("JOURNAL_CAMP")
		world.add_journal("JOURNAL_FORD")
		Events.notify.emit(Loc.t("ENAR_CAMP"), &"good")
		Events.notify.emit(Loc.t("MSG_FORD"), &"good")


## Death brings him here while a freed post is still his. The depot wins, then the ash gate, then the ford.
## "held" is the garrison he just cleared; "kept" is the night he beat. A lost post, a ford he slipped past,
## and a gate he has not taken are not home. INF means the bed, his fire, or the start of the valley.
## The spot is the one taken when the hut went up. The hut's pad reshapes the bank, so a fresh search
## would walk him off the post he actually holds.
func respawn_at() -> Vector3:
	if depot == "held" or depot == "kept":
		return _held_wake(_depot_wake, _depot_spot())
	if ash == "held" or ash == "kept":
		return _held_wake(_ash_wake, _ash_spot())
	if ford == "held" or ford == "kept":
		return _held_wake(_ford_wake, _ford_spot(0.0))
	return Vector3.INF


func _held_wake(saved: Vector3, post: Vector2) -> Vector3:
	if _wake_set(saved):
		return saved
	return _wake_at(post)


## Beside the post, outside the hut wall. The door faces +Z; a side step stays clear of it.
func _wake_at(post: Vector2) -> Vector3:
	if world == null:
		return Vector3.INF
	var away := post - SPAWN
	if away.length() < 1.0:
		away = Vector2(1.0, 0.0)
	var side := Vector2(-away.y, away.x).normalized()
	var stand := _step_onto(post, side, 3.6)
	return world.ground_point(stand.x, stand.y) + Vector3.UP * 0.4


func _wake_set(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


## The bake was read again from disk: no hut has flattened it yet.
static func forget_pad_wakes() -> void:
	_pad_wakes.clear()


## Call before the hut is spawned: the first time in a run the ground is still the bake's own.
func _pad_wake(hut: String, post: Vector2) -> Vector3:
	if _wake_set(_pad_wakes.get(hut, Vector3.INF)):
		return _pad_wakes[hut]
	var wake := _wake_at(post)
	if _wake_set(wake):
		_pad_wakes[hut] = wake
	return wake


func _store_wake(d: Dictionary, key: String, v: Vector3) -> void:
	if _wake_set(v):
		d[key] = [v.x, v.y, v.z]


func _unpack_wake(d: Dictionary, key: String) -> Vector3:
	if not d.has(key):
		return Vector3.INF
	var a: Array = d[key]
	if a.size() < 3:
		return Vector3.INF
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _mind_ford() -> void:
	if not raised:
		return
	if ford == "" and _all_down("ford_guard_"):
		_hold_ford()
	if ford == "held":
		var now := clock()
		if now >= counter_at + COUNTER_WINDOW:
			if not _all_down("ford_counter_"):
				_lose_ford()
		elif now >= counter_at and _player_at_ford():
			_ensure_counter()
			if _all_down("ford_counter_"):
				_keep_ford()
	_lay_ford()


func _hold_ford() -> void:
	ford = "held"
	counter_at = _next_night(clock())
	world.add_journal("JOURNAL_HELD")
	Events.notify.emit(Loc.t("MSG_HELD"), &"warn")


func _lose_ford() -> void:
	ford = "lost"
	_free_prefix("ford_counter_")
	_free_prefix("ford_guard_")
	world.add_journal("JOURNAL_LOST")
	Events.notify.emit(Loc.t("MSG_LOST"), &"danger")


func _keep_ford() -> void:
	ford = "kept"
	world.add_journal("JOURNAL_KEPT")
	Events.notify.emit(Loc.t("MSG_KEPT"), &"good")


func _on_prisoner(_step: int) -> void:
	if ford != "" or _living("ford_guard_") == 0:
		return
	ford = "extracted"
	world.add_journal("JOURNAL_EXTRACT")
	Events.notify.emit(Loc.t("MSG_EXTRACT"), &"good")
	_lay_ford()


func _lay_ford() -> void:
	var post := _ford_spot(0.0)
	var reeds := _ford_spot(0.0, REED_GAP)
	_ensure_hut(post)
	_ensure_reeds(post, reeds)
	var watch := ford == "held" or ford == "kept"
	var captives_home := ford == "extracted"
	_ensure_guards(post, ford == "" or ford == "lost" or ford == "extracted")
	_ensure_captives(reeds if not watch else post, watch, captives_home)


func _ensure_hut(post: Vector2) -> void:
	if world.structures_root.get_node_or_null("ford_hut") != null:
		return
	# Before the hut flattens its pad. That reshape makes the bank search step away from the post.
	if not _wake_set(_ford_wake):
		_ford_wake = _pad_wake("ford_hut", post)
	var pos: Vector3 = world.ground_point(post.x, post.y)
	world.spawn_structure(&"piece", Transform3D(Basis(), pos),
		{"piece": "hut", "built": true}, "ford_hut")


func _ensure_reeds(post: Vector2, reeds: Vector2) -> void:
	if get_node_or_null("reed_0") != null:
		return
	for i in 4:
		var at := post.lerp(reeds, float(i + 1) / 5.0)
		var n := Node3D.new()
		n.name = "reed_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var clump := Graybox.part(n, Graybox.cylinder(0.05, 0.14, 1.7), Color(0.32, 0.46, 0.22), Vector3(0, 0.85, 0))
		clump.visibility_range_end = 28.0


func _ensure_guards(post: Vector2, want: bool) -> void:
	if not want or _living("ford_guard_") > 0:
		return
	_free_prefix("ford_guard_")
	if _ford_group == null:
		var home: Vector3 = world.ground_point(post.x, post.y)
		_ford_group = TribeGroup.new("ford", &"varkai", home, home)
		_ford_group.guards = true
	for i in 2:
		var at := _ford_spot(float(i) * 5.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("ford_guard_%d" % i, &"varkai", "NM1" if i == 0 else "NM2", world.factions, world, pos, pos, 4100 + i)
		n.group = _ford_group
		n.name = "ford_guard_%d" % i
		_ford_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _ensure_captives(at: Vector2, watch: bool, homeward: bool) -> void:
	for i in 2:
		var id := "ford_prisoner_%d" % i
		var stand := _ford_spot(float(i) * 4.0, REED_GAP) if not watch and not homeward else at
		if homeward:
			stand = _home_stand(i)
		elif watch:
			stand = _ford_spot(float(i) * 3.0, 4.0)
		var key := "NPC_WATCH" if watch else ("NPC_RESCUED" if homeward else "NPC_PRISONER")
		var lines := WATCH_LINES if watch else (RESCUED_LINES if homeward else PRISONER_LINES)
		var existing := get_node_or_null(id) as Node3D
		if existing == null:
			var pos: Vector3 = world.ground_point(stand.x, stand.y)
			var person: StaticBody3D = StoryPerson.new()
			person.name = id
			person.set("name_key", key)
			person.set("model_path", FEMALE if i == 0 else MALE)
			person.set("lines", lines)
			person.connect("spoke", _on_prisoner)
			add_child(person)
			person.global_position = pos
			continue
		if str(existing.get("name_key")) != key:
			existing.set("name_key", key)
			existing.set("lines", lines)
			existing.set("heard", 0)
		var pos: Vector3 = world.ground_point(stand.x, stand.y)
		if existing.global_position.distance_to(pos) > 6.0:
			existing.global_position = pos


func _home_stand(i: int) -> Vector2:
	var hide = world.structures_root.get_node_or_null("hide_canopy")
	if hide == null:
		return _ford_spot(0.0, REED_GAP)
	return Vector2(hide.global_position.x + 2.2 + float(i) * 1.4, hide.global_position.z + 1.6)


func _ensure_counter() -> void:
	if get_node_or_null("ford_counter_0") != null:
		return
	for i in 2:
		var at := _ford_spot(-10.0 - float(i) * 4.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("ford_counter_%d" % i, &"varkai", "NM3", world.factions, world, pos, pos, 5200 + i)
		n.name = "ford_counter_%d" % i
		if _ford_group:
			n.group = _ford_group
			_ford_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _ford_spot(along: float, inland: float = 0.0) -> Vector2:
	var post := far_bank(FORD_ALONG + along)
	if absf(inland) < 0.5:
		return post
	var away := post - SPAWN
	if away.length() < 1.0:
		away = Vector2(1, 0)
	return _step_onto(post, away.normalized(), inland)


func _next_night(now: float) -> float:
	var day := floorf(now / 24.0)
	var hour := now - day * 24.0
	if hour < 21.0:
		return day * 24.0 + 21.0
	return (day + 1.0) * 24.0 + 21.0


func _player_at_ford() -> bool:
	var player := world.player as Node3D
	if player == null:
		return false
	var post := _ford_spot(0.0)
	var at := Vector2(player.global_position.x, player.global_position.z)
	return at.distance_to(post) <= 46.0


func _all_down(prefix: String) -> bool:
	var seen := 0
	for c in get_children():
		if not str(c.name).begins_with(prefix):
			continue
		seen += 1
		if not (c.has_method("is_dead") and bool(c.is_dead())):
			return false
	return seen > 0


func _living(prefix: String) -> int:
	var n := 0
	for c in get_children():
		if not str(c.name).begins_with(prefix):
			continue
		if c.has_method("is_dead") and bool(c.is_dead()):
			continue
		n += 1
	return n


func _free_prefix(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _ford_group:
			_ford_group.members.erase(c)
		c.free()


func _ford_closed() -> bool:
	return ford == "extracted" or ford == "kept" or ford == "lost"


func _mind_flame() -> void:
	if not _ford_closed():
		return
	if flame == "":
		flame = "open"
		world.add_journal("JOURNAL_RUIN")
		Events.notify.emit(Loc.t("MSG_RUIN"), &"good")
	_lay_flame()
	if flame == "open" and _player_near(_hearth_at(), 20.0):
		flame = "seen"
		Events.notify.emit(Loc.t("MSG_KAVOR"), &"warn")
		_lay_flame()
	if flame == "seen" and _sacred_lit():
		_stay_and_light()
	elif flame == "seen" and _player_near(_flee_end(), 7.0):
		_take_route()


func _stay_and_light() -> void:
	flame = "lit"
	world.add_journal("JOURNAL_FLAME")
	Events.notify.emit(Loc.t("MSG_FLAME"), &"good")
	_lay_flame()


func _take_route() -> void:
	flame = "route"
	world.add_journal("JOURNAL_ROUTE")
	Events.notify.emit(Loc.t("MSG_ROUTE"), &"good")
	_lay_flame()


## The cold sacred hearth in the Ruins of Arun, in the sandy basin.
func _hearth_at() -> Vector2:
	return Layout.point("aruun")


func _flee_dir() -> Vector2:
	var dir := Layout.point("red") - _hearth_at()
	if dir.length() < 1.0:
		dir = Vector2(1, 0)
	return dir.normalized()


func _flee_points() -> Array[Vector2]:
	var pts: Array[Vector2] = []
	var at := _hearth_at()
	var dir := _flee_dir()
	for _i in 5:
		at = _step_onto(at, dir, 16.0)
		pts.append(at)
	return pts


func _flee_end() -> Vector2:
	var pts := _flee_points()
	return pts[pts.size() - 1]


func _player_near(at: Vector2, dist: float) -> bool:
	var player := world.player as Node3D
	if player == null:
		return false
	return Vector2(player.global_position.x, player.global_position.z).distance_to(at) <= dist


func _sacred_lit() -> bool:
	var fire = world.structures_root.get_node_or_null("sacred_fire") if world.structures_root else null
	return fire != null and bool(fire.is_lit())


func _lay_flame() -> void:
	if flame == "":
		_clear_flame()
		return
	_ensure_sacred_fire()
	if flame == "open":
		_clear_tracks()
		_free_node("saved_0")
		_free_node("saved_1")
		_place_kavor(_step_onto(_hearth_at(), Vector2(-_flee_dir().y, _flee_dir().x), 6.0))
	elif flame == "seen":
		_ensure_tracks()
		_free_node("saved_0")
		_free_node("saved_1")
		_place_kavor(_flee_points()[0])
	elif flame == "route":
		_ensure_tracks()
		_free_node("kavor")
		_free_node("saved_0")
		_free_node("saved_1")
	elif flame == "lit":
		_clear_tracks()
		_free_node("kavor")
		if price == "lost":
			_free_node("saved_0")
			_free_node("saved_1")
		else:
			_place_saved()


func _ensure_sacred_fire() -> void:
	if world.structures_root.get_node_or_null("sacred_fire") != null:
		return
	var at := _hearth_at()
	var pos: Vector3 = world.ground_point(at.x, at.y)
	world.spawn_structure(&"campfire", Transform3D(Basis(), pos),
		{"fuel": 0.0, "lit": false, "fx_preset": "ceremonial", "fx_size": 1.8}, "sacred_fire")


func _ensure_tracks() -> void:
	if get_node_or_null("flee_0") != null:
		return
	var pts := _flee_points()
	for i in pts.size():
		var here: Vector2 = pts[i]
		var there: Vector2 = pts[i + 1] if i + 1 < pts.size() else here + _flee_dir()
		var toward := there - here
		if toward.length() < 0.2:
			toward = _flee_dir()
		var n := Node3D.new()
		n.name = "flee_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(toward.x, 0, toward.y), Vector3.UP)
		var bark := Color(0.34, 0.22, 0.12)
		var fresh := Color(0.82, 0.7, 0.46)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.6), bark, Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), fresh, Vector3(0, 0.09, 0.28))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _place_kavor(at: Vector2) -> void:
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var existing := get_node_or_null("kavor") as Node3D
	if existing == null:
		var person: StaticBody3D = StoryPerson.new()
		person.name = "kavor"
		person.set("name_key", "NPC_KAVOR")
		person.set("model_path", MALE)
		person.set("lines", KAVOR_LINES)
		add_child(person)
		person.global_position = pos
		person.look_at(pos + Vector3(_flee_dir().x, 0, _flee_dir().y), Vector3.UP)
		return
	if existing.global_position.distance_to(pos) > 3.0:
		existing.global_position = pos


func _place_saved() -> void:
	var side := Vector2(-_flee_dir().y, _flee_dir().x)
	for i in 2:
		var id := "saved_%d" % i
		if get_node_or_null(id) != null:
			continue
		var at := _step_onto(_hearth_at(), side, 5.0 + float(i) * 2.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var person: StaticBody3D = StoryPerson.new()
		person.name = id
		person.set("name_key", "NPC_SAVED")
		person.set("model_path", FEMALE if i == 0 else MALE)
		person.set("lines", SAVED_LINES)
		add_child(person)
		person.global_position = pos


func _clear_tracks() -> void:
	_free_prefix("flee_")


func _clear_flame() -> void:
	_clear_tracks()
	_free_node("kavor")
	_free_node("saved_0")
	_free_node("saved_1")


func _mind_price() -> void:
	if flame != "route" and flame != "lit":
		return
	if price == "":
		_open_price()
	if price != "wait":
		return
	var now := clock()
	if flame == "route" and price_at < 0.0 and _player_near(_price_spot(), PRICE_REACH):
		price_at = now
	if price_at < 0.0:
		return
	if now >= price_at + PRICE_WINDOW:
		if not _price_down():
			_lose_price()
	elif now >= price_at and _player_near(_price_spot(), PRICE_REACH):
		_ensure_price_party()
		if _price_down():
			_keep_price()


func _open_price() -> void:
	price = "wait"
	if flame == "route":
		price_at = -1.0
		world.add_journal("JOURNAL_PRICE_ROAD")
		Events.notify.emit(Loc.t("MSG_PRICE_ROAD"), &"warn")
	else:
		price_at = _next_night(clock())
		world.add_journal("JOURNAL_PRICE_HEARTH")
		Events.notify.emit(Loc.t("MSG_PRICE_HEARTH"), &"warn")


func _keep_price() -> void:
	if flame == "route":
		price = "road"
		world.add_journal("JOURNAL_PRICE_ROAD_HELD")
		Events.notify.emit(Loc.t("MSG_PRICE_ROAD_HELD"), &"good")
	else:
		price = "hearth"
		world.add_journal("JOURNAL_PRICE_HEARTH_HELD")
		Events.notify.emit(Loc.t("MSG_PRICE_HEARTH_HELD"), &"good")


func _lose_price() -> void:
	price = "lost"
	_clear_price()
	if flame == "route":
		world.add_journal("JOURNAL_PRICE_ROAD_LOST")
		Events.notify.emit(Loc.t("MSG_PRICE_ROAD_LOST"), &"danger")
		return
	_free_node("saved_0")
	_free_node("saved_1")
	_douse_sacred()
	world.add_journal("JOURNAL_PRICE_HEARTH_LOST")
	Events.notify.emit(Loc.t("MSG_PRICE_HEARTH_LOST"), &"danger")


func _price_spot() -> Vector2:
	if flame == "route":
		return _step_onto(_flee_end(), _flee_dir(), 26.0)
	return _hearth_at()


func _price_stand(i: int) -> Vector2:
	if flame == "route":
		return _step_onto(_flee_end(), _flee_dir(), 22.0 + float(i) * 8.0)
	var side := Vector2(-_flee_dir().y, _flee_dir().x)
	var dir := side if i % 2 == 0 else -side
	return _step_onto(_hearth_at(), dir, 9.0 + float(i) * 2.5)


func _price_down() -> bool:
	if flame == "route":
		return _all_down("price_scout_")
	return _all_down("price_band_")


func _ensure_price_party() -> void:
	var prefix := "price_scout_" if flame == "route" else "price_band_"
	if get_node_or_null(prefix + "0") != null:
		return
	var count := 2 if flame == "route" else 3
	var spot := _price_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_price_group = TribeGroup.new("price", &"varkai", home, home)
	_price_group.guards = true
	for i in count:
		var at := _price_stand(i)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		var variant := "NM1" if i == 0 else ("NM2" if i == 1 else "NM3")
		n.setup("%s%d" % [prefix, i], &"varkai", variant, world.factions, world, pos, pos, 6100 + i)
		n.group = _price_group
		n.name = "%s%d" % [prefix, i]
		_price_group.members.append(n)
		add_child(n)
		n.global_position = pos
	if flame != "lit":
		return
	var first = get_node_or_null("price_band_0")
	if first != null and first.has_method("die") and not bool(first.is_dead()):
		first.die(false)
		Events.notify.emit(Loc.t("MSG_PRICE_STOOD"), &"good")


func _douse_sacred() -> void:
	if world.structures_root == null:
		return
	var fire := world.structures_root.get_node_or_null("sacred_fire") as Campfire
	if fire == null:
		return
	fire.eternal = false
	fire.fuel = 0.0
	fire.extinguish()


func _price_settled() -> bool:
	return price == "road" or price == "hearth" or price == "lost"


func _mind_ash() -> void:
	if not _price_settled():
		return
	if ash == "":
		_open_ash()
	if ash == "open" and _all_down("ash_guard_"):
		_hold_ash()
	if ash == "held":
		var now := clock()
		if now >= ash_at + PRICE_WINDOW:
			if not _all_down("ash_counter_"):
				_lose_ash()
		elif now >= ash_at and _player_near(_ash_spot(), PRICE_REACH):
			_ensure_ash_counter()
			if _all_down("ash_counter_"):
				_keep_ash()
	_lay_ash()


func _open_ash() -> void:
	ash = "open"
	world.add_journal("JOURNAL_ASH")
	Events.notify.emit(Loc.t("MSG_ASH"), &"good")
	if _ash_count() > 2:
		world.add_journal("JOURNAL_ASH_WARNED")
		Events.notify.emit(Loc.t("MSG_ASH_WARNED"), &"warn")


func _hold_ash() -> void:
	ash = "held"
	ash_at = _next_night(clock())
	world.add_journal("JOURNAL_ASH_HELD")
	Events.notify.emit(Loc.t("MSG_ASH_HELD"), &"warn")


func _keep_ash() -> void:
	ash = "kept"
	world.add_journal("JOURNAL_ASH_KEPT")
	Events.notify.emit(Loc.t("MSG_ASH_KEPT"), &"good")


func _lose_ash() -> void:
	ash = "lost"
	_free_ash("ash_counter_")
	_free_ash("ash_guard_")
	world.add_journal("JOURNAL_ASH_LOST")
	Events.notify.emit(Loc.t("MSG_ASH_LOST"), &"danger")


func _ash_count() -> int:
	if flame == "route" and price == "lost":
		return 3
	return 2


func _ash_spot() -> Vector2:
	return _step_onto(_flee_end(), _flee_dir(), 86.0)


func _lay_ash() -> void:
	if ash == "":
		_clear_ash()
		return
	_ensure_ash_hut()
	_ensure_ash_marks()
	_ensure_ash_posts()
	_ensure_ash_guards(ash == "open" or ash == "lost")


func _ensure_ash_hut() -> void:
	if world.structures_root.get_node_or_null("ash_hut") != null:
		return
	var at := _ash_spot()
	if not _wake_set(_ash_wake):
		_ash_wake = _pad_wake("ash_hut", at)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	world.spawn_structure(&"piece", Transform3D(Basis(), pos),
		{"piece": "hut", "built": true}, "ash_hut")


func _ensure_ash_marks() -> void:
	if get_node_or_null("ash_mark_0") != null:
		return
	var dir := _flee_dir()
	for i in 3:
		var here := _step_onto(_flee_end(), dir, 40.0 + float(i) * 16.0)
		var n := Node3D.new()
		n.name = "ash_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.6), Color(0.34, 0.22, 0.12), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.55, 0.52, 0.48), Vector3(0, 0.09, 0.28))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_ash_posts() -> void:
	if get_node_or_null("ash_post_0") != null:
		return
	var dir := _flee_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in 2:
		var at := _step_onto(_ash_spot(), side if i == 0 else -side, 2.4)
		var n := Node3D.new()
		n.name = "ash_post_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var post := Graybox.part(n, Graybox.cylinder(0.16, 0.22, 2.6), Color(0.42, 0.4, 0.37), Vector3(0, 1.3, 0))
		post.visibility_range_end = 40.0


func _ensure_ash_guards(want: bool) -> void:
	if not want or _living("ash_guard_") > 0:
		return
	_free_ash("ash_guard_")
	var spot := _ash_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_ash_group = TribeGroup.new("ash", &"varkai", home, home)
	_ash_group.guards = true
	var dir := _flee_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in _ash_count():
		var at := _step_onto(spot, side if i % 2 == 0 else dir, 3.0 + float(i) * 2.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		var variant := "NM1" if i == 0 else ("NM2" if i == 1 else "NM3")
		n.setup("ash_guard_%d" % i, &"varkai", variant, world.factions, world, pos, pos, 7100 + i)
		n.group = _ash_group
		n.name = "ash_guard_%d" % i
		_ash_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _ensure_ash_counter() -> void:
	if get_node_or_null("ash_counter_0") != null:
		return
	var dir := _flee_dir()
	for i in 2:
		var at := _step_onto(_ash_spot(), dir, 14.0 + float(i) * 6.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("ash_counter_%d" % i, &"varkai", "NM3", world.factions, world, pos, pos, 7200 + i)
		n.name = "ash_counter_%d" % i
		if _ash_group:
			n.group = _ash_group
			_ash_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_ash(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _ash_group:
			_ash_group.members.erase(c)
		c.free()


func _clear_ash() -> void:
	_free_ash("ash_guard_")
	_free_ash("ash_counter_")
	_free_ash("ash_mark_")
	_free_ash("ash_post_")
	_ash_group = null


func _ash_settled() -> bool:
	return ash == "kept" or ash == "lost"


func _mind_depot() -> void:
	if not _ash_settled():
		return
	if depot == "":
		_open_depot()
	if depot == "open" and _all_down("depot_guard_"):
		_hold_depot()
	if depot == "held":
		var now := clock()
		if now >= depot_at + PRICE_WINDOW:
			if not _all_down("depot_counter_"):
				_lose_depot()
		elif now >= depot_at and _player_near(_depot_spot(), PRICE_REACH):
			_ensure_depot_counter()
			if _all_down("depot_counter_"):
				_keep_depot()
	_lay_depot()


func _open_depot() -> void:
	depot = "open"
	if _depot_count() > 2:
		world.add_journal("JOURNAL_DEPOT_FULL")
		Events.notify.emit(Loc.t("MSG_DEPOT_FULL"), &"warn")
	else:
		world.add_journal("JOURNAL_DEPOT")
		Events.notify.emit(Loc.t("MSG_DEPOT"), &"good")


func _hold_depot() -> void:
	depot = "held"
	depot_at = _next_night(clock())
	world.add_journal("JOURNAL_DEPOT_HELD")
	Events.notify.emit(Loc.t("MSG_DEPOT_HELD"), &"warn")


func _keep_depot() -> void:
	depot = "kept"
	world.add_journal("JOURNAL_DEPOT_KEPT")
	Events.notify.emit(Loc.t("MSG_DEPOT_KEPT"), &"good")


func _lose_depot() -> void:
	depot = "lost"
	_free_depot("depot_counter_")
	_free_depot("depot_guard_")
	_free_depot("depot_store_")
	world.add_journal("JOURNAL_DEPOT_LOST")
	Events.notify.emit(Loc.t("MSG_DEPOT_LOST"), &"danger")


func _depot_count() -> int:
	if ash == "lost":
		return 3
	return 2


func _depot_spot() -> Vector2:
	var dir := _flee_dir()
	var side := Vector2(-dir.y, dir.x)
	var along := _step_onto(_ash_spot(), dir, 120.0)
	return _step_onto(along, side, 16.0)


func _lay_depot() -> void:
	if depot == "":
		_clear_depot()
		return
	_ensure_depot_hut()
	_ensure_depot_marks()
	_ensure_depot_stores(depot != "lost")
	_ensure_depot_guards(depot == "open" or depot == "lost")


func _ensure_depot_hut() -> void:
	if world.structures_root.get_node_or_null("depot_hut") != null:
		return
	var at := _depot_spot()
	if not _wake_set(_depot_wake):
		_depot_wake = _pad_wake("depot_hut", at)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	world.spawn_structure(&"piece", Transform3D(Basis(), pos),
		{"piece": "hut", "built": true}, "depot_hut")


func _ensure_depot_marks() -> void:
	if get_node_or_null("depot_mark_0") != null:
		return
	var gate := _ash_spot()
	var dest := _depot_spot()
	var dir := dest - gate
	if dir.length() < 1.0:
		dir = _flee_dir()
	dir = dir.normalized()
	for i in 3:
		var here := _step_onto(gate, dir, 36.0 + float(i) * 28.0)
		var n := Node3D.new()
		n.name = "depot_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.6), Color(0.34, 0.22, 0.12), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.62, 0.6, 0.56), Vector3(0, 0.09, 0.28))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_depot_stores(want: bool) -> void:
	if not want:
		_free_depot("depot_store_")
		return
	if get_node_or_null("depot_store_0") != null:
		return
	var dir := _flee_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in _depot_count():
		var at := _step_onto(_depot_spot(), -side, 3.2 + float(i) * 1.8)
		var n := Node3D.new()
		n.name = "depot_store_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var pile := Graybox.part(n, Graybox.box(Vector3(0.7, 0.35, 0.5)), Color(0.5, 0.48, 0.44), Vector3(0, 0.22, 0))
		pile.visibility_range_end = 28.0


func _ensure_depot_guards(want: bool) -> void:
	if not want or _living("depot_guard_") > 0:
		return
	_free_depot("depot_guard_")
	var spot := _depot_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_depot_group = TribeGroup.new("depot", &"varkai", home, home)
	_depot_group.guards = true
	var dir := _flee_dir()
	for i in _depot_count():
		var at := _step_onto(spot, dir, 4.0 + float(i) * 2.2)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		var variant := "NM1" if i == 0 else ("NM2" if i == 1 else "NM3")
		n.setup("depot_guard_%d" % i, &"varkai", variant, world.factions, world, pos, pos, 8100 + i)
		n.group = _depot_group
		n.name = "depot_guard_%d" % i
		_depot_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _ensure_depot_counter() -> void:
	if get_node_or_null("depot_counter_0") != null:
		return
	var dir := _flee_dir()
	for i in _depot_count():
		var at := _step_onto(_depot_spot(), dir, 16.0 + float(i) * 6.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("depot_counter_%d" % i, &"varkai", "NM3", world.factions, world, pos, pos, 8200 + i)
		n.name = "depot_counter_%d" % i
		if _depot_group:
			n.group = _depot_group
			_depot_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_depot(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _depot_group:
			_depot_group.members.erase(c)
		c.free()


func _clear_depot() -> void:
	_free_depot("depot_guard_")
	_free_depot("depot_counter_")
	_free_depot("depot_store_")
	_free_depot("depot_mark_")
	_depot_group = null


func _depot_settled() -> bool:
	return depot == "kept" or depot == "lost"


func _mind_fort() -> void:
	if not _depot_settled():
		return
	if fort == "":
		_open_fort()
	if fort == "open" and _fort_down():
		_face_kavor()
	_lay_fort()


func _open_fort() -> void:
	fort = "open"
	world.add_journal("JOURNAL_FORT")
	Events.notify.emit(Loc.t("MSG_FORT"), &"warn")
	if flame == "lit" and price == "hearth":
		world.add_journal("JOURNAL_FORT_KIN")
		Events.notify.emit(Loc.t("MSG_FORT_KIN"), &"good")


func _face_kavor() -> void:
	fort = "kavor"
	world.add_journal("JOURNAL_KAVOR_FACE")
	Events.notify.emit(Loc.t("MSG_KAVOR_FACE"), &"warn")


func _on_kavor_spare() -> void:
	if fort != "kavor":
		return
	fort = "spared"
	world.add_journal("JOURNAL_KAVOR_SPARED")
	Events.notify.emit(Loc.t("MSG_KAVOR_SPARED"), &"good")


func _on_kavor_end() -> void:
	if fort != "kavor":
		return
	fort = "dead"
	_free_node("kavor_face")
	world.add_journal("JOURNAL_KAVOR_DEAD")
	Events.notify.emit(Loc.t("MSG_KAVOR_DEAD"), &"danger")


func _fort_count() -> int:
	var n := 2
	if ash == "lost":
		n += 1
	if depot == "lost":
		n += 1
	if flame == "lit" and price == "hearth":
		n -= 1
	return maxi(n, 1)


func _fort_spot() -> Vector2:
	return _step_onto(_depot_spot(), _flee_dir(), 140.0)


func _fort_down() -> bool:
	var leader = get_node_or_null("tharok")
	if leader == null or not leader.has_method("is_dead") or not bool(leader.is_dead()):
		return false
	return _all_down("fort_guard_")


func _lay_fort() -> void:
	if fort == "":
		_clear_fort()
		return
	_ensure_fort_hall()
	_ensure_fort_posts()
	_ensure_fort_marks()
	if fort == "open":
		_ensure_fort_guards()
	elif fort == "kavor" or fort == "spared":
		_place_kavor_face()
	else:
		_free_node("kavor_face")


func _ensure_fort_hall() -> void:
	if world.structures_root.get_node_or_null("fort_hall") != null:
		return
	var at := _fort_spot()
	var pos: Vector3 = world.ground_point(at.x, at.y)
	world.spawn_structure(&"piece", Transform3D(Basis(), pos),
		{"piece": "longhouse", "built": true}, "fort_hall")


func _ensure_fort_posts() -> void:
	if get_node_or_null("fort_post_0") != null:
		return
	var dir := _flee_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in 2:
		var at := _step_onto(_fort_spot(), side if i == 0 else -side, 4.0)
		var n := Node3D.new()
		n.name = "fort_post_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var post := Graybox.part(n, Graybox.cylinder(0.22, 0.3, 3.2), Color(0.32, 0.3, 0.28), Vector3(0, 1.6, 0))
		post.visibility_range_end = 48.0


func _ensure_fort_marks() -> void:
	if get_node_or_null("fort_mark_0") != null:
		return
	var store := _depot_spot()
	var dest := _fort_spot()
	var dir := dest - store
	if dir.length() < 1.0:
		dir = _flee_dir()
	dir = dir.normalized()
	for i in 3:
		var here := _step_onto(store, dir, 40.0 + float(i) * 32.0)
		var n := Node3D.new()
		n.name = "fort_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.6), Color(0.34, 0.22, 0.12), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.48, 0.46, 0.42), Vector3(0, 0.09, 0.28))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_fort_guards() -> void:
	if get_node_or_null("tharok") != null or _living("fort_guard_") > 0:
		return
	var spot := _fort_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_fort_group = TribeGroup.new("fort", &"varkai", home, home)
	_fort_group.guards = true
	var leader: HumanNPC = HumanNPC.new()
	leader.setup("tharok", &"varkai", "NM1", world.factions, world, home, home, 9000)
	leader.group = _fort_group
	leader.name = "tharok"
	_fort_group.members.append(leader)
	add_child(leader)
	leader.global_position = home
	var dir := _flee_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in _fort_count():
		var at := _step_onto(spot, side if i % 2 == 0 else -side, 5.0 + float(i) * 1.5)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		var variant := "NM2" if i % 2 == 0 else "NM3"
		n.setup("fort_guard_%d" % i, &"varkai", variant, world.factions, world, pos, pos, 9100 + i)
		n.group = _fort_group
		n.name = "fort_guard_%d" % i
		_fort_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _place_kavor_face() -> void:
	if get_node_or_null("kavor_face") != null:
		return
	var dir := _flee_dir()
	var at := _step_onto(_fort_spot(), dir, 6.0)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "kavor_face"
	person.set("name_key", "NPC_KAVOR")
	person.set("model_path", MALE)
	person.set("lines", KAVOR_FACE_LINES)
	person.set("judgment", true)
	person.connect("spared", _on_kavor_spare)
	person.connect("ended", _on_kavor_end)
	add_child(person)
	person.global_position = pos
	person.look_at(pos - Vector3(dir.x, 0, dir.y), Vector3.UP)


func _clear_fort() -> void:
	_free_fort("fort_guard_")
	_free_fort("fort_post_")
	_free_fort("fort_mark_")
	_free_node("tharok")
	_free_node("kavor_face")
	_fort_group = null


func _free_fort(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _fort_group:
			_fort_group.members.erase(c)
		c.free()


func _mind_channel() -> void:
	if fort != "spared" and fort != "dead":
		if channel != "":
			channel = ""
			_clear_channel()
		return
	if channel == "":
		_open_channel()
	if channel == "open" and _all_down("channel_watch_"):
		_clear_the_channel()
	_lay_channel()


func _open_channel() -> void:
	channel = "open"
	world.add_journal("JOURNAL_CHANNEL")
	Events.notify.emit(Loc.t("MSG_CHANNEL"), &"good")
	if fort == "spared":
		world.add_journal("JOURNAL_CHANNEL_ECHO")
		Events.notify.emit(Loc.t("MSG_CHANNEL_ECHO"), &"warn")


func _clear_the_channel() -> void:
	channel = "cleared"
	world.add_journal("JOURNAL_CHANNEL_OPEN")
	Events.notify.emit(Loc.t("MSG_CHANNEL_OPEN"), &"good")


func _channel_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _channel_bank() -> Vector2:
	var best := MARSH
	var best_score := -INF
	for ring in [40.0, 80.0, 120.0, 180.0]:
		for s in 12:
			var a := TAU * float(s) / 12.0
			var p: Vector2 = MARSH + Vector2(cos(a), sin(a)) * ring
			if not _dry(p.x, p.y):
				continue
			var wet := float(world.swamp_at(p.x, p.y))
			var score := wet * 5.0 - absf(ring - 90.0) * 0.002
			if score > best_score:
				best_score = score
				best = p
		if best_score > 1.0:
			break
	return best


func _channel_dir() -> Vector2:
	var dir := LAKE - _channel_bank()
	if dir.length() < 1.0:
		dir = Vector2(0, 1)
	return dir.normalized()


func _lay_channel() -> void:
	if channel == "":
		_clear_channel()
		return
	_ensure_channel_canopy()
	_ensure_channel_guide()
	_ensure_channel_reeds()
	_ensure_channel_watch(channel == "open")
	if channel == "cleared":
		_free_channel("channel_choke_")
		_ensure_channel_marks()
	else:
		_ensure_channel_choke()


func _ensure_channel_canopy() -> void:
	if world.structures_root.get_node_or_null("channel_canopy") != null:
		return
	var at := _channel_bank()
	var pos: Vector3 = world.ground_point(at.x, at.y)
	world.spawn_structure(&"piece", Transform3D(Basis(), pos),
		{"piece": "canopy", "built": true}, "channel_canopy")


func _ensure_channel_guide() -> void:
	if get_node_or_null("meyra") != null:
		return
	var side := Vector2(-_channel_dir().y, _channel_dir().x)
	var at := _step_onto(_channel_bank(), side, 4.0)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "meyra"
	person.set("name_key", "NPC_REED")
	person.set("model_path", FEMALE)
	person.set("lines", REED_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_channel_reeds() -> void:
	if get_node_or_null("channel_reed_0") != null:
		return
	var dir := _channel_dir()
	for i in 4:
		var at := _step_onto(_channel_bank(), dir, 10.0 + float(i) * 8.0)
		var n := Node3D.new()
		n.name = "channel_reed_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var clump := Graybox.part(n, Graybox.cylinder(0.08, 0.2, 2.2), Color(0.28, 0.42, 0.2), Vector3(0, 1.1, 0))
		clump.visibility_range_end = 32.0


func _ensure_channel_choke() -> void:
	if get_node_or_null("channel_choke_0") != null:
		return
	var dir := _channel_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in 3:
		var at := _step_onto(_channel_bank(), dir, 18.0 + float(i) * 3.0)
		at = _step_onto(at, side if i == 1 else -side, 1.2)
		var n := Node3D.new()
		n.name = "channel_choke_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var clump := Graybox.part(n, Graybox.cylinder(0.16, 0.4, 2.4), Color(0.22, 0.34, 0.16), Vector3(0, 1.2, 0))
		clump.visibility_range_end = 28.0


func _ensure_channel_marks() -> void:
	if get_node_or_null("channel_mark_0") != null:
		return
	var dir := _channel_dir()
	for i in 3:
		var here := _step_onto(_channel_bank(), dir, 14.0 + float(i) * 12.0)
		var n := Node3D.new()
		n.name = "channel_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.55), Color(0.34, 0.22, 0.12), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.55, 0.62, 0.4), Vector3(0, 0.09, 0.26))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_channel_watch(want: bool) -> void:
	if not want or _living("channel_watch_") > 0:
		return
	_free_channel("channel_watch_")
	var bank := _channel_bank()
	var home: Vector3 = world.ground_point(bank.x, bank.y)
	_channel_group = TribeGroup.new("channel", &"varkai", home, home)
	_channel_group.guards = true
	var dir := _channel_dir()
	for i in _channel_count():
		var at := _step_onto(bank, dir, 6.0 + float(i) * 3.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("channel_watch_%d" % i, &"varkai", "NM2" if i == 0 else "NM3", world.factions, world, pos, pos, 9300 + i)
		n.group = _channel_group
		n.name = "channel_watch_%d" % i
		_channel_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_channel(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _channel_group:
			_channel_group.members.erase(c)
		c.free()


func _mind_isle() -> void:
	if channel != "cleared":
		if isle != "":
			isle = ""
			_clear_isle()
		return
	if isle == "":
		_open_isle()
	_lay_isle()


func _open_isle() -> void:
	isle = "open"
	world.add_journal("JOURNAL_ISLE")
	Events.notify.emit(Loc.t("MSG_ISLE"), &"good")


func _isle_spot() -> Vector2:
	return _step_onto(_channel_bank(), _channel_dir(), 96.0)


func _isle_gift() -> int:
	if fort == "spared":
		return 3
	return 1


func _lay_isle() -> void:
	if isle != "open" and isle != "kept":
		return
	var spot := _isle_spot()
	var bank := _channel_bank()
	var dir := _channel_dir()
	var side := Vector2(-dir.y, dir.x)
	if world.structures_root.get_node_or_null("isle_canopy") == null:
		var pos: Vector3 = world.ground_point(spot.x, spot.y)
		world.spawn_structure(&"piece", Transform3D(Basis(), pos),
			{"piece": "canopy", "built": true}, "isle_canopy")
	if get_node_or_null("isle_herb_0") == null:
		for i in 3:
			var at := _step_onto(spot, side, 2.4 + float(i) * 1.6)
			var n := Node3D.new()
			n.name = "isle_herb_%d" % i
			add_child(n)
			var herb_pos: Vector3 = world.ground_point(at.x, at.y)
			n.global_position = herb_pos
			var pile := Graybox.part(n, Graybox.box(Vector3(0.45, 0.22, 0.32)), Color(0.32, 0.48, 0.2), Vector3(0, 0.14, 0))
			pile.visibility_range_end = 28.0
	if get_node_or_null("isle_mark_0") == null:
		for i in 3:
			var here := _step_onto(bank, dir, 28.0 + float(i) * 22.0)
			var cut := Node3D.new()
			cut.name = "isle_mark_%d" % i
			add_child(cut)
			var mark_pos: Vector3 = world.ground_point(here.x, here.y)
			cut.global_position = mark_pos + Vector3(0, 0.02, 0)
			cut.look_at(cut.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
			var log := Graybox.part(cut, Graybox.cylinder(0.05, 0.07, 0.55), Color(0.34, 0.22, 0.12), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
			var pale := Graybox.part(cut, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.55, 0.68, 0.36), Vector3(0, 0.09, 0.26))
			log.visibility_range_end = 22.0
			pale.visibility_range_end = 22.0
	if get_node_or_null("healer") == null:
		var stand := _step_onto(spot, side, 3.2)
		var who_pos: Vector3 = world.ground_point(stand.x, stand.y)
		var who: StaticBody3D = StoryPerson.new()
		who.name = "healer"
		who.set("name_key", "NPC_HEALER")
		who.set("model_path", FEMALE)
		who.set("lines", HEALER_LINES)
		who.connect("spoke", _on_healer_spoke)
		add_child(who)
		who.global_position = who_pos


func _on_healer_spoke(step: int) -> void:
	if isle != "open" or step < 1:
		return
	isle = "kept"
	var n := _isle_gift()
	var who = world.player
	if who != null and who.get("inventory") != null:
		who.inventory.add_item(&"bandage", n)
	world.add_journal("JOURNAL_ISLE_KEPT")
	Events.notify.emit(Loc.t("MSG_ISLE_KEPT"), &"good")


func _clear_isle() -> void:
	_free_channel("isle_herb_")
	_free_channel("isle_mark_")
	_free_node("healer")
	if world != null and world.structures_root != null:
		var hut: Node = world.structures_root.get_node_or_null("isle_canopy")
		if hut:
			hut.free()


func _mind_dry() -> void:
	if isle != "kept":
		if dry != "":
			dry = ""
			_clear_dry()
		return
	if dry == "":
		_open_dry()
	if dry == "open" and _all_down("dry_watch_"):
		_clear_the_dry()
	_lay_dry()


func _open_dry() -> void:
	dry = "open"
	world.add_journal("JOURNAL_DRY")
	Events.notify.emit(Loc.t("MSG_DRY"), &"good")
	if fort == "spared":
		world.add_journal("JOURNAL_DRY_ECHO")
		Events.notify.emit(Loc.t("MSG_DRY_ECHO"), &"warn")


func _clear_the_dry() -> void:
	dry = "cleared"
	world.add_journal("JOURNAL_DRY_OPEN")
	Events.notify.emit(Loc.t("MSG_DRY_OPEN"), &"good")


func _dry_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _dry_bank() -> Vector2:
	var best := STEPPE
	var best_score := -INF
	var toward := LAKE - STEPPE
	if toward.length() < 1.0:
		toward = Vector2(-1, 0)
	toward = toward.normalized()
	for ring in [0.0, 80.0, 160.0, 240.0, 320.0]:
		var samples := 1 if ring == 0.0 else 12
		for s in samples:
			var a := TAU * float(s) / float(samples)
			var p: Vector2 = STEPPE + Vector2(cos(a), sin(a)) * ring
			if not _dry(p.x, p.y):
				continue
			var grass := float(world.steppe_at(p.x, p.y))
			var lake_side := 0.0
			if ring > 1.0:
				lake_side = toward.dot((p - STEPPE).normalized())
			var score := grass * 6.0 + lake_side * 0.35
			if score > best_score:
				best_score = score
				best = p
		if best_score > 1.5:
			break
	if best_score < 0.0:
		best = _step_onto(STEPPE, toward, 40.0)
	return best


func _dry_dir() -> Vector2:
	var dir := _dry_bank() - LAKE
	if dir.length() < 1.0:
		dir = Vector2(1, 0)
	return dir.normalized()


func _lay_dry() -> void:
	if dry != "open" and dry != "cleared":
		return
	_ensure_dry_canopy()
	_ensure_dry_trapper()
	_ensure_dry_trap()
	if dry == "open":
		_ensure_dry_stakes()
		_ensure_dry_watch()
	else:
		_free_dry("dry_stake_")
		_free_dry("dry_watch_")
		_ensure_dry_marks()


func _ensure_dry_canopy() -> void:
	if world.structures_root.get_node_or_null("dry_canopy") != null:
		return
	var at := _dry_bank()
	var pos: Vector3 = world.ground_point(at.x, at.y)
	world.spawn_structure(&"piece", Transform3D(Basis(), pos),
		{"piece": "canopy", "built": true}, "dry_canopy")


func _ensure_dry_trapper() -> void:
	if get_node_or_null("trapper") != null:
		return
	var side := Vector2(-_dry_dir().y, _dry_dir().x)
	var at := _step_onto(_dry_bank(), side, 4.0)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "trapper"
	person.set("name_key", "NPC_STEPPE")
	person.set("model_path", MALE)
	person.set("lines", TRAP_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_dry_trap() -> void:
	if get_node_or_null("dry_trap_0") != null:
		return
	var dir := _dry_dir()
	var side := Vector2(-dir.y, dir.x)
	var at := _step_onto(_dry_bank(), dir, 7.0)
	at = _step_onto(at, side, 3.4)
	var n := Node3D.new()
	n.name = "dry_trap_0"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
	for i in 3:
		var stake := Graybox.part(n, Graybox.cylinder(0.03, 0.05, 1.1), Color(0.42, 0.32, 0.18), Vector3(-0.35 + float(i) * 0.32, 0.28, 0.1), Vector3(78, float(i) * 16.0, 24))
		stake.visibility_range_end = 28.0
	var caught := Graybox.part(n, Graybox.box(Vector3(0.55, 0.16, 0.28)), Color(0.28, 0.2, 0.14), Vector3(0, 0.1, 0.2))
	caught.visibility_range_end = 28.0


func _ensure_dry_stakes() -> void:
	if get_node_or_null("dry_stake_0") != null:
		return
	var dir := _dry_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in 4:
		var at := _step_onto(_dry_bank(), dir, 12.0)
		at = _step_onto(at, side, -3.0 + float(i) * 2.0)
		var n := Node3D.new()
		n.name = "dry_stake_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var stake := Graybox.part(n, Graybox.cylinder(0.035, 0.05, 1.35), Color(0.55, 0.46, 0.28), Vector3(0, 0.55, 0), Vector3(8, 0, 0))
		stake.visibility_range_end = 32.0


func _ensure_dry_marks() -> void:
	if get_node_or_null("dry_mark_0") != null:
		return
	var dir := _dry_dir()
	for i in 3:
		var here := _step_onto(_dry_bank(), dir, 16.0 + float(i) * 12.0)
		var n := Node3D.new()
		n.name = "dry_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.55), Color(0.46, 0.36, 0.2), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.72, 0.64, 0.42), Vector3(0, 0.09, 0.26))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_dry_watch() -> void:
	if _living("dry_watch_") > 0:
		return
	_free_dry("dry_watch_")
	var bank := _dry_bank()
	var home: Vector3 = world.ground_point(bank.x, bank.y)
	_dry_group = TribeGroup.new("dry", &"varkai", home, home)
	_dry_group.guards = true
	var dir := _dry_dir()
	for i in _dry_count():
		var at := _step_onto(bank, dir, 8.0 + float(i) * 3.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("dry_watch_%d" % i, &"varkai", "NM2" if i == 0 else "NM3", world.factions, world, pos, pos, 9400 + i)
		n.group = _dry_group
		n.name = "dry_watch_%d" % i
		_dry_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_dry(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _dry_group:
			_dry_group.members.erase(c)
		c.free()


func _clear_dry() -> void:
	_free_dry("dry_watch_")
	_free_dry("dry_stake_")
	_free_dry("dry_mark_")
	_free_dry("dry_trap_")
	_free_node("trapper")
	_dry_group = null
	if world != null and world.structures_root != null:
		var hut: Node = world.structures_root.get_node_or_null("dry_canopy")
		if hut:
			hut.free()


func _mind_mound() -> void:
	if dry != "cleared":
		if mound != "":
			mound = ""
			_clear_mound()
		return
	if mound == "":
		_open_mound()
	if mound == "open" and _all_down("mound_watch_"):
		_quiet_the_mound()
	_lay_mound()


func _open_mound() -> void:
	mound = "open"
	world.add_journal("JOURNAL_MOUND")
	Events.notify.emit(Loc.t("MSG_MOUND"), &"warn")
	if fort == "spared":
		world.add_journal("JOURNAL_MOUND_ECHO")
		Events.notify.emit(Loc.t("MSG_MOUND_ECHO"), &"warn")


func _quiet_the_mound() -> void:
	mound = "quiet"
	_douse("wind_fire")
	world.add_journal("JOURNAL_MOUND_QUIET")
	Events.notify.emit(Loc.t("MSG_MOUND_QUIET"), &"good")


func _mound_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _mound_spot() -> Vector2:
	var origin := _step_onto(_dry_bank(), _dry_dir(), 78.0)
	var best := origin
	var best_h: float = world.height_at(origin.x, origin.y)
	for ring in [8.0, 16.0, 28.0]:
		for s in 8:
			var a := TAU * float(s) / 8.0
			var p: Vector2 = origin + Vector2(cos(a), sin(a)) * ring
			if not _dry(p.x, p.y):
				continue
			var h: float = world.height_at(p.x, p.y)
			if h > best_h:
				best_h = h
				best = p
	return best


func _lay_mound() -> void:
	if mound != "open" and mound != "quiet":
		return
	_ensure_wind_fire()
	_ensure_mound_pole()
	_ensure_mound_lookout()
	_ensure_mound_marks()
	if mound == "open":
		_ensure_mound_watch()
	else:
		_free_mound("mound_watch_")


func _ensure_wind_fire() -> void:
	var fire := signal_fire("wind_fire")
	if fire == null:
		var at := _mound_spot()
		var pos: Vector3 = world.ground_point(at.x, at.y)
		world.spawn_structure(&"campfire", Transform3D(Basis(), pos), {
			"fuel": Campfire.MAX_FUEL, "lit": true, "eternal": true,
			"fx_preset": "ceremonial", "fx_size": 1.4,
		}, "wind_fire")
		fire = signal_fire("wind_fire")
	if mound == "quiet":
		_douse("wind_fire")
	elif fire != null and not fire.is_lit():
		fire.eternal = true
		fire.fuel = Campfire.MAX_FUEL
		fire.ignite()


func _ensure_mound_pole() -> void:
	if get_node_or_null("mound_pole") != null:
		return
	var dir := _dry_dir()
	var side := Vector2(-dir.y, dir.x)
	var at := _step_onto(_mound_spot(), side, 2.2)
	var n := Node3D.new()
	n.name = "mound_pole"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	var pole := Graybox.part(n, Graybox.cylinder(0.08, 0.12, 3.4), Color(0.42, 0.36, 0.24), Vector3(0, 1.7, 0))
	pole.visibility_range_end = 48.0


func _ensure_mound_lookout() -> void:
	if get_node_or_null("lookout") != null:
		return
	var dir := _dry_dir()
	var side := Vector2(-dir.y, dir.x)
	var at := _step_onto(_mound_spot(), -side, 3.2)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "lookout"
	person.set("name_key", "NPC_MOUND")
	person.set("model_path", FEMALE)
	person.set("lines", MOUND_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_mound_marks() -> void:
	if get_node_or_null("mound_mark_0") != null:
		return
	var dir := _dry_dir()
	for i in 3:
		var here := _step_onto(_dry_bank(), dir, 36.0 + float(i) * 14.0)
		var n := Node3D.new()
		n.name = "mound_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.55), Color(0.46, 0.36, 0.2), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.78, 0.7, 0.48), Vector3(0, 0.09, 0.26))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_mound_watch() -> void:
	if _living("mound_watch_") > 0:
		return
	_free_mound("mound_watch_")
	var spot := _mound_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_mound_group = TribeGroup.new("mound", &"varkai", home, home)
	_mound_group.guards = true
	var dir := _dry_dir()
	for i in _mound_count():
		var at := _step_onto(spot, dir, 4.0 + float(i) * 3.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("mound_watch_%d" % i, &"varkai", "NM1" if i == 0 else "NM3", world.factions, world, pos, pos, 9500 + i)
		n.group = _mound_group
		n.name = "mound_watch_%d" % i
		_mound_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_mound(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _mound_group:
			_mound_group.members.erase(c)
		c.free()


func _clear_mound() -> void:
	_free_mound("mound_watch_")
	_free_mound("mound_mark_")
	_free_node("lookout")
	_free_node("mound_pole")
	_mound_group = null
	if world != null and world.structures_root != null:
		var hut: Node = world.structures_root.get_node_or_null("wind_fire")
		if hut:
			hut.free()


func _mind_deer() -> void:
	if mound != "quiet":
		if deer != "":
			deer = ""
			_clear_deer()
		return
	if deer == "":
		_open_deer()
	if deer == "open" and _all_down("deer_watch_"):
		_hide_the_path()
	_lay_deer()


func _open_deer() -> void:
	deer = "open"
	world.add_journal("JOURNAL_DEER")
	Events.notify.emit(Loc.t("MSG_DEER"), &"good")
	if fort == "spared":
		world.add_journal("JOURNAL_DEER_ECHO")
		Events.notify.emit(Loc.t("MSG_DEER_ECHO"), &"warn")


func _hide_the_path() -> void:
	deer = "hidden"
	world.add_journal("JOURNAL_DEER_HIDDEN")
	Events.notify.emit(Loc.t("MSG_DEER_HIDDEN"), &"good")


func _deer_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _deer_bank() -> Vector2:
	var best := TAVREN
	var best_score := -INF
	for ring in [0.0, 90.0, 180.0, 280.0, 400.0]:
		var samples := 1 if ring == 0.0 else 12
		for s in samples:
			var a := TAU * float(s) / float(samples)
			var p: Vector2 = TAVREN + Vector2(cos(a), sin(a)) * ring
			if not ForestWorld.in_playable(p.x, p.y) or not _dry(p.x, p.y):
				continue
			var wood := float(world.painted_forest_at(p.x, p.y))
			var score: float = wood * 6.0 - float(ring) * 0.0008
			if score > best_score:
				best_score = score
				best = p
		if best_score > 1.4:
			break
	if best_score < 0.0:
		best = _step_onto(TAVREN, Vector2(1, 0), 40.0)
	return best


func _deer_dir() -> Vector2:
	var dir := _deer_bank() - STEPPE
	if dir.length() < 1.0:
		dir = Vector2(-1, -1)
	return dir.normalized()


func _lay_deer() -> void:
	if deer != "open" and deer != "hidden":
		return
	_ensure_deer_blind()
	_ensure_deer_tracker()
	_ensure_deer_hooves()
	if deer == "open":
		_free_deer("deer_cover_")
		_ensure_deer_screen()
		_ensure_deer_watch()
	else:
		_free_deer("deer_screen_")
		_free_deer("deer_watch_")
		_ensure_deer_cover()


func _ensure_deer_blind() -> void:
	if get_node_or_null("deer_blind") != null:
		return
	var at := _deer_bank()
	var n := Node3D.new()
	n.name = "deer_blind"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	n.look_at(n.global_position + Vector3(_deer_dir().x, 0, _deer_dir().y), Vector3.UP)
	var left := Graybox.part(n, Graybox.cylinder(0.05, 0.08, 2.4), Color(0.28, 0.2, 0.12), Vector3(-0.35, 0.7, 0), Vector3(0, 0, 28))
	var right := Graybox.part(n, Graybox.cylinder(0.05, 0.08, 2.4), Color(0.28, 0.2, 0.12), Vector3(0.35, 0.7, 0), Vector3(0, 0, -28))
	left.visibility_range_end = 32.0
	right.visibility_range_end = 32.0


func _ensure_deer_tracker() -> void:
	if get_node_or_null("tracker") != null:
		return
	var side := Vector2(-_deer_dir().y, _deer_dir().x)
	var at := _step_onto(_deer_bank(), side, 3.6)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "tracker"
	person.set("name_key", "NPC_DEER")
	person.set("model_path", MALE)
	person.set("lines", DEER_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_deer_hooves() -> void:
	if get_node_or_null("deer_hoof_0") != null:
		return
	var dir := _deer_dir()
	for i in 4:
		var at := _step_onto(_deer_bank(), dir, 6.0 + float(i) * 7.0)
		var n := Node3D.new()
		n.name = "deer_hoof_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var left := Graybox.part(n, Graybox.box(Vector3(0.07, 0.02, 0.12)), Color(0.22, 0.16, 0.1), Vector3(-0.08, 0.02, 0))
		var right := Graybox.part(n, Graybox.box(Vector3(0.07, 0.02, 0.12)), Color(0.22, 0.16, 0.1), Vector3(0.08, 0.02, 0.05))
		left.visibility_range_end = 18.0
		right.visibility_range_end = 18.0


func _ensure_deer_screen() -> void:
	if get_node_or_null("deer_screen_0") != null:
		return
	var dir := _deer_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in 3:
		var at := _step_onto(_deer_bank(), dir, 14.0 + float(i) * 2.2)
		at = _step_onto(at, side, -1.2 + float(i) * 1.2)
		var n := Node3D.new()
		n.name = "deer_screen_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		n.look_at(n.global_position + Vector3(side.x, 0, side.y), Vector3.UP)
		var limb := Graybox.part(n, Graybox.cylinder(0.05, 0.09, 2.1), Color(0.24, 0.32, 0.16), Vector3(0, 0.45, 0), Vector3(78, 0, 12))
		limb.visibility_range_end = 28.0


func _ensure_deer_cover() -> void:
	if get_node_or_null("deer_cover_0") != null:
		return
	var dir := _deer_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in 3:
		var at := _step_onto(_deer_bank(), dir, 10.0 + float(i) * 4.0)
		at = _step_onto(at, side if i != 1 else -side, 1.4)
		var n := Node3D.new()
		n.name = "deer_cover_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var brush := Graybox.part(n, Graybox.cylinder(0.2, 0.45, 0.9), Color(0.2, 0.32, 0.14), Vector3(0, 0.4, 0))
		brush.visibility_range_end = 26.0


func _ensure_deer_watch() -> void:
	if _living("deer_watch_") > 0:
		return
	_free_deer("deer_watch_")
	var bank := _deer_bank()
	var home: Vector3 = world.ground_point(bank.x, bank.y)
	_deer_group = TribeGroup.new("deer", &"varkai", home, home)
	_deer_group.guards = true
	var dir := _deer_dir()
	for i in _deer_count():
		var at := _step_onto(bank, dir, 9.0 + float(i) * 3.0)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("deer_watch_%d" % i, &"varkai", "NM3" if i == 0 else "NM2", world.factions, world, pos, pos, 9600 + i)
		n.group = _deer_group
		n.name = "deer_watch_%d" % i
		_deer_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_deer(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _deer_group:
			_deer_group.members.erase(c)
		c.free()


func _clear_deer() -> void:
	_free_deer("deer_watch_")
	_free_deer("deer_hoof_")
	_free_deer("deer_screen_")
	_free_deer("deer_cover_")
	_free_node("tracker")
	_free_node("deer_blind")
	_deer_group = null


func _mind_oak() -> void:
	if deer != "hidden":
		if oak != "":
			oak = ""
			_clear_oak()
		return
	if oak == "":
		_open_oak()
	if oak == "open" and _all_down("oak_watch_"):
		_open_the_flank()
	_lay_oak()


func _open_oak() -> void:
	oak = "open"
	world.add_journal("JOURNAL_OAK")
	Events.notify.emit(Loc.t("MSG_OAK"), &"good")
	if fort == "spared":
		world.add_journal("JOURNAL_OAK_ECHO")
		Events.notify.emit(Loc.t("MSG_OAK_ECHO"), &"warn")


func _open_the_flank() -> void:
	oak = "flank"
	world.add_journal("JOURNAL_OAK_FLANK")
	Events.notify.emit(Loc.t("MSG_OAK_FLANK"), &"good")


func _oak_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _oak_spot() -> Vector2:
	return _step_onto(_deer_bank(), _deer_dir(), 74.0)


func _oak_side() -> Vector2:
	var dir := _deer_dir()
	return Vector2(-dir.y, dir.x)


func _lay_oak() -> void:
	if oak != "open" and oak != "flank":
		return
	_ensure_oak_trunk()
	_ensure_oak_shade()
	if oak == "open":
		_free_oak("oak_mark_")
		_ensure_oak_watch()
	else:
		_free_oak("oak_watch_")
		_ensure_oak_marks()


func _ensure_oak_trunk() -> void:
	if get_node_or_null("oak_trunk") != null:
		return
	var at := _oak_spot()
	var n := Node3D.new()
	n.name = "oak_trunk"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	var trunk := Graybox.part(n, Graybox.cylinder(0.55, 0.75, 4.4), Color(0.32, 0.22, 0.12), Vector3(0, 2.2, 0))
	var limb := Graybox.part(n, Graybox.cylinder(0.1, 0.16, 2.6), Color(0.22, 0.32, 0.14), Vector3(0.4, 3.2, 0), Vector3(0, 0, 70))
	var other := Graybox.part(n, Graybox.cylinder(0.08, 0.14, 2.2), Color(0.2, 0.3, 0.13), Vector3(-0.3, 3.5, 0.2), Vector3(18, 0, -64))
	trunk.visibility_range_end = 48.0
	limb.visibility_range_end = 40.0
	other.visibility_range_end = 40.0


func _ensure_oak_shade() -> void:
	if get_node_or_null("shade") != null:
		return
	var at := _step_onto(_oak_spot(), -_oak_side(), 3.4)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "shade"
	person.set("name_key", "NPC_OAK")
	person.set("model_path", FEMALE)
	person.set("lines", OAK_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_oak_marks() -> void:
	if get_node_or_null("oak_mark_0") != null:
		return
	var side := _oak_side()
	for i in 3:
		var here := _step_onto(_oak_spot(), side, 8.0 + float(i) * 10.0)
		var n := Node3D.new()
		n.name = "oak_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(side.x, 0, side.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.55), Color(0.3, 0.22, 0.12), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.62, 0.7, 0.4), Vector3(0, 0.09, 0.26))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_oak_watch() -> void:
	if _living("oak_watch_") > 0:
		return
	_free_oak("oak_watch_")
	var spot := _oak_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_oak_group = TribeGroup.new("oak", &"varkai", home, home)
	_oak_group.guards = true
	var dir := _deer_dir()
	for i in _oak_count():
		var at := _step_onto(spot, dir, 4.0 + float(i) * 2.6)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("oak_watch_%d" % i, &"varkai", "NM1" if i == 0 else "NM2", world.factions, world, pos, pos, 9700 + i)
		n.group = _oak_group
		n.name = "oak_watch_%d" % i
		_oak_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_oak(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _oak_group:
			_oak_group.members.erase(c)
		c.free()


func _clear_oak() -> void:
	_free_oak("oak_watch_")
	_free_oak("oak_mark_")
	_free_node("shade")
	_free_node("oak_trunk")
	_oak_group = null


func _mind_gap() -> void:
	if oak != "flank":
		if gap != "":
			gap = ""
			_clear_gap()
		return
	if gap == "":
		_block_the_gap()
	if gap == "blocked" and _all_down("gap_watch_"):
		_open_the_gap()
	_lay_gap()


func _block_the_gap() -> void:
	gap = "blocked"
	world.add_journal("JOURNAL_PASS")
	Events.notify.emit(Loc.t("MSG_PASS"), &"warn")
	if fort == "spared":
		world.add_journal("JOURNAL_PASS_ECHO")
		Events.notify.emit(Loc.t("MSG_PASS_ECHO"), &"warn")


func _open_the_gap() -> void:
	gap = "open"
	world.add_journal("JOURNAL_PASS_OPEN")
	Events.notify.emit(Loc.t("MSG_PASS_OPEN"), &"good")


func _gap_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _gap_bank() -> Vector2:
	var best := KHARUM
	var best_score := -INF
	for ring in [0.0, 80.0, 160.0, 260.0, 380.0]:
		var samples := 1 if ring == 0.0 else 12
		for s in samples:
			var a := TAU * float(s) / float(samples)
			var p: Vector2 = KHARUM + Vector2(cos(a), sin(a)) * ring
			if not _dry(p.x, p.y):
				continue
			var h: float = world.height_at(p.x, p.y)
			var rock: float = world.montane_at(p.x, p.y, h)
			var score: float = rock * 8.0 + h * 0.02 - float(ring) * 0.0006
			if score > best_score:
				best_score = score
				best = p
		if best_score > 2.0:
			break
	if best_score < 0.0:
		best = _step_onto(KHARUM, Vector2(0, 1), 40.0)
	return best


func _gap_dir() -> Vector2:
	var dir := _gap_bank() - TAVREN
	if dir.length() < 1.0:
		dir = Vector2(1, 0)
	return dir.normalized()


func _lay_gap() -> void:
	if gap != "blocked" and gap != "open":
		return
	_ensure_gap_posts()
	_ensure_gap_mason()
	if gap == "blocked":
		_free_gap("gap_mark_")
		_ensure_gap_stones()
		_ensure_gap_watch()
	else:
		_free_gap("gap_stone_")
		_free_gap("gap_watch_")
		_ensure_gap_marks()


func _ensure_gap_posts() -> void:
	if get_node_or_null("gap_post_0") != null:
		return
	var dir := _gap_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in 2:
		var at := _step_onto(_gap_bank(), side if i == 0 else -side, 3.2)
		var n := Node3D.new()
		n.name = "gap_post_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var post := Graybox.part(n, Graybox.cylinder(0.28, 0.4, 3.2), Color(0.46, 0.44, 0.4), Vector3(0, 1.6, 0))
		post.visibility_range_end = 42.0


func _ensure_gap_stones() -> void:
	if get_node_or_null("gap_stone_0") != null:
		return
	var dir := _gap_dir()
	var side := Vector2(-dir.y, dir.x)
	for i in 3:
		var at := _step_onto(_gap_bank(), side, -1.4 + float(i) * 1.4)
		var n := Node3D.new()
		n.name = "gap_stone_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		n.global_position = pos
		var stone := Graybox.part(n, Graybox.box(Vector3(0.7, 0.55, 0.6)), Color(0.4, 0.38, 0.35), Vector3(0, 0.3, 0))
		stone.visibility_range_end = 32.0


func _ensure_gap_mason() -> void:
	if get_node_or_null("mason") != null:
		return
	var side := Vector2(-_gap_dir().y, _gap_dir().x)
	var at := _step_onto(_gap_bank(), side, 5.4)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "mason"
	person.set("name_key", "NPC_STONE")
	person.set("model_path", MALE)
	person.set("lines", PASS_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_gap_marks() -> void:
	if get_node_or_null("gap_mark_0") != null:
		return
	var dir := _gap_dir()
	for i in 3:
		var here := _step_onto(_gap_bank(), dir, 8.0 + float(i) * 10.0)
		var n := Node3D.new()
		n.name = "gap_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.55), Color(0.4, 0.38, 0.34), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.72, 0.7, 0.64), Vector3(0, 0.09, 0.26))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_gap_watch() -> void:
	if _living("gap_watch_") > 0:
		return
	_free_gap("gap_watch_")
	var bank := _gap_bank()
	var home: Vector3 = world.ground_point(bank.x, bank.y)
	_gap_group = TribeGroup.new("gap", &"varkai", home, home)
	_gap_group.guards = true
	var dir := _gap_dir()
	for i in _gap_count():
		var at := _step_onto(bank, dir, 5.0 + float(i) * 2.4)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("gap_watch_%d" % i, &"varkai", "NM2" if i == 0 else "NM1", world.factions, world, pos, pos, 9800 + i)
		n.group = _gap_group
		n.name = "gap_watch_%d" % i
		_gap_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_gap(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _gap_group:
			_gap_group.members.erase(c)
		c.free()


func _clear_gap() -> void:
	_free_gap("gap_watch_")
	_free_gap("gap_stone_")
	_free_gap("gap_mark_")
	_free_gap("gap_post_")
	_free_node("mason")
	_gap_group = null


func _mind_mouth() -> void:
	if gap != "open":
		if mouth != "":
			mouth = ""
			_clear_mouth()
		return
	if mouth == "":
		_shut_the_mouth()
	if mouth == "shut" and _all_down("mouth_watch_"):
		_open_the_mouth()
	_lay_mouth()


func _shut_the_mouth() -> void:
	mouth = "shut"
	world.add_journal("JOURNAL_MOUTH")
	Events.notify.emit(Loc.t("MSG_MOUTH"), &"warn")
	if fort == "spared":
		world.add_journal("JOURNAL_MOUTH_ECHO")
		Events.notify.emit(Loc.t("MSG_MOUTH_ECHO"), &"warn")


func _open_the_mouth() -> void:
	mouth = "open"
	world.add_journal("JOURNAL_MOUTH_OPEN")
	Events.notify.emit(Loc.t("MSG_MOUTH_OPEN"), &"good")


func _mouth_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _mouth_spot() -> Vector2:
	return _step_onto(_gap_bank(), _gap_dir(), 62.0)


func _lay_mouth() -> void:
	if mouth != "shut" and mouth != "open":
		return
	_ensure_mouth_frame()
	_ensure_mouth_delver()
	if mouth == "shut":
		_free_mouth("mouth_mark_")
		_ensure_mouth_slab()
		_ensure_mouth_watch()
	else:
		_free_node("mouth_slab")
		_free_mouth("mouth_watch_")
		_ensure_mouth_marks()


func _ensure_mouth_frame() -> void:
	if get_node_or_null("mouth_frame") != null:
		return
	var at := _mouth_spot()
	var n := Node3D.new()
	n.name = "mouth_frame"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	n.look_at(n.global_position + Vector3(_gap_dir().x, 0, _gap_dir().y), Vector3.UP)
	var left := Graybox.part(n, Graybox.cylinder(0.22, 0.3, 2.6), Color(0.38, 0.36, 0.33), Vector3(-0.9, 1.3, 0))
	var right := Graybox.part(n, Graybox.cylinder(0.22, 0.3, 2.6), Color(0.38, 0.36, 0.33), Vector3(0.9, 1.3, 0))
	var lintel := Graybox.part(n, Graybox.box(Vector3(2.2, 0.35, 0.5)), Color(0.42, 0.4, 0.36), Vector3(0, 2.55, 0))
	var dark := Graybox.part(n, Graybox.box(Vector3(1.3, 1.7, 0.35)), Color(0.02, 0.02, 0.025), Vector3(0, 1.15, -0.15))
	left.visibility_range_end = 40.0
	right.visibility_range_end = 40.0
	lintel.visibility_range_end = 40.0
	dark.visibility_range_end = 36.0


func _ensure_mouth_slab() -> void:
	if get_node_or_null("mouth_slab") != null:
		return
	var at := _mouth_spot()
	var n := Node3D.new()
	n.name = "mouth_slab"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	n.look_at(n.global_position + Vector3(_gap_dir().x, 0, _gap_dir().y), Vector3.UP)
	var slab := Graybox.part(n, Graybox.box(Vector3(1.5, 1.9, 0.22)), Color(0.5, 0.48, 0.44), Vector3(0, 1.05, 0.2))
	slab.visibility_range_end = 36.0


func _ensure_mouth_delver() -> void:
	if get_node_or_null("delver") != null:
		return
	var side := Vector2(-_gap_dir().y, _gap_dir().x)
	var at := _step_onto(_mouth_spot(), side, 3.6)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "delver"
	person.set("name_key", "NPC_MOUTH")
	person.set("model_path", FEMALE)
	person.set("lines", MOUTH_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_mouth_marks() -> void:
	if get_node_or_null("mouth_mark_0") != null:
		return
	var dir := _gap_dir()
	for i in 3:
		var here := _step_onto(_mouth_spot(), dir, 4.0 + float(i) * 8.0)
		var n := Node3D.new()
		n.name = "mouth_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.55), Color(0.36, 0.34, 0.3), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.62, 0.6, 0.54), Vector3(0, 0.09, 0.26))
		log.visibility_range_end = 22.0
		cut.visibility_range_end = 22.0


func _ensure_mouth_watch() -> void:
	if _living("mouth_watch_") > 0:
		return
	_free_mouth("mouth_watch_")
	var spot := _mouth_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_mouth_group = TribeGroup.new("mouth", &"varkai", home, home)
	_mouth_group.guards = true
	var dir := _gap_dir()
	for i in _mouth_count():
		var at := _step_onto(spot, -dir, 3.0 + float(i) * 2.2)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("mouth_watch_%d" % i, &"varkai", "NM3" if i == 0 else "NM1", world.factions, world, pos, pos, 9900 + i)
		n.group = _mouth_group
		n.name = "mouth_watch_%d" % i
		_mouth_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_mouth(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _mouth_group:
			_mouth_group.members.erase(c)
		c.free()


func _clear_mouth() -> void:
	_free_mouth("mouth_watch_")
	_free_mouth("mouth_mark_")
	_free_node("mouth_slab")
	_free_node("mouth_frame")
	_free_node("delver")
	_mouth_group = null


func _mind_hall() -> void:
	if mouth != "open":
		if hall != "":
			hall = ""
			_clear_hall()
		return
	if hall == "":
		_hold_the_hall()
	if hall == "held" and _all_down("hall_watch_"):
		_take_the_hall()
	_lay_hall()


func _hold_the_hall() -> void:
	hall = "held"
	world.add_journal("JOURNAL_HALL")
	Events.notify.emit(Loc.t("MSG_HALL"), &"warn")
	if fort == "spared":
		world.add_journal("JOURNAL_HALL_ECHO")
		Events.notify.emit(Loc.t("MSG_HALL_ECHO"), &"warn")


func _take_the_hall() -> void:
	hall = "taken"
	world.add_journal("JOURNAL_HALL_TAKEN")
	Events.notify.emit(Loc.t("MSG_HALL_TAKEN"), &"good")


func _hall_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _hall_spot() -> Vector2:
	return _step_onto(_mouth_spot(), _gap_dir(), 38.0)


func _lay_hall() -> void:
	if hall != "held" and hall != "taken":
		return
	_ensure_hall_roof()
	_ensure_hall_fire()
	_ensure_hall_warden()
	if hall == "held":
		_free_hall("hall_mark_")
		_ensure_hall_watch()
	else:
		_free_hall("hall_watch_")
		_ensure_hall_marks()


func _ensure_hall_roof() -> void:
	if get_node_or_null("hall_roof") != null:
		return
	var at := _hall_spot()
	var n := Node3D.new()
	n.name = "hall_roof"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	var slab := Graybox.part(n, Graybox.box(Vector3(4.2, 0.28, 3.4)), Color(0.34, 0.32, 0.3), Vector3(0, 2.5, 0))
	var floor := Graybox.part(n, Graybox.box(Vector3(3.6, 0.06, 2.8)), Color(0.16, 0.15, 0.14), Vector3(0, 0.04, 0))
	slab.visibility_range_end = 42.0
	floor.visibility_range_end = 28.0


func _ensure_hall_fire() -> void:
	var fire := signal_fire("hall_fire")
	if fire == null:
		var at := _hall_spot()
		var pos: Vector3 = world.ground_point(at.x, at.y)
		world.spawn_structure(&"campfire", Transform3D(Basis(), pos), {
			"fuel": Campfire.MAX_FUEL, "lit": true, "eternal": true,
			"fx_preset": "ceremonial", "fx_size": 1.2,
		}, "hall_fire")
		fire = signal_fire("hall_fire")
	if hall == "taken":
		_douse("hall_fire")
	elif fire != null and not fire.is_lit():
		fire.eternal = true
		fire.fuel = Campfire.MAX_FUEL
		fire.ignite()


func _ensure_hall_warden() -> void:
	if get_node_or_null("warden") != null:
		return
	var side := Vector2(-_gap_dir().y, _gap_dir().x)
	var at := _step_onto(_hall_spot(), side, 2.4)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "warden"
	person.set("name_key", "NPC_HALL")
	person.set("model_path", MALE)
	person.set("lines", HALL_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_hall_marks() -> void:
	if get_node_or_null("hall_mark_0") != null:
		return
	var dir := _gap_dir()
	for i in 3:
		var here := _step_onto(_hall_spot(), dir, 3.0 + float(i) * 6.0)
		var n := Node3D.new()
		n.name = "hall_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.5), Color(0.36, 0.34, 0.3), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.62, 0.6, 0.54), Vector3(0, 0.09, 0.22))
		log.visibility_range_end = 20.0
		cut.visibility_range_end = 20.0


func _ensure_hall_watch() -> void:
	if _living("hall_watch_") > 0:
		return
	_free_hall("hall_watch_")
	var spot := _hall_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_hall_group = TribeGroup.new("hall", &"kharum", home, home)
	_hall_group.guards = true
	var dir := _gap_dir()
	for i in _hall_count():
		var at := _step_onto(spot, -dir, 1.6 + float(i) * 1.8)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("hall_watch_%d" % i, &"kharum", "NM2" if i == 0 else "NM3", world.factions, world, pos, pos, 10000 + i)
		n.group = _hall_group
		n.name = "hall_watch_%d" % i
		_hall_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_hall(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _hall_group:
			_hall_group.members.erase(c)
		c.free()


func _clear_hall() -> void:
	_free_hall("hall_watch_")
	_free_hall("hall_mark_")
	_free_node("hall_roof")
	_free_node("warden")
	_hall_group = null
	if world != null and world.structures_root != null:
		var hut: Node = world.structures_root.get_node_or_null("hall_fire")
		if hut:
			hut.free()


func _mind_cave() -> void:
	if hall != "taken":
		if cave != "":
			cave = ""
			_clear_cave()
		return
	if cave == "":
		_shut_the_cave()
	if cave == "shut" and _all_down("cave_watch_"):
		_open_the_cave()
	_lay_cave()


func _shut_the_cave() -> void:
	cave = "shut"
	world.add_journal("JOURNAL_CAVE")
	Events.notify.emit(Loc.t("MSG_CAVE"), &"warn")
	if fort == "spared":
		world.add_journal("JOURNAL_CAVE_ECHO")
		Events.notify.emit(Loc.t("MSG_CAVE_ECHO"), &"warn")


func _open_the_cave() -> void:
	cave = "open"
	world.add_journal("JOURNAL_CAVE_OPEN")
	Events.notify.emit(Loc.t("MSG_CAVE_OPEN"), &"good")


func _cave_count() -> int:
	if fort == "spared":
		return 2
	return 1


func _cave_spot() -> Vector2:
	return _step_onto(_hall_spot(), _gap_dir(), 36.0)


func _lay_cave() -> void:
	if cave != "shut" and cave != "open":
		return
	_ensure_cave_arch()
	_ensure_cave_guide()
	if cave == "shut":
		_free_cave("cave_mark_")
		_ensure_cave_fall()
		_ensure_cave_watch()
	else:
		_free_node("cave_fall")
		_free_cave("cave_watch_")
		_ensure_cave_marks()


func _ensure_cave_arch() -> void:
	if get_node_or_null("cave_arch") != null:
		return
	var at := _cave_spot()
	var n := Node3D.new()
	n.name = "cave_arch"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	n.look_at(n.global_position + Vector3(_gap_dir().x, 0, _gap_dir().y), Vector3.UP)
	var left := Graybox.part(n, Graybox.cylinder(0.28, 0.36, 2.2), Color(0.22, 0.2, 0.18), Vector3(-1.05, 1.1, 0))
	var right := Graybox.part(n, Graybox.cylinder(0.28, 0.36, 2.2), Color(0.22, 0.2, 0.18), Vector3(1.05, 1.1, 0))
	var lintel := Graybox.part(n, Graybox.box(Vector3(2.5, 0.4, 0.7)), Color(0.26, 0.24, 0.22), Vector3(0, 2.2, 0))
	var dark := Graybox.part(n, Graybox.box(Vector3(1.5, 1.6, 0.4)), Color(0.01, 0.01, 0.012), Vector3(0, 0.95, -0.2))
	left.visibility_range_end = 40.0
	right.visibility_range_end = 40.0
	lintel.visibility_range_end = 40.0
	dark.visibility_range_end = 36.0


func _ensure_cave_fall() -> void:
	if get_node_or_null("cave_fall") != null:
		return
	var at := _cave_spot()
	var n := Node3D.new()
	n.name = "cave_fall"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	n.look_at(n.global_position + Vector3(_gap_dir().x, 0, _gap_dir().y), Vector3.UP)
	var a := Graybox.part(n, Graybox.box(Vector3(1.1, 0.7, 0.8)), Color(0.4, 0.38, 0.34), Vector3(-0.45, 0.4, 0.15))
	var b := Graybox.part(n, Graybox.box(Vector3(0.9, 0.55, 0.7)), Color(0.46, 0.44, 0.4), Vector3(0.5, 0.32, 0.05))
	var c := Graybox.part(n, Graybox.box(Vector3(0.7, 0.4, 0.55)), Color(0.34, 0.32, 0.3), Vector3(0.05, 0.85, 0.1))
	a.visibility_range_end = 36.0
	b.visibility_range_end = 36.0
	c.visibility_range_end = 36.0


func _ensure_cave_guide() -> void:
	if get_node_or_null("guide") != null:
		return
	var side := Vector2(-_gap_dir().y, _gap_dir().x)
	var at := _step_onto(_cave_spot(), side, 3.6)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person: StaticBody3D = StoryPerson.new()
	person.name = "guide"
	person.set("name_key", "NPC_CAVE")
	person.set("model_path", FEMALE)
	person.set("lines", CAVE_LINES)
	add_child(person)
	person.global_position = pos


func _ensure_cave_marks() -> void:
	if get_node_or_null("cave_mark_0") != null:
		return
	var dir := _gap_dir()
	for i in 3:
		var here := _step_onto(_cave_spot(), dir, 4.0 + float(i) * 7.0)
		var n := Node3D.new()
		n.name = "cave_mark_%d" % i
		add_child(n)
		var pos: Vector3 = world.ground_point(here.x, here.y)
		n.global_position = pos + Vector3(0, 0.02, 0)
		n.look_at(n.global_position + Vector3(dir.x, 0, dir.y), Vector3.UP)
		var log := Graybox.part(n, Graybox.cylinder(0.05, 0.07, 0.5), Color(0.32, 0.3, 0.28), Vector3(0, 0.08, 0), Vector3(90, 0, 0))
		var cut := Graybox.part(n, Graybox.box(Vector3(0.1, 0.05, 0.04)), Color(0.55, 0.52, 0.46), Vector3(0, 0.09, 0.22))
		log.visibility_range_end = 20.0
		cut.visibility_range_end = 20.0


func _ensure_cave_watch() -> void:
	if _living("cave_watch_") > 0:
		return
	_free_cave("cave_watch_")
	var spot := _cave_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_cave_group = TribeGroup.new("cave", &"kharum", home, home)
	_cave_group.guards = true
	var dir := _gap_dir()
	for i in _cave_count():
		var at := _step_onto(spot, -dir, 2.4 + float(i) * 1.8)
		var pos: Vector3 = world.ground_point(at.x, at.y)
		var n: HumanNPC = HumanNPC.new()
		n.setup("cave_watch_%d" % i, &"kharum", "NM3" if i == 0 else "NM2", world.factions, world, pos, pos, 10100 + i)
		n.group = _cave_group
		n.name = "cave_watch_%d" % i
		_cave_group.members.append(n)
		add_child(n)
		n.global_position = pos


func _free_cave(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _cave_group:
			_cave_group.members.erase(c)
		c.free()


func _clear_cave() -> void:
	_free_cave("cave_watch_")
	_free_cave("cave_mark_")
	_free_node("cave_fall")
	_free_node("cave_arch")
	_free_node("guide")
	_cave_group = null


func _mind_bear() -> void:
	if cave != "open":
		if bear != "":
			bear = ""
			_clear_bear()
		return
	if bear == "":
		_open_the_den()
	if bear == "den" and _bear_fell():
		_drop_the_bear()
	_lay_bear()


func _open_the_den() -> void:
	bear = "den"
	world.add_journal("JOURNAL_BEAR")
	Events.notify.emit(Loc.t("MSG_BEAR"), &"warn")
	if fort == "spared":
		world.add_journal("JOURNAL_BEAR_ECHO")
		Events.notify.emit(Loc.t("MSG_BEAR_ECHO"), &"warn")


func _drop_the_bear() -> void:
	bear = "down"
	world.add_journal("JOURNAL_BEAR_DOWN")
	Events.notify.emit(Loc.t("MSG_BEAR_DOWN"), &"good")


func _bear_fell() -> bool:
	var b := get_node_or_null("den_bear")
	if b == null or not b.has_method("is_dead") or not bool(b.is_dead()):
		return false
	if fort == "spared":
		return _all_down("den_watch_")
	return true


func _bear_spot() -> Vector2:
	return _step_onto(_cave_spot(), _gap_dir(), 28.0)


func _lay_bear() -> void:
	if bear != "den" and bear != "down":
		return
	_ensure_den_bones()
	_ensure_den_bear(bear == "down")
	if bear == "den" and fort == "spared":
		_ensure_den_watch()
	else:
		_free_den("den_watch_")


func _ensure_den_bones() -> void:
	if get_node_or_null("den_bone_0") != null:
		return
	var at := _bear_spot()
	var n := Node3D.new()
	n.name = "den_bone_0"
	add_child(n)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	n.global_position = pos
	var skull := Graybox.part(n, Graybox.box(Vector3(0.45, 0.28, 0.38)), Color(0.82, 0.78, 0.68), Vector3(0.4, 0.16, 0.2))
	var rib := Graybox.part(n, Graybox.box(Vector3(0.7, 0.08, 0.22)), Color(0.74, 0.7, 0.6), Vector3(-0.35, 0.08, -0.15))
	skull.visibility_range_end = 28.0
	rib.visibility_range_end = 28.0


func _ensure_den_bear(dead: bool) -> void:
	var node := get_node_or_null("den_bear")
	if node != null and not node.is_queued_for_deletion():
		if dead and node.has_method("is_dead") and not bool(node.is_dead()):
			node.die(&"player")
		if node.has_method("is_dead") and bool(node.is_dead()):
			node.remove_from_group("carcass")
			node.remove_from_group("animal")
			node.remove_from_group("interactable")
		return
	var at := _bear_spot()
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var beast := Animal.new()
	beast.name = "den_bear"
	beast.setup(&"bear", world, pos, 11007, "den_bear")
	beast.set_meta("cave_den", true)
	add_child(beast)
	beast.global_position = pos
	if dead:
		beast.die(&"player")
		beast.remove_from_group("carcass")
		beast.remove_from_group("animal")
		beast.remove_from_group("interactable")


func _ensure_den_watch() -> void:
	if _living("den_watch_") > 0:
		return
	_free_den("den_watch_")
	var spot := _bear_spot()
	var home: Vector3 = world.ground_point(spot.x, spot.y)
	_den_group = TribeGroup.new("den", &"kharum", home, home)
	_den_group.guards = true
	var side := Vector2(-_gap_dir().y, _gap_dir().x)
	var at := _step_onto(spot, side, 4.2)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var n: HumanNPC = HumanNPC.new()
	n.setup("den_watch_0", &"kharum", "NM1", world.factions, world, pos, pos, 10200)
	n.group = _den_group
	n.name = "den_watch_0"
	_den_group.members.append(n)
	add_child(n)
	n.global_position = pos


func _free_den(prefix: String) -> void:
	var gone: Array[Node] = []
	for c in get_children():
		if str(c.name).begins_with(prefix):
			gone.append(c)
	for c in gone:
		if _den_group:
			_den_group.members.erase(c)
		c.free()


func _clear_bear() -> void:
	var beast := get_node_or_null("den_bear")
	if beast:
		beast.remove_from_group("animal")
		beast.remove_from_group("carcass")
		beast.remove_from_group("interactable")
		beast.name = "den_bear_gone"
		beast.queue_free()
	_free_den("den_bone_")
	_free_den("den_watch_")
	_den_group = null


func _mind_ending() -> void:
	if bear != "down":
		if ending != "":
			ending = ""
			_clear_ending()
		return
	if ending == "":
		_open_the_choice()
	_lay_ending()


func _open_the_choice() -> void:
	ending = "choice"
	world.add_journal("JOURNAL_LAST")
	Events.notify.emit(Loc.t("MSG_LAST"), &"warn")


func _on_seal() -> void:
	if ending != "choice":
		return
	ending = "won"
	world.add_journal("JOURNAL_END_WON")
	Events.notify.emit(Loc.t("MSG_END_WON"), &"good")
	_show_ending()


func _on_leave() -> void:
	if ending != "choice":
		return
	ending = "lost"
	world.add_journal("JOURNAL_END_LOST")
	Events.notify.emit(Loc.t("MSG_END_LOST"), &"danger")
	_show_ending()


func _lay_ending() -> void:
	if ending != "choice" and ending != "won" and ending != "lost":
		return
	_ensure_last_word()
	_show_ending()


func _ensure_last_word() -> void:
	if get_node_or_null("last_word") != null:
		return
	var side := Vector2(-_gap_dir().y, _gap_dir().x)
	var at := _step_onto(_bear_spot(), -side, 3.2)
	var pos: Vector3 = world.ground_point(at.x, at.y)
	var person := LastWord.new()
	person.name = "last_word"
	person.sealed.connect(_on_seal)
	person.abandoned.connect(_on_leave)
	add_child(person)
	person.global_position = pos


func _show_ending() -> void:
	var up := ending == "won" or ending == "lost"
	if not up:
		_free_node("ending_card")
		_hold_player(false)
		return
	var card := get_node_or_null("ending_card")
	if card == null:
		card = _build_ending_card()
	var won := ending == "won"
	var title: Label = card.find_child("title", true, false)
	var body: Label = card.find_child("body", true, false)
	var dim: ColorRect = card.find_child("dim", true, false)
	title.text = Loc.t("END_WON_TITLE" if won else "END_LOST_TITLE")
	body.text = Loc.t("END_WON_BODY" if won else "END_LOST_BODY")
	title.add_theme_color_override("font_color", UITheme.GOLD_HI if won else UITheme.DANGER.lightened(0.2))
	dim.color = Color(0.04, 0.07, 0.045, 0.92) if won else Color(0.14, 0.02, 0.015, 0.93)
	_hold_player(true)


func _build_ending_card() -> CanvasLayer:
	var card := CanvasLayer.new()
	card.name = "ending_card"
	card.layer = 30
	add_child(card)
	var veil := Control.new()
	veil.name = "veil"
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_child(veil)
	var dim := ColorRect.new()
	dim.name = "dim"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.custom_minimum_size = Vector2(640, 0)
	center.add_child(box)
	var title := UITheme.caption("", 42, UITheme.GOLD_HI, 600)
	title.name = "title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var body := UITheme.caption("", 20, Color(UITheme.BONE, 0.92), 500)
	body.name = "body"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.custom_minimum_size = Vector2(640, 0)
	box.add_child(body)
	var leave := Button.new()
	leave.name = "leave"
	leave.text = Loc.t("MENU_MAIN_MENU")
	leave.pressed.connect(func() -> void: Game.to_main_menu())
	box.add_child(leave)
	return card


func _hold_player(held: bool) -> void:
	var p = world.player if world != null else null
	if p == null:
		return
	if held:
		if _ending_mouse < 0:
			_ending_mouse = int(Input.mouse_mode)
		p.input_enabled = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if _ending_mouse < 0:
		return
	p.input_enabled = true
	Input.mouse_mode = _ending_mouse as Input.MouseMode
	_ending_mouse = -1


func _clear_ending() -> void:
	_free_node("last_word")
	_free_node("ending_card")
	_hold_player(false)


func _clear_channel() -> void:
	_free_channel("channel_watch_")
	_free_channel("channel_reed_")
	_free_channel("channel_choke_")
	_free_channel("channel_mark_")
	_free_node("meyra")
	_channel_group = null
	if world != null and world.structures_root != null:
		var hut: Node = world.structures_root.get_node_or_null("channel_canopy")
		if hut:
			hut.free()


func _clear_price() -> void:
	var gone: Array[Node] = []
	for c in get_children():
		var n := str(c.name)
		if n.begins_with("price_scout_") or n.begins_with("price_band_"):
			gone.append(c)
	for c in gone:
		if _price_group:
			_price_group.members.erase(c)
		c.free()
	_price_group = null


func _free_node(id: String) -> void:
	var n := get_node_or_null(id)
	if n:
		# It may be the node whose own signal got us here, so it leaves the tree now and goes at the end of the frame.
		remove_child(n)
		n.queue_free()


func _trail_points() -> Array[Vector2]:
	var bank := _bank_point()
	var away := bank - SPAWN
	if away.length() < 1.0:
		away = Vector2(1, 0)
	away = away.normalized()
	var along := Vector2(-away.y, away.x)
	var pts: Array[Vector2] = []
	var at := _step_onto(bank, away, 4.0)
	pts.append(at)
	for bend in [-0.35, -0.05, 0.3, 0.6, 0.4]:
		var dir: Vector2 = (away + along * float(bend)).normalized()
		var next := _step_onto(at, dir, 15.0)
		if next.distance_to(at) < 8.0:
			next = _step_onto(at, (away - along * bend).normalized(), 15.0)
		pts.append(next)
		at = next
	return pts


func _hide_point(pts: Array[Vector2]) -> Vector2:
	var prev: Vector2 = pts[pts.size() - 2] if pts.size() >= 2 else SPAWN
	var last: Vector2 = pts[pts.size() - 1]
	var dir := last - prev
	if dir.length() < 0.2:
		dir = Vector2(1, 0)
	return _step_onto(last, dir.normalized(), 7.0)


func _bank_point() -> Vector2:
	var fire := signal_fire(IDS[1])
	if fire:
		return Vector2(fire.global_position.x, fire.global_position.z)
	return far_bank(0.0)


func _step_onto(from: Vector2, dir: Vector2, dist: float) -> Vector2:
	var aim := from + dir * dist
	var best := aim
	var best_score := -INF
	for ring in [0.0, 2.5, 5.0]:
		var samples := 1 if ring == 0.0 else 8
		for s in samples:
			var a := TAU * float(s) / float(samples)
			var p: Vector2 = aim + Vector2(cos(a), sin(a)) * float(ring)
			if not _dry(p.x, p.y):
				continue
			var score: float = float(world.water_distance(p.x, p.y)) - p.distance_to(aim) * 0.35
			if score > best_score:
				best_score = score
				best = p
		if best_score > 0.0:
			break
	return best


func _notice() -> void:
	var player := world.player as Node3D
	if player == null:
		return
	var at := Vector2(player.global_position.x, player.global_position.z)
	var first := trail_mark(0)
	if found < 1 and first != null:
		var m := Vector2(first.global_position.x, first.global_position.z)
		if at.distance_to(m) <= MARK_SEE:
			found = 1
			world.add_journal("JOURNAL_CHISEL")
			Events.notify.emit(Loc.t("MSG_CHISEL"), &"good")
	if found < 2:
		var hide := world.structures_root.get_node_or_null("hide_canopy") as Node3D
		if hide != null and at.distance_to(Vector2(hide.global_position.x, hide.global_position.z)) <= HIDE_SEE:
			if found < 1:
				found = 1
				world.add_journal("JOURNAL_CHISEL")
			found = 2
			world.add_journal("JOURNAL_HIDEOUT")
			Events.notify.emit(Loc.t("MSG_HIDEOUT"), &"good")


func _announce(before: int, skip: bool) -> void:
	var key := ""
	if skip and before == 0 and stage >= 2 and not world.day_night.is_night():
		key = "MSG_SIGNAL_SLEPT"
	elif stage == 1:
		key = "MSG_SIGNAL"
	elif stage == 2:
		key = "MSG_SIGNAL_MID"
	if key != "":
		Events.notify.emit(Loc.t(key), &"warn")


## The person at the den. One line, then seal the cave or leave it open.
class LastWord extends StaticBody3D:
	signal sealed
	signal abandoned
	var heard := 0

	func _ready() -> void:
		collision_layer = 1
		collision_mask = 0
		add_to_group("interactable")
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.32
		capsule.height = 1.65
		shape.shape = capsule
		shape.position.y = 0.85
		add_child(shape)
		var model := AssetLib.instance("res://assets/models/humans/SK_Human_SapiensM.gltf")
		add_child(model)
		HumanNPC._tune_skin(model)
		var players := model.find_children("*", "AnimationPlayer", true, false)
		if players.is_empty():
			return
		var anim: AnimationPlayer = players[0]
		if anim.has_animation("idle"):
			anim.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
			anim.play("idle")

	func get_display_name() -> String:
		return Loc.t("NPC_LAST")

	func get_interactions(_player: Node) -> Array:
		if heard < 1:
			return [{"action": &"interact", "text": Loc.t("ACT_SPEAK"), "hold": 0.35, "enabled": true}]
		return [
			{"action": &"interact", "text": Loc.t("ACT_SEAL"), "hold": 0.45, "enabled": true},
			{"action": &"alt_interact", "text": Loc.t("ACT_LEAVE"), "hold": 0.45, "enabled": true},
		]

	func perform_interaction(_player: Node, action: StringName) -> void:
		if heard < 1:
			if action != &"interact":
				return
			heard = 1
			Events.notify.emit(Loc.t("CAVE_LAST_LINE"), &"warn")
			return
		if action == &"interact":
			sealed.emit()
		elif action == &"alt_interact":
			abandoned.emit()
