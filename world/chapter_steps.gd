class_name ChapterSteps
extends RefCounted
## Reads the valley for the open steps of MQ19 through MQ48 and tells Chapter which of them are true.
## One pass every PERIOD seconds, and only the quest he is on is asked. Things that leave nothing behind to look at
## later (a crossing, a trade, a kill) are written in `deeds` when they happen, so what he did before a quest counts.

const PERIOD := 0.75
const CAMP_R := 25.0
const HOME_R := 30.0
const NEAR_PERSON := 8.0
const TALK := 5.0
const ROUTE_CELLS := 2000
const HERD_R := 80.0
const FOLLOW_M := 150.0
const FUEL_STOCK := 2400.0
const FOOD_STOCK := 12
const FORAGE_STOCK := 5

const DWELLINGS: Array[StringName] = [&"hut", &"house", &"longhouse"]
const ROOFS: Array[StringName] = [&"roof", &"leaf_roof", &"log_roof"]
const WALLS: Array[StringName] = [&"wall", &"log_wall", &"mud_wall", &"bone_wall", &"window_wall", &"half_wall", &"doorway"]
const STORES: Array[StringName] = [&"chest", &"storage"]
const DRIERS: Array[StringName] = [&"drying_rack", &"smoker"]
const DEFENCES: Array[StringName] = [&"fence", &"palisade", &"defensive_spikes", &"spike_trap"]
const WATCHES: Array[StringName] = [&"lookout", &"snare", &"noose", &"deadfall"]
const FORAGE: Array[StringName] = [
	&"berries", &"mushroom", &"mushroom_cooked", &"wild_carrot", &"carrot_roasted", &"grain", &"hazelnuts",
	&"nuts_roasted", &"flatbread", &"porridge", &"nut_cake", &"trail_mix", &"root_soup",
	&"fish_raw", &"fish_cooked", &"fish_skewer", &"fish_stew",
]
const OWN_PEOPLE: PackedStringArray = ["enar", "witness", "wounded", "ford_prisoner_0", "ford_prisoner_1", "saved_0", "saved_1"]
const OWN_SIDES := {"sq01_lost_child": "", "sq07_rival_kin": "treat", "sq16_tribeless": "welcome"}
const PASSES: PackedStringArray = ["north_pass", "south_pass", "arun_gate", "sunken_pass"]
const POSTS_TAKEN: PackedStringArray = ["extracted", "held", "kept"]

## The crest of the Stone Spine from north to south. He starts on its west side.
const CREST: Array[Vector2] = [
	Vector2(-1300, -4200), Vector2(-1300, -3400), Vector2(-1100, -2800), Vector2(-1000, -2300), Vector2(-760, -1800),
	Vector2(-1400, -1500), Vector2(-1300, -900), Vector2(-1750, -500), Vector2(-2050, -100), Vector2(-2200, 250),
	Vector2(-1900, 500), Vector2(-1640, 800), Vector2(-1400, 1600), Vector2(-1400, 2400), Vector2(-1150, 3200), Vector2(-1150, 4200),
]

const READERS := {
	"mq19.site": &"_site", "mq20.homes": &"_homes", "mq21.craft": &"_bench", "mq21.tools": &"_tools",
	"mq22.store": &"_store", "mq22.keep": &"_keep", "mq23.fangs": &"_fangs", "mq24.members": &"_members",
	"mq24.grow": &"_grow", "mq25.ridge": &"_ridge", "mq26.mammoths": &"_mammoths", "mq27.contact": &"_contact",
	"mq28.marsh": &"_marsh", "mq28.wild": &"_wild", "mq29.obsidian": &"_obsidian", "mq30.routes": &"_routes",
	"mq30.trade": &"_trade", "mq31.marks": &"_marks", "mq31.who": &"_who", "mq32.party": &"_party",
	"mq32.fate": &"_fate", "mq33.speak": &"_speak", "mq33.terms": &"_terms", "mq34.warn": &"_warn",
	"mq34.ready": &"_ready_for_war", "mq35.choice": &"_war_choice", "mq36.end": &"_war_end", "mq36.cost": &"_war_cost",
	"mq37.roofs": &"_roofs", "mq37.wind": &"_wind", "mq38.cache": &"_cache", "mq38.bring": &"_bring",
	"mq39.herd": &"_herd", "mq39.follow": &"_follow", "mq40.wood": &"_wood", "mq40.keep": &"_fires",
	"mq41.choice": &"_stay_or_go", "mq42.storm": &"_storm", "mq43.losses": &"_losses", "mq43.rebuild": &"_rebuild",
	"mq44.reunite": &"_reunite", "mq45.teach": &"_teach", "mq46.relations": &"_relations", "mq47.future": &"_future",
	"mq48.close": &"_close",
}

var chapter: Chapter
var world: ForestWorld
var deeds: Dictionary = {}
var _wait := 0.0
var _at := Vector3.ZERO
var _inv: Inventory
var _own: Array[BuildingPiece] = []
var _fires_own: Array[Campfire] = []
var _heard_factions: Factions


func _init(owner: Chapter) -> void:
	chapter = owner


static func has_reader(quest: String, step: String) -> bool:
	return READERS.has("%s.%s" % [quest, step])


func tick(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = PERIOD
	read()


func read() -> void:
	world = chapter.world
	if chapter.dormant or world == null or not world.is_inside_tree() or not world.player is Node3D:
		return
	var player := world.player as Node3D
	var inv: Inventory = player.get("inventory")
	if inv == null or not player.is_inside_tree() or bool(player.get("dead")):
		return
	_inv = inv
	_at = player.global_position
	_hear_factions()
	_note_places()
	_note_kills()
	var quest := chapter.active
	var open: PackedStringArray = []
	for row: Variant in chapter._quest(quest).get("objectives", []):
		var id := str((row as Dictionary).get("id", ""))
		if has_reader(quest, id) and not chapter._flag(quest, id):
			open.append(id)
	if not open.is_empty() or chapter.finished():
		_gather_own()
	for id: String in open:
		if chapter.active == quest and bool(call(READERS["%s.%s" % [quest, id]])):
			chapter.note_step(id)
	_mind_endings()


# ---------------------------------------------------------------- what is remembered

func on_crafted(recipe: RecipeData) -> void:
	if recipe.station == &"workbench":
		deeds["tools"] = true


func on_item(id: StringName) -> void:
	if id == &"obsidian":
		deeds["obsidian"] = true


func on_player_died(_cause: StringName) -> void:
	deeds.erase("storm")


func _hear_factions() -> void:
	if world.factions == _heard_factions or world.factions == null:
		return
	_heard_factions = world.factions
	if not _heard_factions.relation_changed.is_connected(_on_relation):
		_heard_factions.relation_changed.connect(_on_relation)


func _on_relation(_faction: StringName, _value: float) -> void:
	if chapter.dormant:
		return
	match _heard_factions.last_reason:
		&"gesture", &"offering":
			deeds["contact"] = true
		&"barter":
			deeds["contact"] = true
			deeds["trade"] = true
		&"killed":
			deeds["fight"] = true


func _note_places() -> void:
	var x := _at.x
	var z := _at.z
	if not deeds.has("ridge") and x > _crest_x(z):
		deeds["ridge"] = true
	if not deeds.has("marsh") and ForestWorld.swamp_at(x, z) > 0.5:
		deeds["marsh"] = true
	if not deeds.has("wild") and maxf(maxf(ForestWorld.tundra_at(x, z), ForestWorld.jungle_at(x, z)), ForestWorld.taiga_at(x, z)) > 0.5:
		deeds["wild"] = true
	if not deeds.has("mammoths") and _by_mammoths():
		deeds["mammoths"] = true
	if not deeds.has("marks") and _by_strangers():
		deeds["marks"] = true
	if not deeds.has("ruins") and _flat_to(Camps.site(Camps.RUINS["aruun"])) < 60.0:
		deeds["ruins"] = true
	if not deeds.has("speak") and _by_clan(150.0):
		deeds["speak"] = true


func _note_kills() -> void:
	if deeds.has("fangs"):
		return
	for node: Node in world.get_tree().get_nodes_in_group("carcass"):
		var beast := node as Animal
		if beast != null and beast.killed_by == &"player" and str(beast.def.get("diet", "")) == "predator":
			deeds["fangs"] = true
			return


static func _crest_x(z: float) -> float:
	for i in range(1, CREST.size()):
		if z <= CREST[i].y:
			var a := CREST[i - 1]
			var b := CREST[i]
			return lerpf(a.x, b.x, clampf(inverse_lerp(a.y, b.y, z), 0.0, 1.0))
	return CREST[-1].x


func _by_mammoths() -> bool:
	for home: Variant in Wildlife.range_table().get("mammoth", []):
		var at: Variant = (home as Dictionary).get("at", null) if home is Dictionary else null
		if at is Array and _flat_to(Vector2(float(at[0]), float(at[1]))) < float((home as Dictionary).get("radius", 90.0)):
			return true
	if world.wildlife == null:
		return false
	for beast: Animal in world.wildlife.living(&"mammoth"):
		if beast.global_position.distance_to(_at) < 120.0:
			return true
	return false


func _by_clan(reach: float) -> bool:
	for id: String in Camps.REGIONAL_BASES:
		if _flat_to(Camps.site(Camps.REGIONAL_BASES[id])) < reach:
			return true
	return false


## Where strangers pass or stood: a dead raider, a hunter of another people, a clan's ground, the old ruins.
func _by_strangers() -> bool:
	if _by_clan(150.0) or _flat_to(Camps.site(Camps.RUINS["aruun"])) < 120.0:
		return true
	for node: Node in world.get_tree().get_nodes_in_group("npc"):
		var man := node as HumanNPC
		if man != null and man.global_position.distance_to(_at) < (8.0 if man.is_dead() else 45.0):
			return true
	return false


# ---------------------------------------------------------------- what stands now

func _gather_own() -> void:
	_own.clear()
	_fires_own.clear()
	for node: Node in world.get_tree().get_nodes_in_group("building"):
		var piece := node as BuildingPiece
		if piece != null and piece.built and ForestWorld.is_player_structure(piece.structure_id):
			_own.append(piece)
	for node: Node in world.get_tree().get_nodes_in_group("campfire"):
		var fire := node as Campfire
		if fire != null and not fire.eternal and ForestWorld.is_player_structure(str(fire.structure_id)):
			_fires_own.append(fire)


func _count(ids: Array[StringName]) -> int:
	var n := 0
	for piece: BuildingPiece in _own:
		if piece.piece_id in ids:
			n += 1
	return n


func _flat_to(p: Vector2) -> float:
	return Vector2(_at.x, _at.z).distance_to(p)


## Distance from him to the nearest of his own dwellings.
func _home_gap() -> float:
	var best := INF
	for piece: BuildingPiece in _own:
		if piece.piece_id in DWELLINGS:
			best = minf(best, piece.global_position.distance_to(_at))
	return best


func _by_own_fire(reach: float) -> bool:
	for fire: Campfire in _fires_own:
		if fire.is_lit() and fire.global_position.distance_to(_at) <= reach:
			return true
	return false


## How many people he has taken in or pulled out. The living of his camp, without Aren.
func people() -> int:
	var n := 0
	var c: Node = world.get("campaign")
	if c != null:
		if bool(c.get("raised")):
			n += 3
		if str(c.get("ford")) in POSTS_TAKEN:
			n += 2
		if str(c.get("flame")) == "lit" and str(c.get("price")) != "lost":
			n += 2
	var m: Node = world.get("missions")
	if m is Missions:
		var board := m as Missions
		if board.state_of("help") == Missions.DONE:
			n += 1
		for id: String in OWN_SIDES:
			if _side_done(board, id):
				n += 1
	return n


func _side_done(board: Missions, id: String) -> bool:
	var want := str(OWN_SIDES.get(id, ""))
	return board.side_state(id) == Missions.DONE and (want == "" or board.side_memory(id) == want)


func _people_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	var c: Node = world.get("campaign")
	if c != null:
		for id: String in OWN_PEOPLE:
			var one := c.get_node_or_null(id) as Node3D
			if one != null and one.is_inside_tree():
				out.append(one)
	var m := world.get("missions") as Missions
	if m != null:
		var helped := m.get_node_or_null("Survivor") as Node3D
		if helped != null and m.state_of("help") == Missions.DONE:
			out.append(helped)
		for id: String in OWN_SIDES:
			var post := m.get_node_or_null("Side_" + id) as Node3D
			if post != null and _side_done(m, id):
				out.append(post)
	return out


func _near_person(reach: float) -> Node3D:
	for one: Node3D in _people_nodes():
		if one.global_position.distance_to(_at) <= reach:
			return one
	return null


## With his people: beside one of them, or at his own burning fire by his own dwelling.
func _among_own() -> bool:
	return _near_person(NEAR_PERSON) != null or (_by_own_fire(NEAR_PERSON) and _home_gap() <= HOME_R)


func _carried(id: StringName) -> int:
	return _inv.count_of(id) + (_inv.hand.count if _inv.hand != null and _inv.hand.id == id else 0)


func _stored(ids: Array[StringName]) -> int:
	var n := 0
	for piece: BuildingPiece in _own:
		if piece.storage != null:
			for id: StringName in ids:
				n += piece.storage.count_of(id)
	return n


func _forage_carried() -> int:
	var n := 0
	for id: StringName in FORAGE:
		n += _carried(id)
	return n


func _fuel_stock() -> float:
	var sum := 0.0
	for item: ItemData in ItemDB.items.values():
		if item.is_fuel():
			sum += item.fuel_seconds * float(_carried(item.id) + _stored([item.id] as Array[StringName]))
	return sum


func _hours() -> float:
	var clock := world.day_night
	return float(clock.day - 1) * 24.0 + clock.time_hours if clock != null else 0.0


func _campaign(key: String) -> String:
	var c: Node = world.get("campaign")
	return str(c.get(key)) if c != null else ""


func _side_is_done(id: String) -> bool:
	var m := world.get("missions") as Missions
	return m != null and m.side_state(id) == Missions.DONE


func _best_relation() -> float:
	var best := -100.0
	if world.factions != null:
		for id: StringName in world.factions.relations:
			best = maxf(best, world.factions.relation(id))
	return best


# ---------------------------------------------------------------- chapters IV and V

func _site() -> bool:
	for fire: Campfire in _fires_own:
		var n := 0
		for piece: BuildingPiece in _own:
			if piece.global_position.distance_to(fire.global_position) <= CAMP_R:
				n += 1
		if n >= 3:
			return true
	return false


func _homes() -> bool:
	return _count(DWELLINGS) >= 2


func _bench() -> bool:
	return _count([&"workbench"]) >= 1


func _tools() -> bool:
	return deeds.has("tools")


func _store() -> bool:
	return _count(STORES) >= 1


func _keep() -> bool:
	return _count(DRIERS) >= 1


func _fangs() -> bool:
	if deeds.has("fangs"):
		return true
	var hearts: Array[Vector3] = []
	for fire: Campfire in _fires_own:
		hearts.append(fire.global_position)
	for piece: BuildingPiece in _own:
		if piece.piece_id in DWELLINGS:
			hearts.append(piece.global_position)
	for heart: Vector3 in hearts:
		var n := 0
		for piece: BuildingPiece in _own:
			if piece.piece_id in DEFENCES and piece.global_position.distance_to(heart) <= CAMP_R:
				n += 1
		if n >= 4:
			return true
	return false


func _members() -> bool:
	return people() >= 1


func _grow() -> bool:
	return _own.size() >= 12


func _ridge() -> bool:
	return deeds.has("ridge")


func _mammoths() -> bool:
	return deeds.has("mammoths")


func _contact() -> bool:
	return deeds.has("contact")


func _marsh() -> bool:
	return deeds.has("marsh")


func _wild() -> bool:
	return deeds.has("wild")


func _obsidian() -> bool:
	return deeds.has("obsidian") or _carried(&"obsidian") > 0 or _stored([&"obsidian"]) > 0


func _routes() -> bool:
	return world.map_fog.size() - world.map_fog.count(0) >= ROUTE_CELLS


func _trade() -> bool:
	return deeds.has("trade")


# ---------------------------------------------------------------- chapter VI

func _marks() -> bool:
	return deeds.has("marks") or world.days_done.has("raid") or _campaign("ford") in POSTS_TAKEN


func _who() -> bool:
	return deeds.has("contact") or deeds.has("fight") or (world.factions != null and not world.factions.known.is_empty())


func _party() -> bool:
	return deeds.has("ruins") or _side_is_done("sq09_lost_hunt") or _campaign("ford") in POSTS_TAKEN


func _fate() -> bool:
	if _side_is_done("sq09_lost_hunt") or _campaign("flame") in ["seen", "route", "lit"]:
		return true
	return _campaign("ford") in POSTS_TAKEN or _flat_to(Camps.site(Camps.RUINS["aruun"])) < 25.0


func _speak() -> bool:
	return deeds.has("speak")


func _terms() -> bool:
	return deeds.has("contact") or _best_relation() >= Factions.WARY


func _warn() -> bool:
	return _among_own()


func _ready_for_war() -> bool:
	return _count(DEFENCES) + _count(WATCHES) >= 6 or "kept" in [_campaign("ford"), _campaign("ash"), _campaign("depot")]


func _war_choice() -> bool:
	if _best_relation() >= Factions.WARY:
		return true
	if deeds.has("fight") or world.days_done.has("raid") or _campaign("fort") in ["spared", "dead"]:
		return true
	return _campaign("ford") == "extracted" or _campaign("flame") == "route" or _camped_at_pass()


func _war_end() -> bool:
	if world.days_done.has("raid") or _campaign("fort") in ["spared", "dead"]:
		return true
	if world.factions == null:
		return false
	for id: StringName in world.factions.relations:
		if world.factions.relation(id) <= Factions.HOSTILE:
			return false
	return true


func _war_cost() -> bool:
	return _among_own() and (world.raids == null or not world.raids.active())


func _camped_at_pass() -> bool:
	if not _by_own_fire(NEAR_PERSON):
		return false
	var places: Dictionary = Chapter.Layout.data.get("places", {})
	for id: String in PASSES:
		var at: Array = places.get(id, [])
		if at.size() == 2 and _flat_to(Vector2(float(at[0]), float(at[1]))) <= 150.0:
			return true
	return false


# ---------------------------------------------------------------- chapter VII

func _roofs() -> bool:
	return _count(DWELLINGS) + _count(ROOFS) >= 2


func _wind() -> bool:
	return _count(WALLS) >= 4 or _count([&"house", &"longhouse"]) >= 1


func _cache() -> bool:
	return _forage_carried() >= 1 or _stored(FORAGE) >= 1


func _bring() -> bool:
	return _stored(FORAGE) >= FORAGE_STOCK or (_forage_carried() >= FORAGE_STOCK and _among_own())


func _herd() -> bool:
	if world.wildlife == null:
		return false
	var seen := {}
	for beast: Animal in world.wildlife.living():
		if _grazes(beast) and beast.global_position.distance_to(_at) <= HERD_R:
			seen[beast.species] = int(seen.get(beast.species, 0)) + 1
			if int(seen[beast.species]) >= 2:
				return true
	return false


## Walks after grazing beasts he can still see. Standing still or a jump across the map does not count.
func _follow() -> bool:
	var last: Array = deeds.get("follow_at", [])
	deeds["follow_at"] = [_at.x, _at.z]
	if last.size() == 2 and world.wildlife != null:
		var step := _flat_to(Vector2(float(last[0]), float(last[1])))
		if step > 0.4 and step < 20.0:
			for beast: Animal in world.wildlife.living():
				if _grazes(beast) and beast.global_position.distance_to(_at) <= HERD_R + 20.0:
					deeds["follow"] = float(deeds.get("follow", 0.0)) + step
					break
	return float(deeds.get("follow", 0.0)) >= FOLLOW_M


static func _grazes(beast: Animal) -> bool:
	return str(beast.def.get("diet", "")) in ["prey", "defensive"] and beast.species != &"bear"


func _wood() -> bool:
	return _fuel_stock() >= FUEL_STOCK


func _fires() -> bool:
	for fire: Campfire in _fires_own:
		if fire.is_lit() and fire.fuel >= fire.fuel_capacity() * 0.5:
			return true
	return false


## To stay is to see a morning by his own dwelling. To go is a fire lit at one of the passes, away from any dwelling.
func _stay_or_go() -> bool:
	if not deeds.has("choice_at"):
		deeds["choice_at"] = _hours()
	var endings: Endings = world.get("endings") as Endings
	if _camped_at_pass() and _home_gap() > 60.0:
		if endings != null:
			endings.note_leave()
		return true
	if Chapter._mornings(_hours()) > Chapter._mornings(float(deeds["choice_at"])) and _home_gap() <= 15.0:
		if endings != null:
			endings.note_stay()
		return true
	return false


## The storm comes with the first dark after the quest opens, if the sky has not sent one already.
func _storm() -> bool:
	if world.weather == null or world.day_night == null:
		return false
	if world.weather.state == &"storm":
		deeds["storm"] = true
		return false
	if deeds.has("storm"):
		return true
	if world.day_night.is_night():
		deeds["storm"] = true
		world.weather.set_state(&"storm")
	return false


# ---------------------------------------------------------------- chapter VIII

func _losses() -> bool:
	return _among_own()


func _rebuild() -> bool:
	var sound := 0
	for piece: BuildingPiece in _own:
		if piece.piece_id in DWELLINGS and piece.health >= piece.max_health * 0.9:
			sound += 1
	return sound >= 2


func _reunite() -> bool:
	var folk := _people_nodes()
	var met: Dictionary = deeds.get("met", {})
	for one: Node3D in folk:
		if one.global_position.distance_to(_at) <= NEAR_PERSON:
			met[String(one.name)] = true
	deeds["met"] = met
	var lit := _fires_own.any(func(fire: Campfire) -> bool: return fire.is_lit())
	return lit and met.size() >= mini(2, folk.size()) and (not folk.is_empty() or _among_own())


func _teach() -> bool:
	if _side_is_done("sq04_one_hand"):
		return true
	return _near_person(TALK) != null or (_people_nodes().is_empty() and _among_own())


func _relations() -> bool:
	if world.factions == null or world.factions.relations.is_empty():
		return false
	if _best_relation() >= Factions.FRIENDLY:
		return true
	var fought := deeds.has("fight") or world.days_done.has("raid") or _campaign("fort") in ["spared", "dead"]
	return fought and _best_relation() < Factions.WARY


func _future() -> bool:
	var food := 0
	for item: ItemData in ItemDB.items.values():
		if item.category == &"food" and item.id != &"meat_spoiled":
			food += _stored([item.id] as Array[StringName])
	return _count(DWELLINGS) >= 2 and food >= FOOD_STOCK


func _close() -> bool:
	var endings: Endings = world.get("endings") as Endings
	return endings != null and _among_own() and Endings.pick(endings.facts()) != ""


## Chapter VIII belongs to Endings as well: it keeps its own marks, the count of his people, and raises the card.
func _mind_endings() -> void:
	var endings: Endings = world.get("endings") as Endings
	if endings == null or endings.id != "":
		return
	var eighth := Endings.quest_ids()
	if not eighth.has(chapter.active) and not chapter.finished():
		return
	endings.begin()
	endings.note_people(people())
	for key: String in chapter.flags:
		if bool(chapter.flags[key]) and eighth.has(key.get_slice(".", 0)):
			endings.mark(key.get_slice(".", 0), key.get_slice(".", 1))
	if chapter.finished():
		endings.settle()
