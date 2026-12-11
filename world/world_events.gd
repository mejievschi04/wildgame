class_name WorldEvents
extends Node
## Dynamic open-world events (story spec §7). They are not quests and not the campaign.
## The clock starts them from the region they belong to, whether or not anyone is near.
## Ion can step in, wait, leave, or come back later for what the event left behind.
## A reload does not pay that leftover out twice.
##
## Categories: animal, nature, people, community, conflict, season.


const NEAR := 36.0
const EMBODY := 90.0
const MAX_LIVE := 2
const FIRST_DAY := 2
const MEAT := &"meat_raw"
const DRIED := &"meat_dried"
const COOKED := &"meat_cooked"
const PEOPLE_MODEL := "res://assets/models/humans/SK_Human_SapiensM.gltf"

## One pass through the valley. `region` is a ForestWorld.REGIONS key, never the player's position.
## `nudge` moves a camp event off the fire. `span` is how many days it runs if nobody ends it.
const CATALOG := [
	{"id": "herd_attacked", "cat": "animal", "region": "steppe", "span": 2, "remains": MEAT, "remain_n": 2,
		"cast": [{"species": "mammoth", "n": 1, "role": "prey"}, {"species": "wolf", "n": 2, "role": "hunter"}]},
	{"id": "herd_migration", "cat": "animal", "region": "sakhal", "span": 2,
		"cast": [{"species": "deer", "n": 3, "role": "prey"}]},
	{"id": "predator_hunt", "cat": "animal", "region": "kharum", "span": 2, "remains": MEAT, "remain_n": 2,
		"cast": [{"species": "deer", "n": 1, "role": "prey"}, {"species": "wolf", "n": 2, "role": "hunter"}]},
	{"id": "territory_fight", "cat": "animal", "region": "canyon", "span": 2, "remains": MEAT, "remain_n": 1,
		"cast": [{"species": "bear", "n": 1, "role": "prey"}, {"species": "wolf", "n": 2, "role": "hunter"}]},
	{"id": "storm", "cat": "nature", "region": "ossara", "nudge": Vector2(34, -62), "span": 1, "weather": "storm"},
	{"id": "wildfire", "cat": "nature", "region": "canyon", "nudge": Vector2(80, 40), "span": 2},
	{"id": "flood", "cat": "nature", "region": "swamp", "span": 2},
	{"id": "rockfall", "cat": "nature", "region": "aruun", "span": 2},
	{"id": "wounded_hunter", "cat": "people", "region": "sakhal", "nudge": Vector2(50, 20), "span": 2, "person": true},
	{"id": "refugees", "cat": "people", "region": "steppe", "nudge": Vector2(-60, 30), "span": 2, "person": true},
	{"id": "tribe_meeting", "cat": "people", "region": "canyon", "nudge": Vector2(30, -70), "span": 1, "person": true},
	{"id": "sickness", "cat": "community", "region": "ossara", "nudge": Vector2(46, -88), "span": 2, "person": true},
	{"id": "quarrel", "cat": "community", "region": "ossara", "nudge": Vector2(-96, 28), "span": 2, "person": true},
	{"id": "birth", "cat": "community", "region": "ossara", "nudge": Vector2(72, 96), "span": 1, "person": true},
	{"id": "food_short", "cat": "community", "region": "ossara", "nudge": Vector2(-44, 118), "span": 3, "person": true,
		"item": COOKED, "item_n": 1},
	{"id": "incursion", "cat": "conflict", "region": "aruun", "nudge": Vector2(40, -30), "span": 2, "person": true,
		"remains": DRIED, "remain_n": 1},
	{"id": "territory_dispute", "cat": "conflict", "region": "swamp", "nudge": Vector2(70, 20), "span": 2, "person": true},
	{"id": "camp_attack", "cat": "conflict", "region": "kharum", "nudge": Vector2(-50, 40), "span": 2, "person": true,
		"remains": DRIED, "remain_n": 1},
	{"id": "game_migration", "cat": "season", "region": "steppe", "nudge": Vector2(90, -40), "span": 2,
		"cast": [{"species": "deer", "n": 3, "role": "prey"}]},
	{"id": "water_freeze", "cat": "season", "region": "meyra", "span": 2, "weather": "cold_snap"},
	{"id": "famine", "cat": "season", "region": "ossara", "nudge": Vector2(118, -36), "span": 4, "person": true,
		"item": COOKED, "item_n": 1},
]

var world: ForestWorld
var live: Array = []
var past: Array = []
var next_i := 0
var _cursor := -1


func bind(w: ForestWorld) -> void:
	world = w


func ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for row in CATALOG:
		out.append(str(row["id"]))
	return out


func categories() -> PackedStringArray:
	var seen := {}
	var out: PackedStringArray = []
	for row in CATALOG:
		var cat := str(row["cat"])
		if seen.has(cat):
			continue
		seen[cat] = true
		out.append(cat)
	return out


func is_live(id: String) -> bool:
	return not _live_row(id).is_empty()


func outcome(id: String) -> String:
	var row := _past_row(id)
	return "" if row.is_empty() else str(row.get("outcome", ""))


func place_of(id: String) -> Vector2:
	var def := _def(id)
	if def.is_empty():
		return Vector2.INF
	var key := StringName(str(def["region"]))
	var base: Vector2 = ForestWorld.REGIONS.get(key, ForestWorld.SPAWN)
	var nudge: Variant = def.get("nudge", Vector2.ZERO)
	if nudge is Vector2:
		return base + (nudge as Vector2)
	return base


func journal_key(id: String, part: String = "") -> String:
	return "JOURNAL_EVT_%s%s" % [id.to_upper(), part]


## Start one event now. The daily clock uses the same path. A second start does not stack it.
func start_event(id: String) -> bool:
	if _def(id).is_empty() or _busy(id):
		return false
	_begin(_def(id), _day())
	return true


## intervene, wait, and leave only count at the place. scavenge pays the leftover once.
func act(id: String, action: String, player: Node = null) -> bool:
	if action == "scavenge":
		return _scavenge(id, player)
	var row := _live_row(id)
	if row.is_empty() or not _near(id):
		return false
	if action == "wait":
		row["stance"] = "wait"
		return true
	if action == "leave":
		row["stance"] = "leave"
		return true
	if action != "intervene":
		return false
	var def := _def(id)
	var item := str(def.get("item", ""))
	var need := int(def.get("item_n", 0))
	if item != "" and need > 0 and not _pay(player, StringName(item), need):
		return false
	_close(row, "stepped")
	return true


func tick() -> void:
	if world == null or world.menu_mode:
		return
	var today := _day()
	if _cursor < 0:
		# The first time this valley is seen, do not replay every missed day as a stack of events.
		_cursor = maxi(today, 1)
		if today >= FIRST_DAY:
			_start_next(today)
	else:
		while _cursor < today:
			_cursor += 1
			_resolve_due(_cursor)
			_start_next(_cursor)
	_embody()
	_note_kills()
	_sync_marks()


func save_state() -> Dictionary:
	return {
		"cursor": _cursor, "next": next_i,
		"live": live.duplicate(true), "past": past.duplicate(true),
	}


func load_state(d: Dictionary) -> void:
	if d.is_empty():
		return
	_cursor = int(d.get("cursor", _cursor))
	next_i = int(d.get("next", next_i))
	live = _rows(d.get("live", []))
	past = _rows(d.get("past", []))
	# The animals are not part of this save. A fight still going can be met again; a paid leftover stays paid.
	for row in live:
		(row as Dictionary).erase("embodied")


func _process(_delta: float) -> void:
	tick()


func _start_next(today: int) -> void:
	if today < FIRST_DAY or next_i >= CATALOG.size() or _live_count() >= MAX_LIVE:
		return
	var def: Dictionary = CATALOG[next_i]
	next_i += 1
	if _busy(str(def["id"])):
		return
	_begin(def, today)


func _begin(def: Dictionary, today: int) -> void:
	var id := str(def["id"])
	live.append({"id": id, "day": today, "span": int(def.get("span", 1)), "stance": ""})
	_say(journal_key(id), journal_key(id, "_TITLE"), &"info")
	var sky := str(def.get("weather", ""))
	if sky != "" and world != null and world.weather != null and world.weather.has_method("set_state"):
		world.weather.set_state(StringName(sky), true)
	_sync_marks()


func _resolve_due(today: int) -> void:
	var due: Array = []
	for row in live:
		var ev: Dictionary = row
		if today >= int(ev["day"]) + int(ev["span"]):
			due.append(ev)
	for ev in due:
		_close(ev, _stance_outcome(ev))


func _stance_outcome(ev: Dictionary) -> String:
	var stance := str(ev.get("stance", ""))
	if stance == "wait":
		return "waited"
	if stance == "leave":
		return "left"
	return "unseen"


func _close(ev: Dictionary, outcome_id: String) -> void:
	var id := str(ev.get("id", ""))
	if id == "" or _live_row(id).is_empty():
		return
	var keep: Array = []
	for row in live:
		if str((row as Dictionary).get("id", "")) != id:
			keep.append(row)
	live = keep
	_clear_cast(id)
	past.append({"id": id, "day": _day(), "outcome": outcome_id, "scavenged": false})
	_say(journal_key(id, "_" + outcome_id.to_upper()), "JOURNAL_EVT_%s_TITLE" % outcome_id.to_upper(),
		&"good" if outcome_id == "stepped" else &"warn")
	_sync_marks()


func _scavenge(id: String, player: Node) -> bool:
	var row := _past_row(id)
	if row.is_empty() or bool(row.get("scavenged", false)) or not _near(id):
		return false
	if str(row.get("outcome", "")) == "stepped":
		return false
	var def := _def(id)
	var item := str(def.get("remains", ""))
	var n := int(def.get("remain_n", 0))
	if item == "" or n <= 0:
		return false
	var who := player if player != null else _player()
	if who == null:
		return false
	var inv = who.get("inventory")
	if inv == null:
		return false
	if int(inv.add_item(StringName(item), n)) != 0:
		return false
	row["scavenged"] = true
	_say(journal_key(id, "_SCAVENGED"), "JOURNAL_EVT_SCAVENGED_TITLE", &"good")
	_sync_marks()
	return true


func _pay(player: Node, item: StringName, n: int) -> bool:
	var who := player if player != null else _player()
	if who == null:
		return false
	var inv = who.get("inventory")
	if inv == null or int(inv.count_of(item)) < n:
		return false
	return bool(inv.remove_item(item, n))


func _embody() -> void:
	if world == null or world.wildlife == null or not world.wildlife.is_inside_tree():
		return
	var at := _player_point()
	if at == Vector3.INF:
		return
	for row in live:
		var ev: Dictionary = row
		if bool(ev.get("embodied", false)):
			continue
		var id := str(ev["id"])
		if _flat(at, place_of(id)) > EMBODY:
			continue
		if _spawn_cast(id):
			ev["embodied"] = true


func _spawn_cast(id: String) -> bool:
	var cast: Array = _def(id).get("cast", [])
	if cast.is_empty():
		return false
	var origin := _ground(place_of(id))
	var spawned := false
	var i := 0
	for spec in cast:
		var species := StringName(str(spec["species"]))
		var role := str(spec["role"])
		for _n in int(spec["n"]):
			var pos := origin + Vector3(float(i) * 4.0, 0.0, 0.0)
			var animal := world.wildlife.spawn(species, pos, "evt_%s_%d" % [id, i])
			i += 1
			if animal == null:
				continue
			animal.set_meta(&"event_id", id)
			animal.set_meta(&"event_role", role)
			spawned = true
	return spawned


func _note_kills() -> void:
	var stepped: Array = []
	for row in live:
		var ev: Dictionary = row
		if not bool(ev.get("embodied", false)):
			continue
		var saw := 0
		var dead := 0
		for animal in _cast(str(ev["id"])):
			if str(animal.get_meta(&"event_role", "")) != "hunter":
				continue
			saw += 1
			if animal.is_dead():
				dead += 1
		if saw > 0 and dead == saw:
			stepped.append(ev)
	for ev in stepped:
		_close(ev, "stepped")


func _clear_cast(id: String) -> void:
	for animal in _cast(id):
		if animal.is_dead():
			continue
		animal.queue_free()


func _cast(id: String) -> Array:
	var out: Array = []
	if world == null or world.wildlife == null:
		return out
	for child in world.wildlife.get_children():
		if child is Animal and str((child as Animal).get_meta(&"event_id", "")) == id \
				and not (child as Animal).is_queued_for_deletion():
			out.append(child)
	return out


func _sync_marks() -> void:
	if not is_inside_tree():
		return
	for id in ids():
		var node_name := "Evt_" + id
		var want := is_live(id) or _has_remains(id)
		var have := get_node_or_null(node_name)
		if not want:
			if have != null:
				have.queue_free()
			continue
		if have != null:
			continue
		var mark := Mark.new()
		mark.events = self
		mark.event_id = id
		mark.name = node_name
		add_child(mark)
		mark.position = _ground(place_of(id))
		if bool(_def(id).get("person", false)):
			_dress(mark)


func _has_remains(id: String) -> bool:
	var row := _past_row(id)
	if row.is_empty() or bool(row.get("scavenged", false)):
		return false
	if str(row.get("outcome", "")) == "stepped":
		return false
	return int(_def(id).get("remain_n", 0)) > 0 and str(_def(id).get("remains", "")) != ""


func _dress(body: Node3D) -> void:
	var model := AssetLib.instance(PEOPLE_MODEL)
	if model == null:
		return
	body.add_child(model)
	HumanNPC._tune_skin(model)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var anim: AnimationPlayer = players[0]
	if not anim.has_animation("idle"):
		return
	anim.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
	anim.play("idle")


func _say(key: String, title: String, kind: StringName) -> void:
	if world != null and world.has_method("add_journal"):
		world.add_journal(key)
	if Loc.has_key(title):
		Events.notify.emit(Loc.t(title), kind)


func _def(id: String) -> Dictionary:
	for row in CATALOG:
		if str(row["id"]) == id:
			return row
	return {}


func _busy(id: String) -> bool:
	return is_live(id) or not _past_row(id).is_empty()


func _live_row(id: String) -> Dictionary:
	for row in live:
		if str((row as Dictionary).get("id", "")) == id:
			return row
	return {}


func _past_row(id: String) -> Dictionary:
	for row in past:
		if str((row as Dictionary).get("id", "")) == id:
			return row
	return {}


func _live_count() -> int:
	return live.size()


func _rows(value: Variant) -> Array:
	var out: Array = []
	if value is Array:
		for row in value:
			if row is Dictionary:
				out.append((row as Dictionary).duplicate(true))
	return out


func _day() -> int:
	if world != null and world.day_night != null:
		return world.day_night.day
	return 1


func _near(id: String) -> bool:
	var at := _player_point()
	if at == Vector3.INF:
		return false
	return _flat(at, place_of(id)) <= NEAR


func _player() -> Node:
	return world.player if world != null else null


func _player_point() -> Vector3:
	var p := _player()
	if p is Node3D:
		var body := p as Node3D
		if body.is_inside_tree():
			return body.global_position
		return body.position
	return Vector3.INF


func _ground(flat: Vector2) -> Vector3:
	if world != null:
		return world.ground_point(flat.x, flat.y)
	return Vector3(flat.x, 0.0, flat.y)


func _flat(a: Vector3, b: Vector2) -> float:
	return Vector2(a.x - b.x, a.z - b.y).length()


class Mark extends StaticBody3D:
	var events
	var event_id := ""
	var shown := 0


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


	func get_display_name() -> String:
		if events == null:
			return ""
		return Loc.t(events.journal_key(event_id, "_TITLE"))


	func get_status_text() -> String:
		if events == null:
			return ""
		return Loc.t(events.journal_key(event_id))


	func get_interactions(player: Node) -> Array:
		var opts: Array = []
		var verbs := _verbs()
		if verbs.is_empty() or events == null:
			return opts
		var verb := _verb()
		opts.append({"action": &"interact", "text": Loc.t(_verb_key(verb)), "hold": 0.35,
			"enabled": _enabled(player, verb)})
		if verbs.size() > 1:
			opts.append({"action": &"alt_interact", "text": Loc.t("ACT_EVT_NEXT"), "hold": 0.0, "enabled": true})
		return opts


	func perform_interaction(player: Node, action: StringName) -> void:
		if events == null:
			return
		if action == &"alt_interact":
			var verbs := _verbs()
			if verbs.size() > 1:
				shown = (shown + 1) % verbs.size()
			return
		if action != &"interact":
			return
		var verb := _verb()
		if verb != "":
			events.act(event_id, verb, player)


	func _verbs() -> PackedStringArray:
		var out: PackedStringArray = []
		if events == null:
			return out
		if events.is_live(event_id):
			out.append("intervene")
			out.append("wait")
			out.append("leave")
			return out
		if events._has_remains(event_id):
			out.append("scavenge")
		return out


	func _verb() -> String:
		var verbs := _verbs()
		if verbs.is_empty():
			return ""
		if shown < 0 or shown >= verbs.size():
			shown = 0
		return verbs[shown]


	func _verb_key(verb: String) -> String:
		match verb:
			"wait":
				return "ACT_EVT_WAIT"
			"leave":
				return "ACT_EVT_LEAVE"
			"scavenge":
				return "ACT_EVT_SCAVENGE"
			_:
				return "ACT_EVT_INTERVENE"


	func _enabled(player: Node, verb: String) -> bool:
		if verb != "intervene" or events == null:
			return true
		var def: Dictionary = events._def(event_id)
		var item := str(def.get("item", ""))
		var need := int(def.get("item_n", 0))
		if item == "" or need <= 0:
			return true
		if player == null:
			return false
		var inv = player.get("inventory")
		return inv != null and int(inv.count_of(StringName(item))) >= need
