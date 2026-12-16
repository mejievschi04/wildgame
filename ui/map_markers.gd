class_name MapMarkers
extends RefCounted
## What stands on the world map, read from the systems that own it. No marker is stored here: collect() asks the
## world each time, and a place the player has not walked to (MapData fog) is left out.
##
## A marker is a Dictionary:
##   id, kind (a MapIcons sign), at (world x, z), name, desc
##   icon      the MapIcons sign, when the family has several (landmarks)
##   color     the plate's dye, when it is not the family's own
##   min_zoom  drawn from this zoom on (0 = always)
##   label     zoom from which the name is written beside it (0 = always)
##   area      radius in metres of a place to search: `at` is then the middle of the circle, not the spot
##
## New systems join without touching the map: put a node in the group "map_marker" with
## `get_map_marker() -> Dictionary` (same keys; {} for "nothing now"). `hidden: true` shows it on unwalked land.

const GROUP := &"map_marker"
const SHELTER_JOIN := 30.0   # pieces of one camp share a marker
const SEARCH_RADIUS := 130.0
const DWELLINGS: Array[StringName] = [&"hut", &"house", &"longhouse", &"canopy", &"lookout"]
const CLAN_COLOR := {"north": Color("2f5278"), "kharum": Color("7d3b2c"), "varkai": Color("9a3a1c")}
const PASSES := {"north_pass": "MAP_NORTH_PASS", "south_pass": "MAP_SOUTH_PASS", "arun_gate": "MAP_ARUN_GATE",
	"sunken_pass": "MAP_SUNKEN_PASS"}
const LANDMARK_KEYS := {&"mammoth": "MAP_MAMMOTH", &"totem": "MAP_TOTEM", &"stones": "MAP_STONES",
	&"old_camp": "MAP_OLD_CAMP", &"embers": "MAP_EMBERS"}


## Least important first: later markers are drawn over earlier ones and win the click.
static func collect(player: Player) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var w := player.world
	_landmarks(w, out)
	_resources(w, out)
	_falls(w, out)
	_hunting(w, out)
	_passes(w, out)
	_caves(w, out)
	_shelters(w, out)
	_fires(w, out)
	_settlements(w, out)
	_guests(w, out)
	_objectives(w, out)
	return out


static func walked(w: ForestWorld, at: Vector2) -> bool:
	return MapData.explored(w.map_fog, at.x, at.y)


static func _add(out: Array[Dictionary], id: String, kind: String, at: Vector2, name: String, desc: String,
		extra: Dictionary = {}) -> void:
	var m := {"id": id, "kind": kind, "at": at, "name": name, "desc": desc, "min_zoom": 0.0, "label": 3.4, "area": 0.0,
		"color": Color.TRANSPARENT}
	m.merge(extra, true)
	if not m.has("icon"):
		m.icon = kind
	out.append(m)


static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


# ---------------------------------------------------------------- places

static func _settlements(w: ForestWorld, out: Array[Dictionary]) -> void:
	for id: String in Camps.REGIONAL_BASES:
		var at := Camps.site(Camps.REGIONAL_BASES[id])
		if not walked(w, at) and not (w.factions and w.factions.known.has(StringName(id))):
			continue
		var key := "JOURNAL_%s" % id.to_upper()
		var desc := Loc.t(key)
		if w.factions:
			desc += "\n" + Loc.t("MAP_STANCE", {"stance": Loc.t("STANCE_%s" % String(w.factions.stance(StringName(id))).to_upper())})
		_add(out, id, "clan", at, Loc.t(key + "_TITLE"), desc, {"color": CLAN_COLOR.get(id, Color.TRANSPARENT), "label": 0.0})
	for id: String in Camps.RUINS:
		var at := Camps.site(Camps.RUINS[id])
		if walked(w, at):
			_add(out, id, "ruin", at, Loc.t("REGION_%s" % id.to_upper()), Loc.t("MAP_RUIN_DESC"), {"label": 0.0})


static func _caves(w: ForestWorld, out: Array[Dictionary]) -> void:
	if w.cave_system == null:
		return
	for cave: UndergroundCave in w.cave_system.caves:
		var found := w.cave_system.is_discovered(String(cave.def.id))
		var first := true
		for i in cave.openings.size():
			var at := _flat(cave.openings[i])
			if not walked(w, at):
				continue
			var name := Loc.t(cave.def.name_key) if found else Loc.t("MAP_CAVE_UNKNOWN")
			var desc := Loc.t(cave.def.journal_key) if found and cave.def.journal_key != "" else Loc.t("MAP_CAVE_UNKNOWN_DESC")
			_add(out, "%s_%d" % [cave.def.id, i], "cave", at, name, desc,
				{"label": 1.6, "min_zoom": 0.0 if first else 2.0})
			first = false


static func _passes(w: ForestWorld, out: Array[Dictionary]) -> void:
	for id: String in PASSES:
		var raw: Variant = ForestWorld.Layout.data.places.get(id)
		if not raw is Array:
			continue
		var at := Vector2(float(raw[0]), float(raw[1]))
		if walked(w, at):
			_add(out, id, "pass", at, Loc.t(PASSES[id]), Loc.t(PASSES[id] + "_DESC"), {"label": 1.6})


static func _falls(w: ForestWorld, out: Array[Dictionary]) -> void:
	for falls: Waterfall in w.waterfalls + [w.crossing_falls]:
		if falls and walked(w, _flat(falls.lip)):
			_add(out, "falls_%d" % falls.get_index(), "falls", _flat(falls.lip), Loc.t("MAP_FALLS"), Loc.t("MAP_FALLS_DESC"), {"min_zoom": 1.5})


static func _landmarks(w: ForestWorld, out: Array[Dictionary]) -> void:
	var rows: Array = w.landmarks.placed.duplicate() if w.landmarks else []
	rows.append([&"old_camp", Vector3(ForestWorld.OLD_CAMP.x, 0.0, ForestWorld.OLD_CAMP.y)])
	for i in rows.size():
		var at := _flat(rows[i][1])
		var key: String = LANDMARK_KEYS.get(rows[i][0], "")
		if key != "" and walked(w, at):
			_add(out, "landmark_%d" % i, "landmark", at, Loc.t(key), Loc.t(key + "_DESC"), {"min_zoom": 2.4, "label": 4.6,
				"icon": "landmark" if rows[i][0] == &"stones" else String(rows[i][0])})


# ---------------------------------------------------------------- what the land gives

static func _hunting(w: ForestWorld, out: Array[Dictionary]) -> void:
	for species: String in Wildlife.range_table():
		for home: Dictionary in Wildlife.range_table()[species]:
			var raw: Array = home.get("at", [0.0, 0.0])
			var at := Vector2(float(raw[0]), float(raw[1]))
			if walked(w, at):
				_add(out, "hunt_%s" % home.get("id", species), "hunt", at,
					Loc.t("MAP_HUNT", {"name": Loc.t("ANIMAL_%s" % species.to_upper())}), Loc.t("MAP_HUNT_DESC"), {"label": 2.6})


## Obsidian is the one resource with fixed sites; the rest is scattered, or buried and not the map's to tell.
static func _resources(w: ForestWorld, out: Array[Dictionary]) -> void:
	var seen: Array[Vector2] = []
	for n in ForestWorld.OBSIDIAN_SITES.size() * 2:
		var rock := w.resource_by_id("obsidian_%03d" % n)
		if rock == null or not rock.is_inside_tree():
			continue
		var at := _flat(rock.global_position)
		if not walked(w, at) or seen.any(func(p: Vector2) -> bool: return p.distance_to(at) < 110.0):
			continue
		seen.append(at)
		_add(out, "obsidian_%d" % n, "resource", at, Loc.t("NODE_OBSIDIAN"), Loc.t("MAP_OBSIDIAN_DESC"), {"min_zoom": 1.5})


# ---------------------------------------------------------------- the player's own

static func _fires(w: ForestWorld, out: Array[Dictionary]) -> void:
	for f: Campfire in w.get_tree().get_nodes_in_group("campfire"):
		if f.eternal or f.structure_id == "player_camp_fire" or not walked(w, _flat(f.global_position)):
			continue
		if not ForestWorld.is_player_structure(f.structure_id):
			continue
		var key := "MAP_FIRE_LIT" if f.is_lit() else "MAP_FIRE_OUT"
		_add(out, "fire_" + f.structure_id, "fire", _flat(f.global_position), Loc.t(key), Loc.t(key + "_DESC"),
			{"color": Color.TRANSPARENT if f.is_lit() else Color("57504a")})


static func _shelters(w: ForestWorld, out: Array[Dictionary]) -> void:
	var spots: Array[Vector2] = []
	for p: BuildingPiece in w.get_tree().get_nodes_in_group("building"):
		if p.built and p.piece_id in DWELLINGS and ForestWorld.is_player_structure(p.structure_id):
			spots.append(_flat(p.global_position))
	for n: Node in w.get_tree().get_nodes_in_group("structure"):
		if n is Node3D and str(n.get("structure_type")) == "bed" and ForestWorld.is_player_structure(str(n.get("structure_id"))):
			spots.append(_flat((n as Node3D).global_position))
	var camps: Array[Vector2] = []
	for at in spots:
		if camps.any(func(c: Vector2) -> bool: return c.distance_to(at) < SHELTER_JOIN):
			continue
		camps.append(at)
		_add(out, "shelter_%d" % camps.size(), "shelter", at, Loc.t("MAP_SHELTER"), Loc.t("MAP_SHELTER_DESC"), {"label": 2.2})


# ---------------------------------------------------------------- what he is after

static func _objectives(w: ForestWorld, out: Array[Dictionary]) -> void:
	if w.missions:
		for id: String in w.missions.IDS:
			if w.missions.state_of(id) != w.missions.TAKEN:
				continue
			var spot: Vector2 = w.missions.asker_flat()
			match id:
				"hunt": spot = w.missions.hunt_flat()
				"scout": spot = _flat(w.missions.scout_at())
				"help": spot = w.missions.help_flat()
			var journal: String = w.missions.JOURNAL[id]
			_objective(w, out, "errand_" + id, spot, Loc.t(journal + "_TITLE"), Loc.t(journal), id == "hunt")
		for row: Dictionary in w.missions.SIDES:
			var id: String = row.id
			if w.missions.side_state(id) != w.missions.TAKEN:
				continue
			_objective(w, out, id, w.missions.side_place(id), Loc.t(w.missions.side_title_key(id)),
				Loc.t(w.missions.side_journal(id)), row.has("site"))
	var story := HUD.story_line(w)
	if story == "":
		return
	var chapter_speaks: bool = w.chapter != null and w.chapter.hud_line() != ""
	var at: Vector2 = w.chapter.objective_spot() if chapter_speaks else (w.campaign.objective_spot() if w.campaign else Vector2.INF)
	if at.is_finite():
		_objective(w, out, "story", at, story, "", not walked(w, at))


## A spot he still has to find is drawn as a stretch of land to search, off its centre, so the map does not find it for him.
static func _objective(_w: ForestWorld, out: Array[Dictionary], id: String, at: Vector2, name: String, desc: String,
		search: bool) -> void:
	if search:
		var h := absi(hash(id))
		at += Vector2.from_angle(float(h % 628) * 0.01) * SEARCH_RADIUS * (0.35 + 0.004 * float(h % 100))
		desc = (desc + "\n" if desc != "" else "") + Loc.t("MAP_SEARCH")
	_add(out, id, "objective", at, name, desc, {"label": 0.0, "area": SEARCH_RADIUS if search else 0.0})


static func _guests(w: ForestWorld, out: Array[Dictionary]) -> void:
	for n: Node in w.get_tree().get_nodes_in_group(GROUP):
		if not n.has_method("get_map_marker"):
			continue
		var m: Dictionary = n.get_map_marker()
		if m.has("at") and (bool(m.get("hidden", false)) or walked(w, m.at)):
			_add(out, str(m.get("id", n.get_instance_id())), str(m.get("kind", "landmark")), m.at,
				str(m.get("name", "")), str(m.get("desc", "")), m)
