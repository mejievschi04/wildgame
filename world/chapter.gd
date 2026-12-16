class_name Chapter
extends Node
## A new game plays every data/chapter_*.json in numeric order.
## Chapter I stays the opening: MQ01 wounds and water, MQ02 the first tool,
## MQ03 fire, MQ04 food, MQ05 shelter and a night kept by fire, hiding or leaving,
## MQ06 the tracks of his people. Later files use the same quest schema and append.
##
## This is the objective list, not a second story. The valley beats stay on Campaign.
## The open errands stay on Missions. Crafting, drinking, building, warmth and the
## journal are the systems already in the game; this node only listens and writes
## the journal. A finished objective stays finished, and a reload does not lay the
## tracks again or hand anything out twice.


const Layout := preload("res://world/world_layout.gd")
const DATA_DIR := "res://data"
const FIRST_TOOL := &"stone_axe"
const KIN := &"kin"
const LEAVE_M := 64.0
const WAKE_HEALTH := 78.0
const WAKE_THIRST := 32.0
const WAKE_HUNGER := 72.0
const WAKE_TEMP := 35.8
const BLEED_SECONDS := 75.0
const SHELTER_IDS: Array[StringName] = [&"canopy", &"hut", &"house", &"longhouse", &"lookout"]
## Chapter I kinds have no colon and are not system:target. A later bare word uses
## the objective id as its target: kind "site" on id "site" is the step aimed at site.
const PLAIN_KINDS: PackedStringArray = [
	"wounds", "water", "gather", "tool", "fire", "warm", "food", "prepare", "shelter", "night", "tracks",
]
const NIGHT_JOURNAL := {
	"fire": "JOURNAL_MQ05_FIRE",
	"hide": "JOURNAL_MQ05_HIDE",
	"leave": "JOURNAL_MQ05_LEAVE",
}

static var _data: Dictionary = {}

var world: ForestWorld
var dormant := true
var active := ""
var wake := Vector3.INF
var night_way := ""
var flags: Dictionary = {}
var closed: Dictionary = {}
var track_points: Array[Vector3] = []
var tracks_laid := false
var _listening := false
var _prev_hours := -1.0
var _saw_night := false
var _by_fire := false
var _hidden := false
var _left := false
var steps := ChapterSteps.new(self)


static func quest_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for row: Variant in data().get("quests", []):
		out.append(str((row as Dictionary).get("id", "")))
	return out


## res:// paths of the chapter files a new game actually parsed, in play order.
static func loaded_files() -> PackedStringArray:
	var out: PackedStringArray = []
	for row: Variant in data().get("chapters", []):
		out.append(str((row as Dictionary).get("file", "")))
	return out


static func data() -> Dictionary:
	if _data.is_empty():
		_data = _load_chapters()
	return _data


static func _load_chapters() -> Dictionary:
	var chapters: Array = []
	var quests: Array = []
	var seen := {}
	for path: String in _chapter_files():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary:
			continue
		var doc: Dictionary = parsed
		var rows: Array = []
		for row: Variant in doc.get("quests", []):
			if not row is Dictionary:
				continue
			var quest: Dictionary = row
			var id := str(quest.get("id", ""))
			if id == "" or bool(seen.get(id, false)):
				continue
			seen[id] = true
			rows.append(quest)
			quests.append(quest)
		chapters.append({
			"file": path,
			"chapter": int(doc.get("chapter", _file_index(path.get_file()))),
			"title_key": str(doc.get("title_key", "")),
			"quests": rows,
		})
	return {"chapters": chapters, "quests": quests}


## chapter_1.json, chapter_2.json, … sorted by the number in the name.
static func _chapter_files() -> PackedStringArray:
	var names: Array[String] = []
	for file_name: String in DirAccess.get_files_at(DATA_DIR):
		if _is_chapter_file(file_name):
			names.append(file_name)
	names.sort_custom(func(a: String, b: String) -> bool:
		var na := Chapter._file_index(a)
		var nb := Chapter._file_index(b)
		if na == nb:
			return a < b
		return na < nb
	)
	var out: PackedStringArray = []
	for file_name: String in names:
		out.append("%s/%s" % [DATA_DIR, file_name])
	if out.is_empty():
		out.append("%s/chapter_1.json" % DATA_DIR)
	return out


static func _is_chapter_file(file_name: String) -> bool:
	return file_name.begins_with("chapter_") and file_name.ends_with(".json") and _file_index(file_name) > 0


static func _file_index(file_name: String) -> int:
	var stem := file_name.trim_suffix(".json").trim_prefix("chapter_")
	if not stem.is_valid_int():
		return 0
	return int(stem)


func _ready() -> void:
	_listen()


func _exit_tree() -> void:
	_unlisten()


func _process(delta: float) -> void:
	if dormant or world == null:
		return
	tick()
	steps.tick(delta)


func bind(w: ForestWorld) -> void:
	world = w


## A new game. Old saves do not come through here, so a reload cannot wound him twice.
func begin(player: Node) -> void:
	if not dormant or player == null:
		return
	dormant = false
	_wound(player)
	_place(player)
	_prev_hours = _hours()
	active = quest_ids()[0] if not quest_ids().is_empty() else ""
	_open(active)
	_ensure_tracks()


func finished() -> bool:
	return not dormant and active == ""


func active_id() -> String:
	return "" if dormant else active


func hud_line() -> String:
	if dormant or active == "" or _campaign_counts():
		return ""
	var quest := _quest(active)
	if quest.is_empty():
		return ""
	var step := ""
	for obj: Variant in quest.get("objectives", []):
		var row: Dictionary = obj
		if not _flag(active, str(row.get("id", ""))):
			step = _objective_text(row)
			break
	var title := Loc.t(str(quest.get("title_key", "")))
	if step == "":
		return title
	return "%s. %s" % [title, step]


## Where the open step is, for the map; Vector2.INF when the step has no fixed place (craft, gather, follow tracks).
func objective_spot() -> Vector2:
	if dormant or active == "" or _campaign_counts():
		return Vector2.INF
	for row: Variant in _quest(active).get("objectives", []):
		var obj: Dictionary = row
		if _flag(active, str(obj.get("id", ""))):
			continue
		var kind := str(obj.get("kind", ""))
		var target := kind.get_slice(":", 1) if ":" in kind else ""
		match kind.get_slice(":", 0):
			"camp":
				var site := _camp_site(target)
				return Vector2.INF if is_nan(site.x) else site
			"cave":
				for cave: UndergroundCave in world.cave_system.caves if world.cave_system else []:
					if String(cave.def.id) == target and not cave.openings.is_empty():
						return Vector2(cave.openings[0].x, cave.openings[0].z)
		return Vector2.INF  # only the step he is on
	return Vector2.INF


## The valley has a step running against the clock: the hud belongs to it until it is settled.
func _campaign_counts() -> bool:
	var c: Node = world.get("campaign") if world != null else null
	if c == null:
		return false
	var stage: Variant = c.get("stage")
	if stage is int and int(stage) in [1, 2]:
		return true
	for post: StringName in [&"ford", &"ash", &"depot"]:
		if str(c.get(post)) == "held":
			return true
	return str(c.get("price")) == "wait"


func wants_examine(player: Node) -> bool:
	return not dormant and player != null and _open_objective(active, "wounds") != ""


func examine(_player: Node) -> void:
	var current := active
	_mark_kind(current, "wounds")
	_mark_kind("mq01", "wounds")


func note_water() -> void:
	var current := active
	_mark_kind(current, "water")
	_mark_kind("mq01", "water")


func note_crafted(recipe_id: StringName) -> void:
	var recipe := ItemDB.get_recipe(recipe_id)
	if recipe == null:
		return
	var current := active
	steps.on_crafted(recipe)
	_mark_kind(current, "craft:%s" % recipe_id)
	if _bare_tool(recipe):
		_mark_kind(current, "gather")
		_mark_kind(current, "tool")
		_mark_kind("mq02", "gather")
		_mark_kind("mq02", "tool")
	elif recipe.group == &"food":
		_mark_kind(current, "food")
		_mark_kind(current, "prepare")
		_mark_kind("mq04", "food")
		_mark_kind("mq04", "prepare")


func note_item(item_id: StringName) -> void:
	steps.on_item(item_id)
	var item := ItemDB.get_item(item_id)
	var current := active
	if item != null and item.category == &"food":
		_mark_kind(current, "food")
		_mark_kind("mq04", "food")
	if item_id == FIRST_TOOL or item_id == &"club":
		_mark_kind(current, "gather")
		_mark_kind(current, "tool")
		_mark_kind("mq02", "gather")
		_mark_kind("mq02", "tool")


func note_fire() -> void:
	var current := active
	_mark_kind(current, "fire")
	_mark_kind("mq03", "fire")


func note_warm() -> void:
	var current := active
	_mark_kind(current, "warm")
	_mark_kind("mq03", "warm")


func note_shelter() -> void:
	var current := active
	_mark_kind(current, "shelter")
	_mark_kind("mq05", "shelter")


func note_tracks() -> void:
	var current := active
	_mark_kind(current, "tracks")
	_mark_kind("mq06", "tracks")


## One reading of the night. A wolf kill is never asked for.
## is_night, then a later morning, closes it if he is alive and kept the fire,
## hid, or left the bank. Dying clears the attempt.
func observe_night(is_night: bool, alive: bool, by_fire: bool, hidden: bool, left: bool, hours: float) -> void:
	var night_id := _night_quest()
	if dormant or night_id == "":
		_prev_hours = hours
		return
	var jumped := false
	var crossed := false
	if _prev_hours < 0.0:
		_prev_hours = hours
	else:
		jumped = hours > _prev_hours + 0.25
		crossed = _mornings(hours) > _mornings(_prev_hours)
	if is_night:
		if alive:
			_saw_night = true
			_by_fire = _by_fire or by_fire
			_hidden = _hidden or hidden
			_left = _left or left
		else:
			_clear_night()
	elif (_saw_night or (jumped and crossed)) and alive:
		var fire := _by_fire or by_fire
		var hide := _hidden or hidden
		var gone := _left or left
		_clear_night()
		if fire or hide or gone:
			if hide:
				night_way = "hide"
			elif fire:
				night_way = "fire"
			else:
				night_way = "leave"
			_mark_kind(night_id, "night")
	elif not is_night:
		_clear_night()
	_prev_hours = hours


func tick() -> void:
	if dormant or world == null:
		return
	var player := world.player
	_ensure_tracks()
	if player != null:
		_catch_up(player)
		_read_tracks(player)
		var clock := world.day_night
		if clock != null:
			var alive: bool = not bool(player.get("dead")) and not bool(player.stats.dead)
			observe_night(clock.is_night(), alive, _fire_now(player), _hidden_now(player), _left_now(player), _hours())
		_scan_places(player)
	_scan_shelter()


func save_state() -> Dictionary:
	var pts: Array = []
	for p: Vector3 in track_points:
		pts.append([p.x, p.y, p.z])
	var at: Array = []
	if wake != Vector3.INF:
		at = [wake.x, wake.y, wake.z]
	return {
		"dormant": dormant, "active": active, "flags": flags.duplicate(), "closed": closed.duplicate(),
		"wake": at, "tracks": pts, "tracks_laid": tracks_laid, "night_way": night_way,
		"prev_hours": _prev_hours, "saw_night": _saw_night,
		"by_fire": _by_fire, "hidden": _hidden, "left": _left, "deeds": steps.deeds.duplicate(true),
	}


func load_state(d: Dictionary) -> void:
	if d.is_empty():
		dormant = true
		active = ""
		return
	dormant = bool(d.get("dormant", true))
	active = str(d.get("active", ""))
	flags = (d.get("flags", {}) as Dictionary).duplicate()
	closed = (d.get("closed", {}) as Dictionary).duplicate()
	night_way = str(d.get("night_way", ""))
	_prev_hours = float(d.get("prev_hours", -1.0))
	_saw_night = bool(d.get("saw_night", false))
	_by_fire = bool(d.get("by_fire", false))
	_hidden = bool(d.get("hidden", false))
	_left = bool(d.get("left", false))
	tracks_laid = bool(d.get("tracks_laid", false))
	steps.deeds = (d.get("deeds", {}) as Dictionary).duplicate(true)
	track_points.clear()
	for row: Variant in d.get("tracks", []):
		var p: Array = row
		if p.size() == 3:
			track_points.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	var at: Array = d.get("wake", [])
	wake = Vector3(float(at[0]), float(at[1]), float(at[2])) if at.size() == 3 else Vector3.INF
	if not dormant and active != "":
		_open(active)
		_advance()


func _listen() -> void:
	if _listening:
		return
	_listening = true
	if not Events.drank.is_connected(note_water):
		Events.drank.connect(note_water)
	if not Events.crafted.is_connected(note_crafted):
		Events.crafted.connect(note_crafted)
	if not Events.item_gained.is_connected(_on_item):
		Events.item_gained.connect(_on_item)
	if not Events.player_died.is_connected(steps.on_player_died):
		Events.player_died.connect(steps.on_player_died)


func _unlisten() -> void:
	if not _listening:
		return
	_listening = false
	if Events.drank.is_connected(note_water):
		Events.drank.disconnect(note_water)
	if Events.crafted.is_connected(note_crafted):
		Events.crafted.disconnect(note_crafted)
	if Events.item_gained.is_connected(_on_item):
		Events.item_gained.disconnect(_on_item)
	if Events.player_died.is_connected(steps.on_player_died):
		Events.player_died.disconnect(steps.on_player_died)


func _on_item(item_id: StringName, _count: int) -> void:
	note_item(item_id)


func _wound(player: Node) -> void:
	var stats: SurvivalStats = player.stats
	stats.health = WAKE_HEALTH
	stats.thirst = WAKE_THIRST
	stats.hunger = WAKE_HUNGER
	stats.body_temp = WAKE_TEMP
	stats.add_condition(&"bleeding", BLEED_SECONDS)


func _place(player: Node) -> void:
	if world == null:
		return
	var flat := _wake_flat()
	var at := world.ground_point(flat.x, flat.y)
	wake = at
	player.global_position = at
	var river := _nearest_river()
	var rx := Layout.river_x(river, flat.y)
	var dir := Vector2(rx - flat.x, 0.0)
	if dir.length() > 0.1 and player is Node3D:
		(player as Node3D).rotation.y = FirstNightTracks.yaw_of(dir / dir.length())
	if "respawn_point" in player:
		player.respawn_point = at


## Camp side of the river he is facing, close enough to drink, still on dry ground.
func _wake_flat() -> Vector2:
	var camp := ForestWorld.SPAWN
	var river := _nearest_river()
	var z := camp.y
	var rx := Layout.river_x(river, z)
	var toward := signf(rx - camp.x)
	if toward == 0.0:
		toward = 1.0
	var x := rx - toward * 7.0
	for _i in 18:
		if _standable(x, z):
			return Vector2(x, z)
		x -= toward * 2.0
	return Vector2(x, z)


func _standable(x: float, z: float) -> bool:
	if world.water_distance(x, z) < 3.5:
		return false
	if world.height_at(x, z) < 0.45:
		return false
	if world.normal_at(x, z).y < 0.7:
		return false
	return not world.in_cave_cut(x, z, 4.0)


func _nearest_river() -> Dictionary:
	var best: Dictionary = Layout.data.rivers[0]
	var best_d := INF
	for river: Dictionary in Layout.data.rivers:
		var d := absf(Layout.river_x(river, ForestWorld.SPAWN.y) - ForestWorld.SPAWN.x)
		if d < best_d:
			best = river
			best_d = d
	return best


func _catch_up(player: Node) -> void:
	if not _flag("mq01", "water") and world.journal.has("JOURNAL_WATER"):
		note_water()
	var current := active
	var inv: Inventory = player.inventory
	if inv == null:
		return
	if _carrying_tool(inv):
		_mark_kind(current, "gather")
		_mark_kind(current, "tool")
		_mark_kind("mq02", "gather")
		_mark_kind("mq02", "tool")
	elif _has_axe_materials(inv):
		_mark_kind(current, "gather")
		_mark_kind("mq02", "gather")
	_catch_up_food(inv, current)


func _catch_up_food(inv: Inventory, current: String) -> void:
	var prepared: Dictionary = {}
	for recipe: RecipeData in ItemDB.all_recipes():
		if recipe.group == &"food":
			prepared[recipe.result] = true
	for id: StringName in ItemDB.items.keys():
		var item: ItemData = ItemDB.items[id]
		if item.category != &"food":
			continue
		var have := inv.count_of(id) > 0 or (inv.hand != null and inv.hand.id == id)
		if not have:
			continue
		_mark_kind(current, "food")
		_mark_kind("mq04", "food")
		if prepared.has(id):
			_mark_kind(current, "prepare")
			_mark_kind("mq04", "prepare")


func _carrying_tool(inv: Inventory) -> bool:
	for id: StringName in [FIRST_TOOL, &"club"]:
		if inv.count_of(id) > 0 or (inv.hand != null and inv.hand.id == id):
			return true
	return false


func _has_axe_materials(inv: Inventory) -> bool:
	var recipe := ItemDB.get_recipe(FIRST_TOOL)
	if recipe == null:
		return false
	for id: StringName in recipe.ingredients.keys():
		var have := inv.count_of(id)
		if inv.hand != null and inv.hand.id == id:
			have += inv.hand.count
		if have < int(recipe.ingredients[id]):
			return false
	return true


func _bare_tool(recipe: RecipeData) -> bool:
	if recipe.station != &"" or recipe.required_tag != &"":
		return false
	return recipe.group == &"tools" or recipe.group == &"weapons"


func _fire_now(player: Node) -> bool:
	if world == null or not world.is_inside_tree():
		return false
	var at: Vector3 = (player as Node3D).global_position
	var current := active
	var warm := false
	for node: Node in world.get_tree().get_nodes_in_group("campfire"):
		var fire := node as Campfire
		if fire == null or fire.eternal or not fire.is_lit():
			continue
		if not ForestWorld.is_player_structure(str(fire.structure_id)):
			continue
		_mark_kind(current, "fire")
		_mark_kind("mq03", "fire")
		if fire.warmth_at(at) >= 1.0:
			_mark_kind(current, "warm")
			_mark_kind("mq03", "warm")
			warm = true
	return warm


func _hidden_now(player: Node) -> bool:
	if bool(player.get("_crouching")):
		return true
	if world == null or not world.is_inside_tree():
		return false
	var at: Vector3 = (player as Node3D).global_position
	if world.has_roof_at(at) or world.is_indoors(at) or world.get_shelter_at(at) > 0.0:
		return true
	return false


func _left_now(player: Node) -> bool:
	if wake == Vector3.INF or not player is Node3D:
		return false
	var at: Vector3 = (player as Node3D).global_position
	return Vector2(at.x - wake.x, at.z - wake.z).length() >= LEAVE_M


func _scan_shelter() -> void:
	if world == null or not world.is_inside_tree():
		return
	var current := active
	var want_current := current != "mq05" and _open_objective(current, "shelter") != ""
	var want_chapter := _open_objective("mq05", "shelter") != ""
	if not want_current and not want_chapter:
		return
	for node: Node in world.get_tree().get_nodes_in_group("building"):
		var piece := node as BuildingPiece
		if piece == null or not piece.built:
			continue
		if not ForestWorld.is_player_structure(piece.structure_id):
			continue
		if piece.piece_id in SHELTER_IDS:
			if want_current:
				_mark_kind(current, "shelter")
			if want_chapter:
				_mark_kind("mq05", "shelter")
			return


func _read_tracks(player: Node) -> void:
	var hit: Variant = player.get("look_track")
	if not hit is Dictionary:
		return
	var species := str((hit as Dictionary).get("species", ""))
	if species == "":
		return
	var current := active
	if species == String(KIN):
		_mark_kind(current, "tracks")
		_mark_kind("mq06", "tracks")
	_mark_system(current, "tracks", species)


## camp:aruun, cave:three_fires, craft:meat_dried, npc:NPC_WOUNDED, and the same
## system:target shape on later quests. Only the quest he is on hears them.
func _scan_places(player: Node) -> void:
	if not player is Node3D:
		return
	var current := active
	var at: Vector3 = (player as Node3D).global_position
	_scan_camp(current, at)
	_scan_cave(current, at)
	_scan_npc(current, player, at)
	_scan_craft_held(current, player)


func _scan_camp(quest_id: String, at: Vector3) -> void:
	var id := _open_arg(quest_id, "camp")
	if id == "":
		return
	var site := _camp_site(id)
	if is_nan(site.x):
		return
	if Vector2(at.x, at.z).distance_to(site) <= 80.0:
		_mark_system(quest_id, "camp", id)


func _scan_cave(quest_id: String, at: Vector3) -> void:
	var id := _open_arg(quest_id, "cave")
	if id == "":
		return
	var inside := world.cave_at(at) if world != null else null
	if inside != null and String(inside.def.id) == id:
		_mark_system(quest_id, "cave", id)
		return
	var flat := Vector2(at.x, at.z)
	for mouth: Variant in _cave_mouths(id):
		if flat.distance_to(mouth as Vector2) <= 40.0:
			_mark_system(quest_id, "cave", id)
			return


func _scan_npc(quest_id: String, player: Node, at: Vector3) -> void:
	var key := _open_arg(quest_id, "npc")
	if key == "" or player.get_tree() == null:
		return
	var scene := player.get_tree()
	for group_name: String in ["interactable", "npc"]:
		for node: Node in scene.get_nodes_in_group(group_name):
			if _person_key(node) != key or not node is Node3D:
				continue
			var p: Vector3 = (node as Node3D).global_position
			if Vector2(p.x - at.x, p.z - at.z).length() <= 6.0:
				_mark_system(quest_id, "npc", key)
				return


func _scan_craft_held(quest_id: String, player: Node) -> void:
	var recipe_id := _open_arg(quest_id, "craft")
	if recipe_id == "":
		return
	var recipe := ItemDB.get_recipe(StringName(recipe_id))
	if recipe == null:
		return
	var inv: Inventory = player.inventory
	if inv == null:
		return
	var held := inv.count_of(recipe.result) > 0 or (inv.hand != null and inv.hand.id == recipe.result)
	if held:
		_mark_system(quest_id, "craft", recipe_id)


static func _camp_site(id: String) -> Vector2:
	if Camps.RUINS.has(id):
		return Camps.site(Camps.RUINS[id])
	if Camps.REGIONAL_BASES.has(id):
		return Camps.site(Camps.REGIONAL_BASES[id])
	var raw: Variant = Layout.data.get(id, null)
	if raw is Array and (raw as Array).size() >= 2:
		return Layout.point(id)
	return Vector2(NAN, NAN)


static var _mouths: Dictionary = {}


static func _cave_mouths(id: String) -> Array:
	if _mouths.has(id):
		return _mouths[id]
	var found: Array[Vector2] = []
	var path := "res://data/caves/%s.json" % id
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			for el: Variant in (parsed as Dictionary).get("elements", []):
				if not el is Dictionary:
					continue
				if str((el as Dictionary).get("zone", "")) != "entrance":
					continue
				var points: Array = (el as Dictionary).get("points", [])
				if points.is_empty() or not points[0] is Array:
					continue
				var p: Array = points[0]
				if p.size() >= 3:
					found.append(Vector2(float(p[0]), float(p[2])))
	for row: Variant in Layout.data.get("caves", []):
		if not row is Dictionary or str((row as Dictionary).get("id", "")) != id:
			continue
		var at: Array = (row as Dictionary).get("at", [])
		if at.size() >= 2:
			found.append(Vector2(float(at[0]), float(at[1])))
	_mouths[id] = found
	return found


func _person_key(node: Node) -> String:
	var named: Variant = node.get("name_key")
	if named != null and str(named) != "":
		return str(named)
	if node.has_meta("name_key"):
		return str(node.get_meta("name_key"))
	var faction: Variant = node.get("faction")
	if faction != null and str(faction) != "":
		return "NPC_%s" % str(faction).to_upper()
	return ""


func _ensure_tracks() -> void:
	if world == null or world.tracks == null or wake == Vector3.INF:
		return
	if not world.tracks.is_inside_tree():
		return
	if tracks_laid and _tracks_present():
		return
	var inland := _inland_dir()
	if inland.length() < 0.5:
		return
	var pts: Array[Vector3] = []
	for i in 8:
		var along := 8.0 + 4.0 * float(i)
		var x := wake.x + inland.x * along
		var z := wake.z + inland.y * along
		var p := world.ground_point(x, z)
		pts.append(p)
		world.tracks.add(KIN, "foot", p, FirstNightTracks.yaw_of(inland))
	track_points = pts
	tracks_laid = true


func _tracks_present() -> bool:
	if track_points.is_empty() or world == null or world.tracks == null:
		return false
	return world.tracks.nearest(track_points[0], 1.2).get("species") == KIN


func _inland_dir() -> Vector2:
	var camp := ForestWorld.SPAWN
	var dir := Vector2(camp.x - wake.x, camp.y - wake.z)
	if dir.length() < 1.0:
		var rx := Layout.river_x(_nearest_river(), wake.z)
		dir = Vector2(wake.x - rx, 0.0)
	if dir.length() < 0.1:
		return Vector2.ZERO
	return dir / dir.length()


func _objective_text(row: Dictionary) -> String:
	if str(row.get("kind", "")) == "gather":
		return _gather_text()
	return Loc.t(str(row.get("text_key", "")))


func _gather_text() -> String:
	var recipe := ItemDB.get_recipe(FIRST_TOOL)
	if recipe == null:
		return Loc.t("MQ_GATHER", {"list": ""})
	var parts: PackedStringArray = []
	for id: StringName in recipe.ingredients.keys():
		var item := ItemDB.get_item(id)
		var name := item.display_name() if item != null else String(id)
		parts.append("%s %d" % [name, int(recipe.ingredients[id])])
	return Loc.t("MQ_GATHER", {"list": ", ".join(parts)})


func _mark(quest: String, obj: String) -> void:
	if dormant or quest == "" or obj == "":
		return
	var key := "%s.%s" % [quest, obj]
	if flags.get(key, false):
		return
	flags[key] = true
	_advance()


## The open objective of this kind on that quest, or "" when it is already done.
func _open_objective(quest_id: String, kind: String) -> String:
	if quest_id == "":
		return ""
	for row: Variant in _quest(quest_id).get("objectives", []):
		var obj: Dictionary = row
		var id := str(obj.get("id", ""))
		if str(obj.get("kind", "")) == kind and id != "" and not _flag(quest_id, id):
			return id
	return ""


func _mark_kind(quest_id: String, kind: String) -> void:
	_mark(quest_id, _open_objective(quest_id, kind))


## "craft:torch" is that recipe. A bare "craft" on objective id "craft" is the same
## system aimed at that id, so the id is the target when the kind has no colon.
func _mark_system(quest_id: String, system: String, target: String) -> void:
	_mark_kind(quest_id, "%s:%s" % [system, target])
	if quest_id == "" or target == "" or _plain_kind(system):
		return
	for row: Variant in _quest(quest_id).get("objectives", []):
		var obj: Dictionary = row
		var id := str(obj.get("id", ""))
		var kind := str(obj.get("kind", ""))
		if id == "" or kind.contains(":") or kind != system or _flag(quest_id, id):
			continue
		if id == target or id == system:
			_mark(quest_id, id)
			return


## A bare step hears its objective id. Colon steps keep their own signals.
func note_step(target: String) -> void:
	if dormant or active == "" or target == "":
		return
	for row: Variant in _quest(active).get("objectives", []):
		var obj: Dictionary = row
		var id := str(obj.get("id", ""))
		var kind := str(obj.get("kind", ""))
		if id == "" or id != target or kind.contains(":") or _plain_kind(kind) or _flag(active, id):
			continue
		_mark(active, id)
		return


static func _plain_kind(kind: String) -> bool:
	return PLAIN_KINDS.has(kind)


## The target of the first open step for this system. "head:target" uses the suffix.
## A bare kind uses the objective id.
func _open_arg(quest_id: String, head: String) -> String:
	var prefix := head + ":"
	if quest_id == "":
		return ""
	for row: Variant in _quest(quest_id).get("objectives", []):
		var obj: Dictionary = row
		var id := str(obj.get("id", ""))
		var kind := str(obj.get("kind", ""))
		if id == "" or _flag(quest_id, id):
			continue
		if kind.begins_with(prefix):
			return kind.substr(prefix.length())
		if kind == head:
			return id
	return ""


## Night still counts for MQ05 before it is the open quest. A later night objective
## is kept only while that quest is the one he is on.
func _night_quest() -> String:
	if _open_objective(active, "night") != "":
		return active
	if _open_objective("mq05", "night") != "":
		return "mq05"
	return ""


func _flag(quest: String, obj: String) -> bool:
	return bool(flags.get("%s.%s" % [quest, obj], false))


func _advance() -> void:
	var guard := 0
	var limit := quest_ids().size() + 1
	while active != "" and _complete(active) and guard < limit:
		guard += 1
		var id := active
		_close(id)
		active = _next(id)
		if active != "":
			_open(active)


func _complete(id: String) -> bool:
	var quest := _quest(id)
	if quest.is_empty():
		return false
	for obj: Variant in quest.get("objectives", []):
		if not _flag(id, str((obj as Dictionary).get("id", ""))):
			return false
	return true


func _open(id: String) -> void:
	if id == "" or world == null:
		return
	var quest := _quest(id)
	var key := str(quest.get("journal", ""))
	if key != "":
		world.add_journal(key)


func _close(id: String) -> void:
	if closed.get(id, false) or world == null:
		return
	closed[id] = true
	var key := ""
	if id == "mq05":
		key = str(NIGHT_JOURNAL.get(night_way, "JOURNAL_MQ05_HIDE"))
	else:
		key = str(_quest(id).get("done_journal", ""))
	if key != "":
		world.add_journal(key)


func _next(id: String) -> String:
	var ids := quest_ids()
	var i := ids.find(id)
	if i < 0 or i + 1 >= ids.size():
		return ""
	return ids[i + 1]


func _quest(id: String) -> Dictionary:
	for row: Variant in data().get("quests", []):
		var quest: Dictionary = row
		if str(quest.get("id", "")) == id:
			return quest
	return {}


func _clear_night() -> void:
	_saw_night = false
	_by_fire = false
	_hidden = false
	_left = false


func _hours() -> float:
	if world == null or world.day_night == null:
		return 0.0
	var clock := world.day_night
	return float(clock.day - 1) * 24.0 + clock.time_hours


static func _mornings(hours: float) -> int:
	return int(floor((hours - 5.5) / 24.0))
