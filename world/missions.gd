class_name Missions
extends Node
## Open-world errands beside the campaign, and the sixteen side quests (story spec §6).
## The errands are hunt, fetch, scout, and help. Each can be taken, left alone, or finished
## without the others. Nothing here reads or writes the campaign or the chapter.
##
## Ion starts one errand at the asker, ASKER_OFFSET from player_camp (south, a little west of the fire).
## The prompt names one errand. Interact takes that one. The other key shows the next and does not take it.
## Walking away leaves every untaken errand open. The survivor (HELP_OFFSET, west of camp)
## can start the help errand, and only that one. A taken errand finishes on its own terms:
## the marked deer dies, the fiber is handed over, the landmark is reached, or the survivor is helped.
##
## Side quests are a second list. One becomes known each new day, not before its offer_day.
## Some of them name a deadline in the journal. If that day comes and the work is still open, the
## person is lost. The asker's four errands are not part of that list.


const EventsScript := preload("res://world/world_events.gd")
const IDS: PackedStringArray = ["hunt", "fetch", "scout", "help"]
const OPEN := "open"
const TAKEN := "taken"
const DONE := "done"
const LOCKED := "locked"
const FAILED := "failed"
const SIDE_REACH := 18.0
const BEAR_SIDE := "sq14_great_bear"
## Sixteen side quests, in spec order. `at` is where the ask is heard, `site` is where a reach quest ends.
## `days` is the deadline once it is heard. 0 means it waits. The four errands are not in this table.
const SIDES := [
	{"id": "sq01_lost_child", "code": "SQ01", "kind": "reach", "offer_day": 2, "days": 2,
		"at": Vector2(48, -90), "site": Vector2(240, 180)},
	{"id": "sq02_last_mammoth", "code": "SQ02", "kind": "choice", "offer_day": 3, "days": 0,
		"at": Vector2(160, 200), "verbs": {"guide": "ACT_SQ02_GUIDE", "leave": "ACT_SQ02_LEAVE"}},
	{"id": "sq03_bone_cave", "code": "SQ03", "kind": "reach", "offer_day": 4, "days": 4,
		"at": Vector2(70, 100), "site": Vector2(320, -80)},
	{"id": "sq04_one_hand", "code": "SQ04", "kind": "speak", "offer_day": 5, "days": 0,
		"at": Vector2(-48, 100), "verbs": {"speak": "ACT_SQ04_TEACH"}},
	{"id": "sq05_poison_water", "code": "SQ05", "kind": "reach", "offer_day": 6, "days": 3,
		"at": Vector2(90, -60), "site": Vector2(-200, -280)},
	{"id": "sq06_lone_wolf", "code": "SQ06", "kind": "choice", "offer_day": 7, "days": 0,
		"at": Vector2(-130, 80), "verbs": {"tend": "ACT_SQ06_TEND", "drive": "ACT_SQ06_DRIVE"}},
	{"id": "sq07_rival_kin", "code": "SQ07", "kind": "choice", "offer_day": 8, "days": 3,
		"at": Vector2(210, -90), "verbs": {"treat": "ACT_SQ07_TREAT", "abandon": "ACT_SQ07_ABANDON", "drive": "ACT_SQ07_DRIVE"}},
	{"id": "sq08_wildfire", "code": "SQ08", "kind": "reach", "offer_day": 9, "days": 2,
		"at": Vector2(20, 140), "site": Vector2(280, -200)},
	{"id": "sq09_lost_hunt", "code": "SQ09", "kind": "reach", "offer_day": 10, "days": 3,
		"at": Vector2(80, 50), "site": Vector2(-280, 220)},
	{"id": "sq10_elder_mountain", "code": "SQ10", "kind": "reach", "offer_day": 11, "days": 0,
		"at": Vector2(-70, -100), "site": Vector2(40, -380)},
	{"id": "sq11_winter_hunger", "code": "SQ11", "kind": "feed", "offer_day": 12, "days": 4,
		"at": Vector2(120, 150), "item": "meat_cooked", "count": 1, "verbs": {"feed": "ACT_SQ11_FEED"}},
	{"id": "sq12_empty_cradle", "code": "SQ12", "kind": "reach", "offer_day": 13, "days": 3,
		"at": Vector2(-30, 150), "site": Vector2(180, 340)},
	{"id": "sq13_dead_ground", "code": "SQ13", "kind": "reach", "offer_day": 14, "days": 0,
		"at": Vector2(150, -40), "site": Vector2(-360, 80)},
	{"id": "sq14_great_bear", "code": "SQ14", "kind": "bear", "offer_day": 15, "days": 0,
		"at": Vector2(230, 60), "verbs": {"hunt": "ACT_SQ14_HUNT", "yield": "ACT_SQ14_YIELD"}},
	{"id": "sq15_last_wish", "code": "SQ15", "kind": "speak", "offer_day": 16, "days": 2,
		"at": Vector2(-110, 120), "verbs": {"speak": "ACT_SQ15_GRANT"}},
	{"id": "sq16_tribeless", "code": "SQ16", "kind": "choice", "offer_day": 17, "days": 0,
		"at": Vector2(180, 170), "verbs": {"welcome": "ACT_SQ16_WELCOME", "refuse": "ACT_SQ16_REFUSE"}},
]
const NEED := &"fiber"
const NEED_COUNT := 3
const BEAST := &"deer"
const ASKER_OFFSET := Vector2(-18.0, 46.0)
const HUNT_OFFSET := Vector2(-64.0, 96.0)
const HELP_OFFSET := Vector2(-78.0, -36.0)
const SCOUT_OFFSET := Vector2(210.0, -24.0)
const SCOUT_CLEAR := 160.0
const SCOUT_REACH := 16.0
const BEAST_NEAR := 150.0
const JOURNAL := {
	"hunt": "JOURNAL_ERRAND_HUNT",
	"fetch": "JOURNAL_ERRAND_FETCH",
	"scout": "JOURNAL_ERRAND_SCOUT",
	"help": "JOURNAL_ERRAND_HELP",
}
const JOURNAL_DONE := {
	"hunt": "JOURNAL_ERRAND_HUNT_DONE",
	"fetch": "JOURNAL_ERRAND_FETCH_DONE",
	"scout": "JOURNAL_ERRAND_SCOUT_DONE",
	"help": "JOURNAL_ERRAND_HELP_DONE",
}
const ASKER_MODEL := "res://assets/models/humans/SK_Human_SapiensF.gltf"
const SURVIVOR_MODEL := "res://assets/models/humans/SK_Human_SapiensM.gltf"

var world: ForestWorld
var states: Dictionary = {}
var scout_point := Vector3.INF
var _beast_down := false
var _beast: Animal
var _placed := false
var side_states: Dictionary = {}
var side_meta: Dictionary = {}
var _side_day := -1
var _bear: Animal


func _ready() -> void:
	_ensure_states()
	_ensure_sides()
	if world != null and not world.menu_mode:
		_arm_events()
	if world == null or world.menu_mode:
		return
	_place_posts()


func _process(_delta: float) -> void:
	tick()


func bind(w: ForestWorld) -> void:
	world = w
	_ensure_states()


## The four errands, in list order, each with its state. Done ones stay in the list.
func list() -> Array:
	var out: Array = []
	for id in IDS:
		out.append({"id": id, "state": state_of(id)})
	return out


func state_of(id: String) -> String:
	_ensure_states()
	return str(states.get(id, ""))


func open_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for id in IDS:
		if state_of(id) == OPEN:
			out.append(id)
	return out


## Open errands, plus a fetch that was taken and still needs the fiber handed over.
func cycle_ids() -> PackedStringArray:
	var out := open_ids()
	if state_of("fetch") == TAKEN:
		out.append("fetch")
	return out


## Leave it open. No journal line.
func ignore(id: String) -> bool:
	return IDS.has(id) and state_of(id) == OPEN


func take(id: String) -> bool:
	if not IDS.has(id) or state_of(id) != OPEN:
		return false
	states[id] = TAKEN
	if id == "scout":
		_scout_point()
	_note(str(JOURNAL[id]))
	if id == "hunt":
		_summon_beast()
	return true


func hand_in(player: Node = null) -> bool:
	if state_of("fetch") != TAKEN:
		return false
	var who := player if player != null else _player()
	if need_count(who) < NEED_COUNT:
		return false
	var inv = who.get("inventory")
	if inv == null or not inv.remove_item(NEED, NEED_COUNT):
		return false
	return _close("fetch")


func aid() -> bool:
	if state_of("help") != TAKEN:
		return false
	return _close("help")


func need_count(player: Node) -> int:
	if player == null:
		return 0
	var inv = player.get("inventory")
	if inv == null:
		return 0
	return int(inv.count_of(NEED))


func title_key(id: String) -> String:
	if not JOURNAL.has(id):
		return ""
	var body: String = JOURNAL_DONE[id] if state_of(id) == DONE else JOURNAL[id]
	return body + "_TITLE"


func asker_flat() -> Vector2:
	return _camp() + ASKER_OFFSET


func hunt_flat() -> Vector2:
	return _camp() + HUNT_OFFSET


func help_flat() -> Vector2:
	return _camp() + HELP_OFFSET


func scout_at() -> Vector3:
	return _scout_point()


func tick() -> void:
	if world == null:
		return
	_ensure_states()
	if state_of("hunt") == TAKEN and not _beast_down:
		_summon_beast()
		if _beast != null and is_instance_valid(_beast) and _beast.is_dead():
			beast_killed(_beast)
	if state_of("scout") == TAKEN:
		var at := _player_point()
		if at != Vector3.INF and _flat(at, _scout_point()) <= SCOUT_REACH:
			_close("scout")
	_tick_sides()


func beast_killed(animal: Animal) -> void:
	if animal == null or state_of("hunt") != TAKEN or _beast_down:
		return
	if not bool(animal.get_meta(&"errand_mark", false)) or not animal.is_dead():
		return
	_beast_down = true
	_close("hunt")


func save_state() -> Dictionary:
	var sp: Array = []
	if scout_point != Vector3.INF:
		sp = [scout_point.x, scout_point.y, scout_point.z]
	var d := {"states": states.duplicate(), "beast_down": _beast_down, "scout": sp,
		"sides": side_states.duplicate(true), "side_meta": side_meta.duplicate(true), "side_day": _side_day}
	var ev := get_node_or_null("WorldEvents")
	if ev != null and ev.has_method("save_state"):
		d["events"] = ev.save_state()
	return d


func load_state(d: Dictionary) -> void:
	_ensure_states()
	if d.is_empty():
		return
	var saved: Dictionary = d.get("states", {})
	for id in IDS:
		var st := str(saved.get(id, OPEN))
		if st == OPEN or st == TAKEN or st == DONE:
			states[id] = st
	_beast_down = bool(d.get("beast_down", false)) or state_of("hunt") == DONE
	var sp: Array = d.get("scout", [])
	if sp.size() == 3:
		scout_point = Vector3(float(sp[0]), float(sp[1]), float(sp[2]))
	_load_sides(d)
	var ev := get_node_or_null("WorldEvents")
	if ev != null and ev.has_method("load_state") and d.has("events"):
		ev.load_state(d["events"])
	_ensure_side_posts(true)


func _ensure_states() -> void:
	for id in IDS:
		if not states.has(id):
			states[id] = OPEN


func _close(id: String) -> bool:
	if state_of(id) != TAKEN:
		return false
	states[id] = DONE
	_note(str(JOURNAL_DONE[id]))
	return true


func _note(key: String, kind: StringName = &"good") -> void:
	if world != null and world.has_method("add_journal"):
		world.add_journal(key)
	var title := key + "_TITLE"
	if Loc.has_key(title):
		Events.notify.emit(Loc.t(title), kind)


func _place_posts(dress := true) -> void:
	if _placed or world == null:
		return
	_placed = true
	_stand("Asker", "asker", asker_flat(), ASKER_MODEL, true, dress)
	_stand("Survivor", "survivor", help_flat(), SURVIVOR_MODEL, false, dress)


func _stand(node_name: String, role: String, flat: Vector2, model_path: String, sit: bool, dress: bool) -> void:
	var post := Post.new()
	post.board = self
	post.role = role
	post.name = node_name
	add_child(post)
	post.position = _stand_point(flat)
	if dress:
		_dress(post, model_path, sit)


func _stand_point(flat: Vector2) -> Vector3:
	var at := flat
	if world != null and world.is_inside_tree():
		if not world.is_scatter_site_free(at.x, at.y, 1.2):
			for step in [4.0, -4.0, 8.0, -8.0, 12.0, -12.0]:
				var shifted := flat + Vector2(step, 0.0)
				if world.is_scatter_site_free(shifted.x, shifted.y, 1.2):
					at = shifted
					break
	return _ground(at)


func _dress(body: Node3D, model_path: String, sit: bool) -> void:
	var model := AssetLib.instance(model_path)
	body.add_child(model)
	HumanNPC._tune_skin(model)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var anim: AnimationPlayer = players[0]
	var clip := "sit" if sit and anim.has_animation("sit") else "idle"
	if not anim.has_animation(clip):
		return
	anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	anim.play(clip)


func _summon_beast() -> void:
	if _beast_down or world == null or world.wildlife == null or not world.wildlife.is_inside_tree():
		return
	if _beast != null and is_instance_valid(_beast) and not _beast.is_queued_for_deletion():
		return
	var at := _ground(hunt_flat())
	var player_at := _player_point()
	if player_at != Vector3.INF and _flat(player_at, at) > BEAST_NEAR:
		return
	var animal := world.wildlife.spawn(BEAST, at, "errand_hunt")
	if animal == null:
		return
	animal.set_meta(&"errand_mark", true)
	if not animal.died.is_connected(_on_beast_died):
		animal.died.connect(_on_beast_died)
	_beast = animal


func _on_beast_died(animal: Animal) -> void:
	beast_killed(animal)


func _scout_point() -> Vector3:
	if scout_point != Vector3.INF:
		return scout_point
	scout_point = _pick_scout()
	return scout_point


func _pick_scout() -> Vector3:
	var camp := _camp()
	var best := Vector3.INF
	var best_d := INF
	if world != null and world.landmarks != null:
		for row in world.landmarks.placed:
			if row is not Array or (row as Array).size() < 2:
				continue
			var p: Vector3 = row[1]
			var d := Vector2(p.x - camp.x, p.z - camp.y).length()
			if d < SCOUT_CLEAR:
				continue
			if d < best_d:
				best_d = d
				best = p
	if best != Vector3.INF:
		return best
	return _ground(camp + SCOUT_OFFSET)


func _camp() -> Vector2:
	return ForestWorld.SPAWN


func _ground(flat: Vector2) -> Vector3:
	if world != null:
		return world.ground_point(flat.x, flat.y)
	return Vector3(flat.x, 0.0, flat.y)


func _player() -> Node:
	return world.player if world != null else null


func _player_point() -> Vector3:
	var p := _player()
	if p is Node3D:
		var body := p as Node3D
		# Outside the tree, global_position is not ready. The local position is where tests stand him.
		if body.is_inside_tree():
			return body.global_position
		return body.position
	return Vector3.INF


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func side_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for row in SIDES:
		out.append(str(row["id"]))
	return out


func side_state(id: String) -> String:
	_ensure_sides()
	return str(side_states.get(id, ""))


func side_code(id: String) -> String:
	var def := _side(id)
	return "" if def.is_empty() else str(def["code"])


func side_memory(id: String) -> String:
	return str(_meta(id).get("choice", ""))


func side_journal(id: String, suffix: String = "") -> String:
	return "JOURNAL_%s%s" % [side_code(id), suffix]


## The day this quest fails, or 0 when it has no deadline. Counted from the day it was heard.
func side_deadline(id: String) -> int:
	var days := int(_side(id).get("days", 0))
	if days <= 0:
		return 0
	var opened := int(_meta(id).get("opened", 0))
	if opened <= 0:
		return 0
	return opened + days


func side_place(id: String) -> Vector2:
	var def := _side(id)
	if def.is_empty():
		return Vector2.INF
	var site: Variant = def.get("site", null)
	if site is Vector2:
		return _camp() + (site as Vector2)
	var at: Variant = def.get("at", Vector2.ZERO)
	return _camp() + (at as Vector2)


func side_verbs(id: String) -> Dictionary:
	var verbs: Variant = _side(id).get("verbs", {})
	return verbs if verbs is Dictionary else {}


func side_can_feed(player: Node, id: String) -> bool:
	var def := _side(id)
	var item := StringName(str(def.get("item", "")))
	var need := int(def.get("count", 0))
	if item == &"" or need <= 0:
		return false
	var who := player if player != null else _player()
	if who == null:
		return false
	var inv = who.get("inventory")
	return inv != null and int(inv.count_of(item)) >= need


func side_title_key(id: String) -> String:
	var st := side_state(id)
	if st == FAILED:
		return side_journal(id, "_FAILED_TITLE")
	if st == DONE:
		return _done_key(id) + "_TITLE"
	return side_journal(id, "_TITLE")


func side_status(id: String) -> String:
	var title := Loc.t(side_title_key(id))
	if int(_side(id).get("days", 0)) > 0 and side_state(id) in [OPEN, TAKEN]:
		return "%s. %s" % [title, Loc.t(side_journal(id, "_DEADLINE_TITLE"))]
	return title


## Hear a side quest now. The daily clock calls this once a day for the earliest one that is due.
func offer_side(id: String) -> bool:
	_ensure_sides()
	if _side(id).is_empty() or side_state(id) != LOCKED:
		return false
	side_states[id] = OPEN
	_meta(id)["opened"] = _day()
	_note(side_journal(id))
	if int(_side(id).get("days", 0)) > 0:
		_note(side_journal(id, "_DEADLINE"), &"warn")
	_ensure_side_posts(true)
	return true


func take_side(id: String) -> bool:
	if side_state(id) != OPEN:
		return false
	side_states[id] = TAKEN
	return true


## take, speak, feed, a choice id, hunt, or yield. Reach quests finish by walking, not by a button.
func side_act(id: String, action: String, player: Node = null) -> bool:
	if action == "take":
		return take_side(id)
	if side_state(id) != TAKEN:
		return false
	var kind := str(_side(id).get("kind", ""))
	if kind == "speak" and action == "speak":
		return _finish_side(id)
	if kind == "feed" and action == "feed":
		return _feed_side(id, player)
	if kind == "choice" and side_verbs(id).has(action):
		_meta(id)["choice"] = action
		return _finish_side(id)
	if kind == "bear":
		if action == "yield":
			_meta(id)["choice"] = "yield"
			return _finish_side(id)
		if action == "hunt" and side_memory(id) != "hunt":
			_meta(id)["choice"] = "hunt"
			_summon_bear()
			return true
	return false


func _arm_events() -> void:
	if has_node("WorldEvents"):
		return
	var ev: Node = EventsScript.new()
	ev.name = "WorldEvents"
	if world != null and ev.has_method("bind"):
		ev.bind(world)
	add_child(ev)


func _tick_sides() -> void:
	_ensure_sides()
	var today := _day()
	if _side_day < 0:
		_side_day = today
		_offer_one(today)
	elif today > _side_day:
		_side_day = today
		_offer_one(today)
	_tick_reach()
	_tick_bear()
	_expire_sides(today)


func _offer_one(today: int) -> void:
	for row in SIDES:
		var id := str(row["id"])
		if side_state(id) != LOCKED:
			continue
		if int(row["offer_day"]) > today:
			continue
		offer_side(id)
		return


func _tick_reach() -> void:
	var at := _player_point()
	if at == Vector3.INF:
		return
	for row in SIDES:
		if str(row["kind"]) != "reach":
			continue
		var id := str(row["id"])
		if side_state(id) != TAKEN:
			continue
		if _flat(at, _ground(side_place(id))) <= SIDE_REACH:
			_finish_side(id)


func _tick_bear() -> void:
	if side_state(BEAR_SIDE) != TAKEN or side_memory(BEAR_SIDE) != "hunt":
		return
	if bool(_meta(BEAR_SIDE).get("down", false)):
		_finish_side(BEAR_SIDE)
		return
	_summon_bear()
	if _bear != null and is_instance_valid(_bear) and _bear.is_dead():
		_on_bear_died(_bear)


func _expire_sides(today: int) -> void:
	for id in side_ids():
		var st := side_state(id)
		if st != OPEN and st != TAKEN:
			continue
		var due := side_deadline(id)
		if due > 0 and today >= due:
			_fail_side(id)


func _finish_side(id: String) -> bool:
	if side_state(id) != TAKEN:
		return false
	side_states[id] = DONE
	_note(_done_key(id))
	return true


func _fail_side(id: String) -> void:
	if side_state(id) != OPEN and side_state(id) != TAKEN:
		return
	side_states[id] = FAILED
	_meta(id)["choice"] = "lost"
	_note(side_journal(id, "_FAILED"), &"warn")


func _feed_side(id: String, player: Node) -> bool:
	if not side_can_feed(player, id):
		return false
	var who := player if player != null else _player()
	var inv = who.get("inventory")
	var item := StringName(str(_side(id).get("item", "")))
	var need := int(_side(id).get("count", 1))
	if inv == null or not inv.remove_item(item, need):
		return false
	_meta(id)["choice"] = "fed"
	return _finish_side(id)


func _done_key(id: String) -> String:
	var choice := side_memory(id)
	if choice != "" and choice != "hunt" and choice != "fed" and choice != "lost":
		var keyed := side_journal(id, "_" + choice.to_upper())
		if Loc.has_key(keyed):
			return keyed
	return side_journal(id, "_DONE")


func _load_sides(d: Dictionary) -> void:
	_ensure_sides()
	if d.has("side_day"):
		_side_day = int(d["side_day"])
	if d.has("sides"):
		var saved: Dictionary = d["sides"]
		for id in side_ids():
			var st := str(saved.get(id, LOCKED))
			if st == LOCKED or st == OPEN or st == TAKEN or st == DONE or st == FAILED:
				side_states[id] = st
	if d.has("side_meta"):
		side_meta.clear()
		var saved_meta: Dictionary = d["side_meta"]
		for id in side_ids():
			var row: Variant = saved_meta.get(id, {})
			if row is Dictionary:
				side_meta[id] = (row as Dictionary).duplicate()


func _ensure_sides() -> void:
	for id in side_ids():
		if not side_states.has(id):
			side_states[id] = LOCKED


func _ensure_side_posts(dress: bool) -> void:
	if not is_inside_tree():
		return
	for id in side_ids():
		if side_state(id) == OPEN or side_state(id) == TAKEN:
			_place_side(id, dress)


func _place_side(id: String, dress: bool) -> void:
	var node_name := "Side_" + id
	if has_node(node_name):
		return
	var post := SidePost.new()
	post.board = self
	post.qid = id
	post.name = node_name
	add_child(post)
	var at: Vector2 = _side(id).get("at", Vector2.ZERO)
	post.position = _stand_point(_camp() + at)
	if dress:
		var female := int(side_code(id).substr(2)) % 2 == 0
		_dress(post, ASKER_MODEL if female else SURVIVOR_MODEL, false)


func _summon_bear() -> void:
	if bool(_meta(BEAR_SIDE).get("down", false)) or world == null or world.wildlife == null:
		return
	if not world.wildlife.is_inside_tree():
		return
	if _bear != null and is_instance_valid(_bear) and not _bear.is_queued_for_deletion():
		return
	var at := _ground(side_place(BEAR_SIDE) + Vector2(8.0, 0.0))
	var player_at := _player_point()
	if player_at != Vector3.INF and _flat(player_at, at) > BEAST_NEAR:
		return
	var animal := world.wildlife.spawn(&"bear", at, "side_bear")
	if animal == null:
		return
	animal.set_meta(&"side_mark", true)
	if not animal.died.is_connected(_on_bear_died):
		animal.died.connect(_on_bear_died)
	_bear = animal


func _on_bear_died(animal: Animal) -> void:
	if animal == null or side_state(BEAR_SIDE) != TAKEN or side_memory(BEAR_SIDE) != "hunt":
		return
	if not bool(animal.get_meta(&"side_mark", false)) or not animal.is_dead():
		return
	_meta(BEAR_SIDE)["down"] = true
	_finish_side(BEAR_SIDE)


func _side(id: String) -> Dictionary:
	for row in SIDES:
		if str(row["id"]) == id:
			return row
	return {}


func _meta(id: String) -> Dictionary:
	if not side_meta.has(id) or not (side_meta[id] is Dictionary):
		side_meta[id] = {}
	return side_meta[id]


func _day() -> int:
	if world != null and world.day_night != null:
		return world.day_night.day
	return 1


class Post extends StaticBody3D:
	var board
	var role := "asker"
	var shown_id := ""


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
		if role == "survivor":
			return Loc.t("NPC_ERRAND_SURVIVOR")
		return Loc.t("NPC_ERRAND")


	func get_status_text() -> String:
		if board == null:
			return ""
		if role == "survivor":
			return Loc.t(board.title_key("help"))
		var id := _shown_id()
		if id == "":
			return ""
		return Loc.t(board.title_key(id))


	func get_interactions(player: Node) -> Array:
		var opts: Array = []
		if board == null:
			return opts
		if role == "survivor":
			var st := str(board.state_of("help"))
			if st == Missions.OPEN:
				opts.append({"action": &"interact", "text": Loc.t("ACT_ERRAND_TAKE"), "hold": 0.35, "enabled": true})
			elif st == Missions.TAKEN:
				opts.append({"action": &"interact", "text": Loc.t("ACT_ERRAND_HELP"), "hold": 0.45, "enabled": true})
			return opts
		var id := _shown_id()
		if id == "":
			return opts
		if id == "fetch" and str(board.state_of("fetch")) == Missions.TAKEN:
			var have: int = board.need_count(player)
			opts.append({"action": &"interact", "text": Loc.t("ACT_ERRAND_GIVE"), "hold": 0.4,
				"enabled": have >= Missions.NEED_COUNT})
		elif str(board.state_of(id)) == Missions.OPEN:
			opts.append({"action": &"interact", "text": Loc.t("ACT_ERRAND_TAKE"), "hold": 0.35, "enabled": true})
		if board.cycle_ids().size() > 1:
			opts.append({"action": &"alt_interact", "text": Loc.t("ACT_ERRAND_NEXT"), "hold": 0.0, "enabled": true})
		return opts


	func perform_interaction(player: Node, action: StringName) -> void:
		if board == null:
			return
		if action == &"alt_interact":
			_cycle()
			return
		if action != &"interact":
			return
		if role == "survivor":
			var st := str(board.state_of("help"))
			if st == Missions.OPEN:
				board.take("help")
			elif st == Missions.TAKEN:
				board.aid()
			return
		var id := _shown_id()
		if id == "":
			return
		if id == "fetch" and str(board.state_of("fetch")) == Missions.TAKEN:
			board.hand_in(player)
		elif str(board.state_of(id)) == Missions.OPEN:
			board.take(id)


	func _shown_id() -> String:
		if board == null:
			return ""
		var ids: PackedStringArray = board.cycle_ids()
		if ids.is_empty():
			return ""
		if shown_id == "" or not ids.has(shown_id):
			shown_id = ids[0]
		return shown_id


	func _cycle() -> void:
		if board == null:
			return
		var ids: PackedStringArray = board.cycle_ids()
		if ids.size() <= 1:
			return
		# The errand that was showing may already have been taken, so it left the list.
		# Land on what remains instead of skipping past it.
		if shown_id == "" or not ids.has(shown_id):
			shown_id = ids[0]
			return
		var i := ids.find(shown_id)
		shown_id = ids[(i + 1) % ids.size()]


class SidePost extends StaticBody3D:
	var board
	var qid := ""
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
		if board == null:
			return ""
		return Loc.t("NPC_%s" % board.side_code(qid))


	func get_status_text() -> String:
		if board == null:
			return ""
		return str(board.side_status(qid))


	func get_interactions(player: Node) -> Array:
		var opts: Array = []
		var verbs := _verbs()
		if verbs.is_empty() or board == null:
			return opts
		var verb := _verb()
		var enabled := true
		if verb == "feed":
			enabled = board.side_can_feed(player, qid)
		opts.append({"action": &"interact", "text": Loc.t(_verb_key(verb)), "hold": 0.4, "enabled": enabled})
		if verbs.size() > 1:
			opts.append({"action": &"alt_interact", "text": Loc.t("ACT_SIDE_NEXT"), "hold": 0.0, "enabled": true})
		return opts


	func perform_interaction(player: Node, action: StringName) -> void:
		if board == null:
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
			board.side_act(qid, verb, player)


	func _verbs() -> PackedStringArray:
		var out: PackedStringArray = []
		if board == null:
			return out
		var st := str(board.side_state(qid))
		if st == Missions.OPEN:
			out.append("take")
			return out
		if st != Missions.TAKEN:
			return out
		if str(board._side(qid).get("kind", "")) == "reach":
			return out
		if str(board._side(qid).get("kind", "")) == "bear" and str(board.side_memory(qid)) == "hunt":
			return out
		for key in board.side_verbs(qid).keys():
			out.append(str(key))
		return out


	func _verb() -> String:
		var verbs := _verbs()
		if verbs.is_empty():
			return ""
		if shown < 0 or shown >= verbs.size():
			shown = 0
		return verbs[shown]


	func _verb_key(verb: String) -> String:
		if verb == "take":
			return "ACT_SIDE_TAKE"
		var verbs: Dictionary = board.side_verbs(qid)
		return str(verbs.get(verb, "ACT_SIDE_TAKE"))
