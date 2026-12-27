class_name Story
extends Node
## The story of the Stone Bowl (data/story.json): one line of quests, each a list of steps, played in order. The file
## says what a step is and where; the words are in locale/strings.json under keys made from the ids:
##   ST_<quest>_TITLE, ST_<quest>_<step> (the gold line on the screen), JOURNAL_ST_<quest> (written when it begins),
##   SAY_<quest>_<step>_<i> (a person's lines, or what a mark tells), SAY_<person>_IDLE.
##
## Step kinds ("do"):
##   talk    who, lines            hear a person out (people who have joined stand in the camp)
##   (any with "at") glade      metres round it where nothing grows
##   judge   who, lines            hear them out, then let them live or not: sets the quest's flag "spare" / "end"
##   search  marks [[x, z, kind]]  look over every mark; or in a cave: cave, rooms [[room, kind]]
##   reach   at, r                 come to a place
##   cave    cave, room            stand in a room of a cave
##   fire / shelter                a fire of his own burns / a roof or bed of his own stands
##   dawn    nights                live to that many sunrises
##   have    items {id: n}, take   carry them (to "at", if given); "take" hands them over
##   build   piece, n              that many of his own stand
##   kill    n, at | cave + room, chief [body]   the Grey People there, all of them
##   beast   species, n, at        the animals there
##   resident cave, species        the beast that lives in a cave
##   raid    n                     a night attack on the camp, seen through to its end
## judge: "release" adds a third way, letting them run ("flee"); "end_gift" is what the dead one had on him.
## kill: "n_by" {verdict of the first quest: n}, "present" someone who is there meanwhile, "known_if" [quest, flag] the
## map knows the place only then, "uncounted" the line does not say how many. talk: "mate" the one who speaks goes along.
## A step may carry "if": [quest, flag]; it is skipped when that flag was not set.
## Nothing here is lost with a reload: the place in the story, marks read, foes fallen and choices are saved, and the
## people and marks of the step are put back.

const PATH := "res://data/story.json"
const GREY := &"varkai"
const ROOFS: Array[StringName] = [&"canopy", &"hut", &"house", &"longhouse", &"lookout"]
const FOE_LOAD := 130.0
const FOE_DROP := 240.0
const CAVE_FOE_LOAD := 60.0
const CAMP_NEAR := 75.0
const SEEN := 45.0
const SCENE_LOAD := 150.0
const SCENE_DROP := 90.0
## What each one keeps by them: [item model, metres to the side, metres back, turn, scale].
const KITS := {
	"ura": [["hide", 1.2, 0.5, 0.2, 1.7], ["clay_pot", -0.9, 0.4, 0.0, 1.5], ["herb", -1.15, 0.0, 1.0, 1.3], ["herb", -0.75, -0.15, 2.4, 1.2]],
	"borg": [["hide", 1.2, 0.6, 0.1, 1.8], ["stone_axe", -0.9, 0.1, 0.6, 1.0], ["flint", -1.2, 0.5, 0.0, 1.2], ["flint", -0.95, 0.65, 1.9, 1.0]],
	"seya": [["hide", -1.2, 0.5, -0.2, 1.7], ["bow", 1.0, 0.3, 0.3, 1.0], ["arrow", 1.35, 0.2, 0.2, 1.0], ["arrow", 1.45, 0.25, 0.35, 1.0]],
	"tikh": [["hide", 1.1, 0.5, 0.4, 1.5], ["bone", -0.8, 0.2, 0.5, 1.0]],
	"holm": [["hide", 1.3, 0.5, 0.0, 1.9], ["spear", -1.0, 0.0, 0.1, 1.0], ["meat_dried", -0.8, 0.7, 1.0, 1.3]],
	"irsa": [["hide", -1.2, 0.5, 0.2, 1.7], ["stone_pick", 0.95, 0.2, 0.7, 1.0], ["rope", 1.2, 0.7, 0.0, 1.3]],
	"stray": [["bone", 0.9, 0.3, 0.4, 1.0]],
	"nua": [["hide", 1.0, 0.5, 0.3, 1.3], ["berries", -0.7, 0.2, 0.0, 1.3], ["hazelnuts", -0.9, -0.1, 0.8, 1.2]],
}

const HIDE_RUG := "res://assets/models/props/SM_HideRug.gltf"  # a hide spread on the ground; the item is a folded bundle

static var _doc: Dictionary = {}
static var _hide: BaseMaterial3D

var world: ForestWorld
var active := false
var q := 0
var s := 0
## Progress inside the step: marks read (indices), foes or beasts down, the day it began, a raid under way.
var seen: Array[int] = []
var fallen := 0
var since_day := 0
var raid_on := false
## quest id -> "spare" / "end"
var choices: Dictionary = {}
var joined: Array[String] = []
var gift_day: Dictionary = {}
var ended := false

var _people: Dictionary = {}  # id -> StoryPerson
var _marks: Array[StoryMark] = []
var _foes: Array[Node3D] = []
## Those who go with the player: id -> how they are (saved); and the people themselves.
var mates: Dictionary = {}
var _mates: Dictionary = {}
## Where one who was let go stays, from the middle of the camp.
const MATE_HOME := Vector2(-3.5, 3.0)
var _smoke: SmokeSign
var _group: TribeGroup
## What stands around the people of the story: "fire_<step>" -> Campfire, "kit_<person>" -> their things on the ground.
var _scene: Dictionary = {}
## Where each of those fires belongs, once found: the search over the ground is too dear to repeat at every look.
var _fire_spots: Dictionary = {}
var _t := 0.0
var _card: CanvasLayer
var _mouse := -1

const LEFT_BEHIND := 120.0


func _init() -> void:
	add_to_group("time_sim")


## The last card was put away: the session saves.
signal finished


static func doc() -> Dictionary:
	if _doc.is_empty():
		_doc = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _doc


static func glades() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for quest_def: Dictionary in quests():
		for st: Dictionary in quest_def.steps:
			if st.has("glade"):
				var at := ForestWorld.Layout.spot(st.at)
				out.append(Vector3(at.x, at.y, float(st.glade)))
	return out


static func quests() -> Array:
	return doc().quests


func begin() -> void:
	active = true
	_enter_quest()


func quest() -> Dictionary:
	return quests()[q] if active and q < quests().size() else {}


func step() -> Dictionary:
	var quest_now := quest()
	return quest_now.steps[s] if not quest_now.is_empty() and s < quest_now.steps.size() else {}


func done_quest(id: String) -> bool:
	for i in quests().size():
		if quests()[i].id == id:
			return q > i
	return false


## The gold line of the HUD and the map: what to do now.
func line() -> String:
	var st := step()
	if st.is_empty():
		return ""
	var out := Loc.t("ST_%s_%s" % [quest().id.to_upper(), st.id.to_upper()])
	var total := _total(st)
	if total > 1 and not st.get("uncounted", false):
		out += "  %d/%d" % [mini(_count(st), total), total]
	return out


func title() -> String:
	return "" if quest().is_empty() else Loc.t("ST_%s_TITLE" % quest().id.to_upper())


## Where the step is on the map; INF when it is wherever the player is.
func spot() -> Vector2:
	var st := step()
	if st.is_empty() or st.has("known_if") and choices.get(str(st.known_if[0]), "") != str(st.known_if[1]):
		return Vector2.INF
	match str(st.do):
		"talk", "judge":
			return _person_spot(str(st.who), st)
		"search":
			if st.has("cave"):
				return _cave_mouth(str(st.cave))
			for i in st.marks.size():
				if not i in seen:
					return ForestWorld.Layout.spot(st.marks[i])
		"raid":
			return ForestWorld.SPAWN
	if st.has("cave"):
		return _cave_mouth(str(st.cave))
	return ForestWorld.Layout.spot(st.at) if st.has("at") else Vector2.INF


## The first evening, its night and the morning after: the story sets the pace, and the lists of chores keep quiet.
func leads() -> bool:
	return active and str(quest().get("id", "")) in ["white", "smoke"]


## Men come this night because of what was done with the one left behind.
func men_tonight() -> bool:
	return active and str(quest().get("id", "")) == "white" and choices.get("white", "") in ["end", "flee"]


func save_state() -> Dictionary:
	for id: String in _mates:
		mates[id] = (_mates[id] as Companion).save_state()
	return {"active": active, "q": quest().get("id", ""), "s": s, "step": step().get("id", ""), "seen": seen.duplicate(), "fallen": fallen,
		"since_day": since_day, "choices": choices.duplicate(), "joined": joined.duplicate(),
		"gift_day": gift_day.duplicate(), "ended": ended, "mates": mates.duplicate(true)}


func load_state(d: Dictionary) -> void:
	_clear_step()
	for p: StoryPerson in _people.values():
		p.queue_free()
	_people.clear()
	for n: Node3D in _scene.values():
		if is_instance_valid(n):
			n.queue_free()
	_scene.clear()
	for m: Companion in _mates.values():
		m.queue_free()
	_mates.clear()
	mates = (d.get("mates", {}) as Dictionary).duplicate(true)
	if _smoke:
		_smoke.queue_free()
		_smoke = null
	active = bool(d.get("active", false))
	ended = bool(d.get("ended", false))
	choices = (d.get("choices", {}) as Dictionary).duplicate()
	gift_day = (d.get("gift_day", {}) as Dictionary).duplicate()
	joined.clear()
	for id: Variant in d.get("joined", []):
		joined.append(str(id))
	q = quests().size()
	for i in quests().size():
		if quests()[i].id == str(d.get("q", "")):
			q = i
	s = clampi(int(d.get("s", 0)), 0, maxi(quest().get("steps", []).size() - 1, 0))
	for i in quest().get("steps", []).size():
		if str(quest().steps[i].id) == str(d.get("step", "")):
			s = i  # by name: steps may have been added before it since
	if choices.get("white_band", "") == "coming":
		choices.erase("white_band")  # the raid itself is not saved
	fallen = int(d.get("fallen", 0))
	since_day = int(d.get("since_day", 0))
	raid_on = false
	seen.clear()
	for i: Variant in d.get("seen", []):
		seen.append(int(i))
	if active:
		_place()


# ---------------------------------------------------------------- moving on

func _enter_quest() -> void:
	s = 0
	if quest().is_empty():
		_finish()
		return
	for id: String in quest().get("join", []):
		_join(id)
	world.add_journal("JOURNAL_ST_%s" % quest().id.to_upper())
	_enter_step()


func _enter_step() -> void:
	_clear_step()
	seen.clear()
	fallen = 0
	raid_on = false
	since_day = world.day_night.day
	if world.day_night.time_hours <= DayNight.SUNRISE:
		since_day -= 1  # after midnight the sunrise ahead belongs to this same day
	var st := step()
	if st.is_empty():
		_close_quest()
		return
	if st.has("if") and choices.get(str(st["if"][0]), "") != str(st["if"][1]):
		s += 1
		_enter_step()
		return
	_place()


func _advance() -> void:
	var st := step()
	for id: String in st.get("join", []):
		_join(id)
	for f: String in st.get("relation", {}):
		world.factions.change(StringName(f), float(st.relation[f]), &"story")
		world.factions.meet(StringName(f))
	if st.has("gift") and world.player:
		for item: String in st.gift:
			world.player.give_item(StringName(item), int(st.gift[item]))
	if st.has("mate"):
		_take_along(str(st.mate))
	s += 1
	_enter_step()
	if line() != "":
		Events.toast(line(), &"info")


func _close_quest() -> void:
	var done := title()
	if quest().id == "smoke":
		world.add_journal("JOURNAL_CAMP_SMOKE")
		Events.notify.emit(Loc.t("MSG_CAMP_SMOKE"), &"good")
	q += 1
	Events.toast(Loc.t("MSG_QUEST_DONE", {"name": done}), &"good")
	_enter_quest()


func _join(id: String) -> void:
	if id in joined:
		return
	joined.append(id)
	_ensure_person(id, {})
	_arm_gift(id)


# ---------------------------------------------------------------- the world of the step

func _place() -> void:
	for id in joined:
		_ensure_person(id, {})
	var st := step()
	if st.is_empty():
		return
	match str(st.do):
		"talk", "judge":
			var p := _ensure_person(str(st.who), st)
			if p:
				p.lines = _lines(st)
				p.heard = 0
				p.judgment = str(st.do) == "judge"
				p.may_run = bool(st.get("release", false))
		"search":
			_lay_marks(st)
	if st.has("present"):
		_ensure_person(str(st.present.who), st.present)


func _clear_step() -> void:
	for m in _marks:
		if is_instance_valid(m):
			m.queue_free()
	_marks.clear()
	for f in _foes:
		# the dead stay where they fell; the living go when nobody is there to see it
		if is_instance_valid(f) and not f.is_dead():
			f.queue_free()
	_foes.clear()
	_group = null
	for id: String in _people.keys():
		var p: StoryPerson = _people[id]
		p.lines = PackedStringArray()
		p.heard = 0
		p.judgment = false

func _lines(st: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for i in int(st.get("lines", 1)):
		out.append("SAY_%s_%s_%d" % [quest().id.to_upper(), st.id.to_upper(), i + 1])
	return out


func _ensure_person(id: String, st: Dictionary) -> StoryPerson:
	if _people.has(id):
		_people[id].set_meta(&"place", _place_key(id, st))
		_see_off(id, st)
		return _people[id]
	var def: Dictionary = doc().people[id]
	var at := _person_at(id, st)
	if at == Vector3.INF:
		return null
	var p := StoryPerson.new()
	p.name = "story_%s" % id
	p.id = id
	p.name_key = "NPC_%s" % id.to_upper()
	p.body = str(def.model)
	p.tribe = StringName(str(def.tribe))
	p.idle = "SAY_%s_IDLE" % id.to_upper()
	p.chore = StringName(str(def.get("chore", "")))
	p.chore_seated = StringName(str(def.get("chore_seated", "warm")))
	p.spoke.connect(_on_spoke.bind(id))
	p.judged.connect(_on_judged.bind(id))
	_people[id] = p
	add_child(p)
	p.set_meta(&"place", _place_key(id, st))
	_stand_person(id, at)
	_arm_gift(id)
	return p


func _arm_gift(id: String) -> void:
	var def: Dictionary = doc().people[id]
	if not _people.has(id) or not id in joined or not def.has("gift"):
		return
	var p: StoryPerson = _people[id]
	p.gift = StringName(str(def.gift[0]))
	p.gift_n = int(def.gift[1])
	p.gift_ready = func(who: String) -> bool: return int(gift_day.get(who, 0)) < world.day_night.day
	p.gift_taken = func(who: String) -> void: gift_day[who] = world.day_night.day


## Where a person belongs now; `stood` on the body is where it stands.
func _place_key(id: String, st: Dictionary) -> String:
	if id in joined:
		return "camp"
	return "%s:%s" % [st.cave, st.room] if st.has("cave") else str(st.get("at", "camp"))


## Someone who belongs elsewhere now goes there once the player is not near enough to see it.
func _see_off(id: String, st: Dictionary) -> void:
	var p: StoryPerson = _people[id]
	if p.get_meta(&"place") == p.get_meta(&"stood") or p.global_position.distance_to(world.player.global_position) < SEEN:
		return
	var at := _person_at(id, st)
	if at.is_finite():
		_stand_person(id, at)


func _mind_people(st: Dictionary) -> void:
	for id: String in _people.keys():
		if id in joined or st.get("who", "") == id:
			_see_off(id, st)
		elif st.has("present") and st.present.who == id:
			pass
		elif _people[id].global_position.distance_to(world.player.global_position) > SEEN:
			_people[id].queue_free()
			_people.erase(id)
	var hour := world.day_night.time_hours
	for id: String in _people:
		_clear_of_trees(_people[id])
		var here: bool = st.get("who", "") == id
		if st.has("present") and st.present.who == id:
			_people[id].seated = true
			continue
		_people[id].seated = bool(st.get("sit", false)) if here else id in joined and (hour > 20.0 or hour < 6.0)
	for m in _marks:
		_clear_of_trees(m)


## Far places have no trees yet when someone is put there; the wood grows in as the player comes. Step out of it once.
func _clear_of_trees(n: Node3D) -> void:
	if n.has_meta(&"settled") or n.global_position.distance_to(world.player.global_position) > 60.0:
		return
	n.set_meta(&"settled", true)
	if world.cave_system and world.cave_system.cave_at(n.global_position + Vector3.UP * 0.6):
		return
	var body := CylinderShape3D.new()
	body.radius = 0.6
	body.height = 1.0
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = body
	q.collision_mask = 1
	q.exclude = [n.get_rid(), (world.get_node("TerrainBody") as CollisionObject3D).get_rid()]
	var from := Vector2(n.global_position.x, n.global_position.z)
	for k in 40:
		var at := from + Vector2.from_angle(k * 2.4) * sqrt(float(k)) * 1.1
		if world.height_at(at.x, at.y) < 0.6 or world.normal_at(at.x, at.y).y < 0.86:
			continue
		q.transform.origin = world.ground_point(at.x, at.y) + Vector3.UP * 1.2
		if world.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			n.global_position = world.ground_point(at.x, at.y)
			return


## The places of this quest are lived in: a fire burns where people wait or keep watch, and each one has their things
## about them. Put there before the player sees them, taken away once nobody does. Nothing here is saved.
func _mind_scene() -> void:
	var here: Vector3 = world.player.global_position
	var want := {}
	if leads():  # what the raid left of the camp, and the blood of the one they left behind
		want["wreck"] = true
		if not _scene.has("wreck"):
			_scene["wreck"] = _lay_wreck()
		var trail: bool = str(step().get("who", "")) == "stray"
		if trail and not _scene.has("blood") and _people.has("stray"):
			_scene["blood"] = _bleed_trail(_people.stray.global_position)
		if trail:
			want["blood"] = true
	for key: String in (_grey_shelters() if str(quest().get("id", "")) == "smoke" else {}):
		want[key] = true
	for st: Dictionary in quest().get("steps", []):
		if str(st.do) not in ["talk", "judge", "kill"] or not (st.has("room") or st.has("at")) or st.get("who", "") in joined \
				or st.has("release") or st.has("mate"):  # one lies in the dark, one is bound by the fire of others
			continue
		var key := "fire_%s_%s" % [st.cave, st.room] if st.has("cave") else "fire_%s" % str(st.at)
		want[key] = true
		if _scene.has(key):
			continue
		if not _fire_spots.has(key):
			_fire_spots[key] = _room_floor(str(st.cave), str(st.room), 0) if st.has("cave") else stand(ForestWorld.Layout.spot(st.at))
		var at: Vector3 = _fire_spots[key]
		if not at.is_finite() or at.distance_to(here) > (CAVE_FOE_LOAD if st.has("cave") else SCENE_LOAD) \
				or st.has("cave") and not _cave(str(st.cave)).is_ready_near(at):
			continue
		_scene[key] = _light_fire(key, _beside(at, st) if str(st.do) != "kill" or st.has("cave") else at, st.has("cave"))
	for id: String in _people:
		var p: StoryPerson = _people[id]
		var key := "kit_%s" % id
		if not KITS.has(id) or world.cave_system and world.cave_system.cave_at(p.global_position + Vector3.UP * 0.6):
			continue
		want[key] = true
		if _scene.has(key) and (_scene[key] as Node3D).position.distance_to(p.global_position) > 0.3:
			_scene[key].queue_free()   # they went elsewhere, or stepped out of a tree
			_scene.erase(key)
		if not _scene.has(key):
			_scene[key] = _lay_kit(id, p)
	for key: String in _scene.keys():
		if not want.has(key) and (key.begins_with("kit_") or (_scene[key] as Node3D).global_position.distance_to(here) > SCENE_DROP):
			_scene[key].queue_free()
			_scene.erase(key)


## The burnt hut of the camp: black posts, a little smoke. It is gone once the story has moved on and he is far away.
const WRECK := Vector2(14, 3)
func _lay_wreck() -> Node3D:
	var n := Node3D.new()
	n.name = "wreck"
	n.set_meta("bare_radius", 4.6)  # burnt ground
	n.add_to_group("grass_bare")
	add_child(n)
	n.global_position = stand(ForestWorld.SPAWN + WRECK)
	var ruin := AssetLib.instance("res://assets/models/buildings/SM_Bld_Player_Ruin.gltf")
	n.add_child(ruin)
	var smoke: Node3D = load("res://world/hut_smoke.gd").new()
	smoke.position.y = 0.6
	n.add_child(smoke)
	var ember := FireFX.new()
	ember.size = 1.3
	ember.logs_shown = 0
	ember.target_intensity = 0.06
	ember.ember_heat = 0.8
	ember.light_scale = 0.5
	n.add_child(ember)
	return n


func _bleed_trail(to: Vector3) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	n.global_position = to
	var from := stand(ForestWorld.SPAWN + WRECK)
	var way := to - from
	var count := int(way.length() / 1.7)
	for i in count:
		var p := from + way * (float(i) / count) + Vector3(sin(i * 1.7), 0, cos(i * 2.3)) * 0.35
		var d := Gore.decal(world, p, 0.22 + 0.14 * absf(sin(i * 3.1)), way.normalized() * 1.5)
		if d:
			d.reparent(n)
		if i % 2 == 0:  # he dragged himself through the grass
			var bare := Marker3D.new()
			bare.set_meta("bare_radius", 0.9 if i < count - 2 else 2.0)
			bare.add_to_group("grass_bare")
			n.add_child(bare)
			bare.global_position = p
	return n


## Two lean-tos by the Grey People's fire.
func _grey_shelters() -> Dictionary:
	var fire := ForestWorld.Layout.spot(quests()[1].steps[0].at)
	var keys := {}
	for i in 2:
		var key := "tent_%d" % i
		keys[key] = true
		if _scene.has(key) or Vector2(world.player.global_position.x, world.player.global_position.z).distance_to(fire) > SCENE_LOAD:
			continue
		var out := Vector2.from_angle(PI * 0.8 + i * 1.5)
		var at := stand(fire + out * 7.5)
		var t := StaticBody3D.new()
		add_child(t)
		t.global_position = at
		t.rotation.y = atan2(fire.x - at.x, fire.y - at.z)
		t.add_child(AssetLib.instance("res://assets/models/buildings/SM_Bld_Player_Canopy.gltf"))
		_scene[key] = t
	return keys


## A step or two from where someone stands, on the same floor.
func _beside(at: Vector3, st: Dictionary) -> Vector3:
	var cave := _cave(str(st.cave)) if st.has("cave") else null
	for k in 12:
		var out := Vector2.from_angle(0.6 + k * TAU / 12.0) * 2.3
		var p := at + Vector3(out.x, 0.0, out.y)
		if cave == null:
			p = world.ground_point(p.x, p.z)
			if world.normal_at(p.x, p.z).y > 0.9 and world.is_scatter_site_free(p.x, p.z, 0.8):
				return p
			continue
		p.y = cave.floor_at(p + Vector3.UP * 0.8)
		var water := cave.water_at(p)
		if not is_nan(p.y) and absf(p.y - at.y) < 0.5 and (is_nan(water) or water < p.y):
			return p
	return at + Vector3(1.4, 0.0, 1.4)


func _light_fire(key: String, at: Vector3, underground: bool) -> Campfire:
	var f := Campfire.new()
	f.name = key.validate_node_name()
	f.structure_id = "story_" + key
	f.fx_size = 1.7 if underground else 1.0   # a big one: the hall is wide and there is no other light in it
	add_child(f)
	f.remove_from_group("interactable")   # their fire, not his: meat left on it would be lost with the step or a reload
	f.remove_from_group("structure")   # the save writes down every structure, and beasts keep off them: this is neither
	f.global_position = at
	f.load_state({"fuel": Campfire.MAX_FUEL, "lit": true, "eternal": true, "fx_size": f.fx_size})
	return f


## The hide of the bag is fresh red leather; one that is slept on is worn grey-brown.
static func _old_hide(fresh: Material) -> Material:
	if _hide == null and fresh is BaseMaterial3D:
		_hide = fresh.duplicate()
		_hide.albedo_texture = load("res://assets/models/buildings/textures/T_Bld_Fur_diff.jpg")
		_hide.albedo_color = Color(1.0, 0.94, 0.86)
		_hide.normal_enabled = false
		_hide.roughness_texture = null
		_hide.roughness = 1.0
		_hide.ao_enabled = false
		_hide.metallic_specular = 0.2
	return _hide


func _lay_kit(id: String, p: StoryPerson) -> Node3D:
	var kit := Node3D.new()
	kit.name = "kit_%s" % id
	kit.add_to_group("grass_bare")   # trodden down where someone lives, or their things are lost in the grass
	kit.set_meta("bare_radius", 1.9)
	add_child(kit)
	kit.position = p.global_position
	var face := p.global_basis.z.slide(Vector3.UP).normalized()
	var side := Vector3(face.z, 0.0, -face.x)
	for row: Array in KITS[id]:
		var at := p.global_position + side * float(row[1]) - face * float(row[2])
		at = world.ground_point(at.x, at.z)
		var up := world.normal_at(at.x, at.z)
		var thing := AssetLib.instance(HIDE_RUG if row[0] == "hide" else AssetLib.item_model_path(StringName(str(row[0]))))
		kit.add_child(thing)
		if row[0] == "hide":
			for mi: MeshInstance3D in thing.find_children("*", "MeshInstance3D", true, false):
				mi.material_override = _old_hide(mi.get_active_material(0))
		thing.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, p.rotation.y + float(row[3])) \
			* Basis.from_scale(Vector3.ONE * float(row[4])), at + up * 0.02)
	return kit


func _stand_person(id: String, at: Vector3) -> void:
	var p: StoryPerson = _people[id]
	p.global_position = at
	p.set_meta(&"stood", p.get_meta(&"place"))
	p.remove_meta(&"settled")
	var face := world.ground_point(ForestWorld.SPAWN.x, ForestWorld.SPAWN.y) if id in joined else at + Vector3(0, 0, 1)
	p.rotation.y = atan2(face.x - at.x, face.z - at.z)


func _person_spot(id: String, st: Dictionary) -> Vector2:
	if st.has("cave"):
		return _cave_mouth(str(st.cave))
	if id in joined or not st.has("at"):
		return ForestWorld.SPAWN + ForestWorld.Layout.spot(doc().people[id].camp)
	return ForestWorld.Layout.spot(st.at)


func _person_at(id: String, st: Dictionary) -> Vector3:
	if st.has("cave") and not id in joined:
		return _room_floor(str(st.cave), str(st.room), 0)
	return stand(_person_spot(id, st))


## Dry, level, open ground at or near a point: marks, people and foes are never put into a trunk, a wall or a river.
func stand(at: Vector2) -> Vector3:
	for k in 90:
		var p := at + Vector2.from_angle(k * 2.4) * sqrt(float(k)) * 1.9
		if world.height_at(p.x, p.y) > 0.7 and world.normal_at(p.x, p.y).y > 0.9 and not world.in_cave_cut(p.x, p.y, 1.0) \
				and (world.in_glade(p.x, p.y) or world.is_scatter_site_free(p.x, p.y, 0.9, k < 60)):
			return world.ground_point(p.x, p.y)
	return world.ground_point(at.x, at.y)


func _cave(id: String) -> UndergroundCave:
	if world.cave_system:
		for cave: UndergroundCave in world.cave_system.caves:
			if String(cave.def.id) == id:
				return cave
	return null


func _cave_mouth(id: String) -> Vector2:
	var cave := _cave(id)
	return Vector2(cave.openings[0].x, cave.openings[0].z) if cave else Vector2.INF


## A dry spot on a room's floor with headroom, `i` picks different ones.
func _room_floor(cave_id: String, room: String, i: int) -> Vector3:
	var cave := _cave(cave_id)
	if cave == null:
		return Vector3.INF
	for r: Dictionary in cave.rooms:
		if r.id != room:
			continue
		var lo := Vector3(r.aabb[0], r.aabb[1], r.aabb[2])
		var hi := Vector3(r.aabb[3], r.aabb[4], r.aabb[5])
		var mid := (lo + hi) * 0.5
		var found := 0
		for k in 240:
			var out := Vector2.from_angle(k * 2.4) * sqrt(k / 240.0)
			var p := mid + Vector3(out.x * (hi.x - lo.x) * 0.45, 0.0, out.y * (hi.z - lo.z) * 0.45)
			for level in 5:
				p.y = lerpf(lo.y + 0.6, hi.y, level / 5.0)
				if not cave.in_cave_air(p):
					continue
				var y := cave.floor_at(p)
				if is_nan(y):
					continue
				p.y = y + 0.1
				var water := cave.water_at(p)
				var flat := true
				for side: Vector3 in [Vector3(0.9, 0, 0), Vector3(-0.9, 0, 0), Vector3(0, 0, 0.9), Vector3(0, 0, -0.9)]:
					var f := cave.floor_at(p + side)
					flat = flat and not is_nan(f) and absf(f - y) < 0.6
				if flat and cave.clearance_at(p) > 1.9 and (is_nan(water) or water < y):
					if found == i * 6:
						return Vector3(p.x, y, p.z)
					found += 1
				break
	return Vector3.INF


func _lay_marks(st: Dictionary) -> void:
	var rows: Array = st.rooms if st.has("cave") else st.marks
	for i in rows.size():
		var row: Array = rows[i]
		var m := StoryMark.new()
		m.name = "mark_%s_%s_%d" % [quest().id, st.id, i]
		m.kind = StringName(str(row[-1]))
		m.line_key = "SAY_%s_%s_%d" % [quest().id.to_upper(), st.id.to_upper(), i + 1]
		m.done = i in seen
		var at := _room_floor(str(st.cave), str(row[0]), 0) if st.has("cave") else stand(ForestWorld.Layout.spot(row))
		if at == Vector3.INF:
			push_error("Story: no ground for %s" % m.name)
			seen.append(i)
			m.free()
			continue
		_marks.append(m)
		add_child(m)
		m.global_position = at
		m.rotation.y = float(absi(hash(m.name)) % 628) * 0.01
		if m.done and m.kind == &"effigy":
			m.topple()
		m.read.connect(_on_read.bind(i))


func _on_read(_mark: StoryMark, i: int) -> void:
	if not i in seen:
		seen.append(i)


func _on_spoke(n: int, id: String) -> void:
	var st := step()
	if st.get("do") == "talk" and st.who == id and n >= int(st.get("lines", 1)):
		_advance.call_deferred()


func _on_judged(verdict: String, id: String) -> void:
	var st := step()
	if st.get("do") != "judge" or st.who != id:
		return
	choices[quest().id] = verdict
	if verdict == "flee":
		_let_run(id)
	elif verdict == "spare":
		if st.get("release", false):
			choices[quest().id + "_word"] = "lie" if randf() < 0.4 else "true"
			_people[id]._say("SAY_%s_%s_SPARE" % [quest().id.to_upper(), st.id.to_upper()])
		for who: String in st.get("spared_join", []):
			_join(who)
	else:
		_put_down(id)
		for item: String in st.get("end_gift", {}):
			world.player.give_item(StringName(item), int(st.end_gift[item]))
		if st.has("release"):
			Events.notify.emit(Loc.t("MSG_%s_END" % id.to_upper()), &"danger")
	_advance.call_deferred()


## He takes the spear (the next step is the fight) or he falls where he sat.
func _put_down(id: String) -> void:
	var p: StoryPerson = _people[id]
	_people.erase(id)
	p.queue_free()
	if s + 1 < quest().steps.size() and quest().steps[s + 1].do == "kill":
		return
	var n := HumanNPC.new()
	n.setup("story_%s_dead" % id, p.tribe, p.body, world.factions, world, p.global_position, p.global_position, hash(id))
	n.group = TribeGroup.new("story_%s_dead" % id, p.tribe, p.global_position, p.global_position)
	n.group.members.append(n)
	add_child(n)
	n.die(false)


## He gets up and limps off toward his own, bleeding: whoever wants to can follow.
func _let_run(id: String) -> void:
	var p: StoryPerson = _people[id]
	_people.erase(id)
	p.queue_free()
	var to := ForestWorld.Layout.spot(quests()[1].steps[0].at)
	var n := HumanNPC.new()
	n.setup("story_%s_free" % id, p.tribe, p.body, world.factions, world, p.global_position, p.global_position, hash(id))
	n.raider = true  # he only goes where he is told
	n.armed = false
	add_child(n)
	n._limp = 0.6
	n.bleeding = 0.05
	n.raid_order(&"withdraw", world.ground_point(to.x, to.y))
	get_tree().create_timer(75.0).timeout.connect(func() -> void:
		if is_instance_valid(n) and not n.is_dead():
			n.queue_free())
	Events.notify.emit(Loc.t("MSG_%s_FLEE" % id.to_upper()), &"warn")


# ---------------------------------------------------------------- those who go along

## The call key and the tribe page: whoever was sent home or told to wait comes; if all are with him, they are let go.
## False when nobody goes with him yet.
func call_mates() -> bool:
	var all: Array = _mates.values().filter(func(m: Variant) -> bool: return is_instance_valid(m))
	if all.is_empty():
		return false
	var away := all.filter(func(m: Companion) -> bool: return m.waiting)
	for m: Companion in (all if away.is_empty() else away):
		if m.down:
			Events.notify.emit("%s: %s" % [m.get_display_name(), Loc.t("MATE_DOWN")], &"warn")
		elif away.is_empty():
			m.send_home()
		else:
			m.come()
	return true


## The one who goes along by that name, or null.
func mate(id: String) -> Companion:
	var m: Variant = _mates.get(id)
	return m if is_instance_valid(m) else null


func _take_along(id: String) -> void:
	var at: Vector3 = world.player.global_position + world.player.global_transform.basis.x * 1.5
	if _people.has(id):
		at = _people[id].global_position
		_people[id].queue_free()
		_people.erase(id)
	mates[id] = {}
	_add_mate(id, at)


func _add_mate(id: String, at: Vector3) -> void:
	var m := Companion.new()
	m.join(id, str(doc().people[id].model), world, at + Vector3.UP * 0.1)
	m.lodge = stand(ForestWorld.SPAWN + MATE_HOME)
	m.load_state(mates[id])
	_mates[id] = m
	add_child(m)
	if m.sent:
		m.settle()


## After a save is opened they are beside him again.
func _mind_mates() -> void:
	for id: String in mates:
		if not is_instance_valid(_mates.get(id)):
			var p: Node3D = world.player
			_add_mate(id, p.global_position + p.global_transform.basis.z * 1.8)
			continue
		var m: Companion = _mates[id]
		if m.sent and not m.down and m.global_position.distance_to(world.player.global_position) > Companion.LOST \
				and m.global_position.distance_to(m.lodge) > 6.0:
			m.settle()
		if not m.waiting and not m.down and world.player.is_on_floor() and not world.player.swimming \
				and m.global_position.distance_to(world.player.global_position) > LEFT_BEHIND:
			m.come(false)
			m._remember(world.player)
			m._catch_up(world.player)  # called while the player swam or fell: there was no trail to turn up on
		if m.down and m.global_position.distance_to(world.player.global_position) > LEFT_BEHIND:
			m.rise(0.35)  # nobody thinks that far away (SimBubble): he has got up by the time he is seen again
			if not m.waiting:
				m._catch_up(world.player)


## The Grey People's smoke stands over the wood from the first morning until their fire is dead.
func _mind_smoke() -> void:
	var up := str(quest().get("id", "")) == "smoke" and str(step().get("do", "")) == "kill"
	if up and _smoke == null:
		var at := stand(ForestWorld.Layout.spot(step().at))
		_smoke = SmokeSign.new()
		add_child(_smoke)
		_smoke.global_position = at + Vector3.UP * 1.5
	elif not up and _smoke:
		_smoke.out()
		_smoke = null


## The night after the choice: who comes, and how many.
func _mind_first_night() -> void:
	if choices.get("white_band", "") == "coming" and not world.raids.active():
		choices["white_band"] = "came"  # it is over; until then a reload brings them again
	if not men_tonight() or choices.has("white_band") or world.raids.active():
		return
	var hour := world.day_night.time_hours
	var here: Vector3 = world.player.global_position
	if hour < 22.0 and hour > 3.0 or Vector2(here.x, here.z).distance_to(ForestWorld.SPAWN) > 160.0:
		return
	if not world.raids.start(GREY, 3 if choices.white == "flee" else 2, 95.0).is_empty():
		choices["white_band"] = "coming"
		Events.notify.emit(Loc.t("MSG_MEN_TONIGHT"), &"danger")


## The night slept through at once (time_sim): they come all the same, and wake him.
func simulate(_seconds: float) -> void:
	if not active or not is_instance_valid(world.player) or world.player.dead or world.raids.active():
		return
	_mind_first_night()
	if world.raids.active():
		world.raids.wake_player = true


# ---------------------------------------------------------------- watching

func _process(delta: float) -> void:
	if not active or not is_instance_valid(world.player):
		return
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.4
	check()


## Looks at the step once. The timer calls it; so do the tests.
func check() -> void:
	var st := step()
	_mind_people(st)
	_mind_scene()
	_mind_mates()
	_mind_smoke()
	if not world.player.dead:
		_mind_first_night()
	if st.is_empty() or world.player.dead:
		if raid_on:
			raid_on = false  # he fell: the night will come again
		return
	if str(st.do) in ["kill", "beast"]:
		_stream_foes(st)
	elif str(st.do) == "raid":
		_mind_raid(st)
	if _met(st):
		if bool(st.get("take", false)):
			for item: String in st.items:
				world.player.inventory.remove_item(StringName(item), int(st.items[item]))
		_advance()


func _total(st: Dictionary) -> int:
	match str(st.do):
		"search": return st.rooms.size() if st.has("cave") else st.marks.size()
		"kill", "beast", "build":
			var by: Dictionary = st.get("n_by", {})
			for key: String in [str(choices.get("white_word", "")), str(choices.get("white", ""))]:
				if by.has(key):
					return int(by[key])
			return int(st.get("n", 1))
		"have":
			var n := 0
			for item: String in st.items:
				n += int(st.items[item])
			return n
	return 1


func _count(st: Dictionary) -> int:
	match str(st.do):
		"search": return seen.size()
		"kill", "beast": return fallen
		"build":
			var n := 0
			for p: Node in world.structures_root.get_children():
				if p is BuildingPiece and p.built and p.piece_id == StringName(str(st.piece)) and ForestWorld.is_player_structure(p.structure_id):
					n += 1
			return n
		"have":
			var n := 0
			for item: String in st.items:
				if world.player:
					var bag: Inventory = world.player.inventory
					var held := 1 if bag.hand and bag.hand.id == StringName(item) else 0
					n += mini(bag.count_of(StringName(item)) + held, int(st.items[item]))
			return n
	return 0


func _met(st: Dictionary) -> bool:
	var here: Vector3 = world.player.global_position
	match str(st.do):
		"have":
			return _count(st) >= _total(st) and (not st.has("at") or Vector2(here.x, here.z).distance_to(ForestWorld.Layout.spot(st.at)) < float(st.get("r", 25.0)))
		"search", "kill", "beast", "build":
			return _count(st) >= _total(st)
		"reach":
			return Vector2(here.x, here.z).distance_to(ForestWorld.Layout.spot(st.at)) < float(st.get("r", 40.0))
		"cave":
			var cave := world.cave_system.cave_at(here + Vector3.UP * 0.5) if world.cave_system else null
			return cave != null and String(cave.def.id) == str(st.cave) and (not st.has("room") or cave.room_def(here + Vector3.UP * 0.5).get("id", "") == st.room)
		"fire":
			for f: Campfire in world.get_tree().get_nodes_in_group("campfire"):
				if f.is_lit() and ForestWorld.is_player_structure(f.structure_id):
					return true
		"shelter":
			for n: Node in world.structures_root.get_children():
				if not ForestWorld.is_player_structure(str(n.get("structure_id"))):
					continue
				if str(n.get("structure_type")) == "bed" or (n is BuildingPiece and n.built and n.piece_id in ROOFS):
					return true
		"dawn":
			var clock := world.day_night
			return clock.day >= since_day + int(st.get("nights", 1)) and clock.time_hours > DayNight.SUNRISE
		"resident":
			return world.cave_system.resident_gone("%s:%s" % [st.cave, st.species])
		"raid":
			return fallen > 0
	return false


## The Grey People, or the beasts, of the step: there while the player is near, gone when he is far. The dead count.
func _stream_foes(st: Dictionary) -> void:
	var underground := st.has("cave")
	var center := _room_floor(str(st.cave), str(st.room), 0) if underground else stand(ForestWorld.Layout.spot(st.at))
	if center == Vector3.INF:
		fallen = _total(st)
		return
	var d: float = center.distance_to(world.player.global_position)
	_foes = _foes.filter(func(f: Variant) -> bool: return is_instance_valid(f) and not f.is_dead())
	if d > FOE_DROP:
		for f in _foes:
			f.queue_free()
		_foes.clear()
		return
	for f in _foes.duplicate():  # one that ran off is replaced, or the step would wait for him for ever
		if f.global_position.distance_to(center) > 110.0 and f.global_position.distance_to(world.player.global_position) > 60.0:
			if f is HumanNPC and f.group:
				f.group.members.erase(f)
			f.queue_free()
			_foes.erase(f)
	var want := _total(st) - fallen - _foes.size()
	if d > (CAVE_FOE_LOAD if underground else FOE_LOAD) or want <= 0:
		return
	if underground and not _cave(str(st.cave)).is_ready_near(center):
		return
	if str(st.do) == "beast":
		for a in world.wildlife._place_herd(StringName(str(st.species)), want, center):
			a.died.connect(func(_a: Animal) -> void: _on_fallen())
			_foes.append(a)
		return
	if st.has("n_by") and choices.get("white_word", "") == "lie" and not choices.has("white_seen"):
		choices["white_seen"] = "yes"
		Events.notify.emit(Loc.t("MSG_STRAY_LIED"), &"danger")
	_group = TribeGroup.new("story_%s_%s" % [quest().id, st.id], GREY, center, center)
	_group.guards = true
	for k in want:
		var i := fallen + k
		var at := _room_floor(str(st.cave), str(st.room), k + 1) if underground else stand(Vector2(center.x, center.z) + Vector2.from_angle(TAU * i / _total(st)) * 6.0)
		if at == Vector3.INF:
			at = center
		var n := HumanNPC.new()
		var chief: bool = bool(st.get("chief", false)) and i == _total(st) - 1
		n.setup("story_%s_%s_%d" % [quest().id, st.id, i], GREY, str(st.get("body", "GREY2")) if chief else ["GREY1", "GREY3", "GREY2"][i % 3],
			world.factions, world, center, at + Vector3.UP * 0.1, hash(st.id) + i)
		n.group = _group
		n.armed = true
		if chief:
			n.weapon = &"club"
		if chief:
			n.max_health = 190.0
			n.health = 190.0
		_group.members.append(n)
		n.errand = _busy_with(i, at, center, underground)
		add_child(n)
		n.died.connect(func(_n: HumanNPC) -> void: _on_fallen())
		_foes.append(n)


## They live there: each has his work, and now and then he straightens up and looks round.
func _busy_with(i: int, at: Vector3, center: Vector3, underground: bool) -> Array:
	var out := at + (at - center)
	if underground:
		return [Bands.stop(at, center, [&"knap", &"eat", &"sharpen"][i % 3], 30.0), Bands.stop(at, out, &"watch", 8.0)]
	return [Bands.stop(at, center, [&"chop", &"scrape", &"sharpen", &"eat", &"knap"][i % 5], 26.0), Bands.stop(at, out, &"watch", 9.0)]


func _on_fallen() -> void:
	fallen += 1


## The Grey People come for the camp at night, once he is there to meet them.
func _mind_raid(st: Dictionary) -> void:
	var raids := world.raids
	if raid_on:
		if not raids.active():
			raid_on = false
			fallen = 1
		return
	var here: Vector3 = world.player.global_position
	if raids.active() or not world.day_night.is_night() or Vector2(here.x, here.z).distance_to(ForestWorld.SPAWN) > CAMP_NEAR:
		return
	raid_on = not raids.start(GREY, int(st.get("n", 4)), 105.0).is_empty()


# ---------------------------------------------------------------- the end

func _finish() -> void:
	if ended:
		return
	ended = true
	var key := ending()
	world.add_journal("JOURNAL_" + key)
	if choices.get("belly", "") == "spare":
		world.factions.change(GREY, 75.0, &"story")
	_show_card(key)


## Two choices make the ending: what became of the runaway and what became of the one who feeds.
func ending() -> String:
	return "END_%s_%s" % [str(choices.get("ashes", "spare")).to_upper(), str(choices.get("belly", "spare")).to_upper()]


func _show_card(key: String) -> void:
	_card = CanvasLayer.new()
	_card.name = "EndingCard"
	_card.layer = 32
	_card.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_card)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.045, 0.05, 0.93)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	center.add_child(box)
	for row: Array in [[Loc.t("REALM_NAME"), 16, Color(UITheme.BONE, 0.72)], [Loc.t(key + "_TITLE"), 42, UITheme.GOLD_HI], [Loc.t(key + "_BODY"), 20, UITheme.BONE]]:
		var text := UITheme.caption(row[0], row[1], row[2], 500)
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(680, 0)
		box.add_child(text)
	var go := Button.new()
	go.name = "Continue"
	go.text = Loc.t("END_CONTINUE")
	go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	go.pressed.connect(dismiss)
	box.add_child(go)
	_hold(true)
	go.grab_focus()
	get_tree().paused = true  # nothing hunts him while he reads


func dismiss() -> void:
	if _card == null:
		return
	_card.queue_free()
	_card = null
	get_tree().paused = false
	_hold(false)
	finished.emit()


func card_open() -> bool:
	return _card != null


func _exit_tree() -> void:
	if _card:
		get_tree().paused = false


func _hold(on: bool) -> void:
	if is_instance_valid(world.player):
		world.player.input_enabled = not on
	if on and _mouse < 0:
		_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not on and _mouse >= 0:
		Input.mouse_mode = _mouse as Input.MouseMode
		_mouse = -1
