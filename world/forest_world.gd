class_name ForestWorld
extends Node3D
## Baked open world. The terrain mesh is the 8.4 km square; the playable valley inside it is the
## 8 × 8 km square. Resources and locations use a deterministic scatter seed, so saves only store
## changed state.

const SIZE := 8400.0
const HALF := SIZE * 0.5
const SEED := 20261121
const WATER_LEVEL := 0.0
## East–west half-extent: −4000…4000.
const PLAYABLE_X := 4000.0
## North–south half-extent: −4000…4000, the same as east–west.
const PLAYABLE_Z := 4000.0
const Layout := preload("res://world/world_layout.gd")
const RiverBend := preload("res://world/river_bend.gd")
# Centre Z, half-length, horizontal scale. Stones are (Z, lateral offset, radius).
static var bends := {
	"WestRiver": RiverBend.new(-648, 200, 1.0, [
		Vector3(-725, -13.1, 1.45), Vector3(-719, -12.2, 1.15),
		Vector3(-663, -12.5, 1.65), Vector3(-645, -12.0, 1.8),
		Vector3(-641, -13.2, 1.05), Vector3(-579, -12.4, 1.55)], true),
	"MainRiver": RiverBend.new(715, 214, 1.28, [
		Vector3(682, -13.2, 1.35), Vector3(689, -12.5, 1.8),
		Vector3(696, -13.0, 1.1), Vector3(763, -12.6, 1.65)]),
	"EastRiver": RiverBend.new(567, 171, 1.09, [
		Vector3(526, -12.8, 1.6), Vector3(581, -12.2, 1.75),
		Vector3(586, -13.0, 1.15), Vector3(613, -12.8, 1.55)]),
}
const Divide := preload("res://world/valley_ridge.gd")
const NorthernRange := preload("res://world/northern_range.gd")
const RiverHead := preload("res://world/river_head.gd")
static var _heads: Dictionary = {}
var crossing_falls: Waterfall
const CampaignScript := preload("res://world/campaign.gd")
const MissionsScript := preload("res://world/missions.gd")
const ChapterScript := preload("res://world/chapter.gd")
const EndingsScript := preload("res://world/endings.gd")
static var SPAWN := Layout.point("player_camp")
static var OLD_CAMP := SPAWN + Vector2(55.0, -58.0)
## Standing water outside the rivers (x, z, radius x, radius z): the Great Freshwater Lake and the swamp's pools,
## written by the terrain bake (tools/bake_reference_world.py bake_lakes) round the water painted on the concept.
## Each is a water surface at WATER_LEVEL (the terrain hides it where the ground stands above) and a swim volume.
static var LAKES: Array = _load_lakes()
const GLACIER_SNOUT := -3330.0
const GLACIER_HALF_W := 170.0
## Relief baked offline (tools/bake_reference_world.py): the final float32 heights on a BAKE_N² grid
## (~2 m) over the whole terrain, zlib-compressed, with the river's cut, lake, fords and camp clearings already in.
## The visible terrain (TerrainLod), its collision (one HeightMapShape3D) and height_at() all use this grid and the
## same triangulation. Creeks (with their water levels) and the shader masks come from the same run.
const TERRAIN_BIN := Layout.TERRAIN_DIR + "height.bin"
const TERRAIN_MASKS := Layout.TERRAIN_DIR + "masks.png"
const STREAMS_JSON := Layout.TERRAIN_DIR + "streams.json"
const BAKE_N := 4097
const BAKE_CELL := SIZE / (BAKE_N - 1)
const CREEK_HASH := 32.0

## Region centers (the areas of the C3 world concept) also anchor the strategic map and the clan strongholds.
## The ids are kept from the old map (tables, saves, localisation keys); what each one now is:
static var REGIONS := {
	&"ossara": Layout.point("player_camp"),   # the Temperate Valley (player start)
	&"tavren": Vector2(-2343.0, -2834.0),     # the Ancient Dense Forest
	&"kharum": Vector2(-1624.0, -906.0),      # the Stone Spine (grand barrier, flint)
	&"meyra": Vector2(226.0, -537.0),         # the Great Freshwater Lake
	&"swamp": Vector2(972.0, -1643.0),        # the Swamp Basin (marshlands)
	&"sakhal": Layout.point("north"),         # the Snowy Alpine Plateau (Frosttusk Clan)
	&"tundra": Vector2(-740.0, -2158.0),      # the North Pass (highland route)
	&"ilmar": Vector2(3293.0, -2527.0),       # the Dry Badlands
	&"steppe": Vector2(2575.0, -759.0),       # the Eastern Steppe Basin (Skyrang Clan)
	&"canyon": Vector2(254.0, 1598.0),        # the Rocky Canyon Corridor
	&"varkai": Vector2(2630.0, 2114.0),       # the South-eastern Jungle Basin (Bloodleaf Clan)
	&"aruun": Layout.point("aruun"),          # the Ruins of Arun
}
const STRUCTURE_SCRIPTS := {
	&"campfire": preload("res://world/campfire.gd"),
	&"bonfire": preload("res://world/campfire.gd"),
	&"bed": preload("res://world/bed.gd"),
	&"piece": preload("res://world/building_piece.gd"),
	&"body": preload("res://world/body_bundle.gd"),
	&"effigy": preload("res://world/effigy.gd"),
}

## true when used as the main-menu backdrop: no gameplay simulation.
var menu_mode := false
var day_night: DayNight
var snow: SnowDeformationManager
var weather: Weather
var tracks: Tracks
var wildlife: Wildlife
var factions: Factions
var camps: Camps
var raids: Raids
var corpses: Corpses
var npc_nav: NpcNav
var meadow_grass: MeadowGrass
var far_forest: FarForest
var waterfalls: Array[Waterfall] = []
var _water_mat: ShaderMaterial
var _camp_sites: Array[Vector2] = []
var _camp_clearings: Array[Vector2] = []
var journal: Array[String] = []
## First-days tasks already finished (gather, knife, fire, skin, shelter). Saved with the world.
var days_done: Array[String] = []
## The player walked away from their own camp. The second-week list asks them to come back and find it standing.
var camp_left := false
const WEEK_STEPS := ["cure", "fish", "plant", "sleep", "return"]
## Third tier, once the second week is done: hold the camp (gear up, wall it, find what the caves hide, beat a raid).
const HOLD_STEPS := ["armor", "bow", "wall", "cave", "raid"]
## World map: explored cells (MapData fog), the player's waypoint, the painted map (ready when map_task finishes).
var map_fog := MapData.new_fog()
var map_fog_rev := 0  # climbs only when a new cell is revealed, so the minimap skips idle redraws
var waypoint := Vector3.INF
var map_image: Image
## The ground as the illustrated map draws it, shared by the map screen and the minimap.
var map_atlas := MapAtlas.new()
var _map_task := -1
var _map_t := 0.0
var player: Node = null
## Opening beats (the three fires on the first night, and what follows them).
var campaign
## Side errands. Not a campaign beat: each can be taken, left, or finished on its own.
var missions
## Chapter I, Aren on the bank. Not the valley campaign and not the errands.
var chapter
## The four cards of chapter VIII. Quiet until the inheritance is closed.
var endings

var _noise := FastNoiseLite.new()
var _landform := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var terrain_lod: TerrainLod
## The baked underground caves (world/cave/): streamed meshes, rooms, water, light and sound under the hill.
var cave_system: CaveSystem
var landmarks: Landmarks
var _nodes: Dictionary = {}  # id -> Node
var _pending_region_states: Dictionary = {}
var _structure_counter := 0
var _sim_accum := 0.0
var _occupied: Dictionary = {}  # Vector2i cell -> Array[Vector3] (x, z, radius)
var _rng := RandomNumberGenerator.new()
static var _bake := PackedFloat32Array()
## Hash of the baked relief file: caches derived from the terrain (the painted map) are keyed by it.
static var bake_hash := 0
## Creeks: per creek the centre line as (x, water level, z), its width class 0..1, and a 32 m grid of nearby segments.
var creeks: Array[PackedVector3Array] = []
var creek_widths: PackedFloat32Array = []
var _creek_hash: Dictionary = {}  # Vector2i -> PackedInt32Array of (creek << 16 | segment)

var nodes_root: Node3D
var forest_mask: Image
var _terrain_mat: ShaderMaterial
var structures_root: Node3D
var pickups_root: Node3D


## Gameplay geometry (resources, props, camps, buildings, pickups) is hidden beyond this distance. The camera sees
## ~14 km for the border mountains; without a limit every object on the 4 km map would be drawn every frame.
const PROP_VIEW_DIST := 600.0


func _ready() -> void:
	get_tree().node_added.connect(_limit_view_distance)
	_noise.seed = SEED
	_noise.frequency = 0.0018
	_noise.fractal_octaves = 4
	_landform.seed = SEED + 2
	_landform.frequency = 0.0038
	_landform.fractal_octaves = 3
	_detail.seed = SEED + 1
	_detail.frequency = 0.012
	_load_bake()
	_load_creeks()
	_rng.seed = SEED
	_load_camp_sites()
	nodes_root = _child_root("Nodes")
	structures_root = _child_root("Structures")
	pickups_root = _child_root("Pickups")
	day_night = DayNight.new()
	day_night.add_to_group("far_scenery")
	day_night.name = "DayNight"
	add_child(day_night)
	weather = Weather.new()
	weather.name = "Weather"
	weather.world = self
	add_child(weather)
	_build_terrain()
	if not menu_mode and OS.get_environment("WILD_SNOW_OFF") != "1":
		snow = SnowDeformationManager.new()
		snow.name = "SnowDeformationManager"
		add_child(snow)
	_build_caves()
	_build_water()
	_build_bounds()
	_build_pois()
	for i in _camp_sites.size():
		var c := _camp_sites[i]
		_occupy(c.x, c.y, maxf(16.0, _camp_clearings[i].x + 4.0))
	_scatter()
	_build_forest_mask()
	_build_landmarks()  # after the forest mask: bones and stone rings keep to open ground
	_place_obsidian()
	_terrain_mat.set_shader_parameter("grove_tex", ImageTexture.create_from_image(FarForest.grove_image(512)))
	tracks = Tracks.new()
	tracks.name = "Tracks"
	add_child(tracks)
	wildlife = Wildlife.new()
	wildlife.name = "Wildlife"
	wildlife.world = self
	add_child(wildlife)
	var bubble: Node = load("res://world/sim_bubble.gd").new()
	bubble.name = "SimBubble"
	bubble.set("world", self)
	add_child(bubble)
	if not menu_mode:
		factions = Factions.new()
		factions.name = "Factions"
		factions.world = self
		add_child(factions)
		npc_nav = NpcNav.new()
		npc_nav.name = "NpcNav"
		npc_nav.world = self
		add_child(npc_nav)
		camps = Camps.new()
		camps.name = "Camps"
		camps.world = self
		camps.factions = factions
		add_child(camps)
		camps.build_structures()
		camps.spawn_people()
		raids = Raids.new()
		raids.name = "Raids"
		raids.world = self
		add_child(raids)
		corpses = Corpses.new()
		corpses.name = "Corpses"
		corpses.world = self
		add_child(corpses)
	var veg := Vegetation.new()
	veg.name = "Vegetation"
	add_child(veg)
	veg.build(self, forest_mask)
	var cliffs := Cliffs.new()
	cliffs.name = "Cliffs"
	add_child(cliffs)
	cliffs.build(self)
	var backdrop := Backdrop.new()
	backdrop.add_to_group("far_scenery")
	backdrop.name = "Backdrop"
	add_child(backdrop)
	backdrop.build(self)
	far_forest = FarForest.new()
	far_forest.add_to_group("far_scenery")
	far_forest.name = "FarForest"
	add_child(far_forest)
	far_forest.build(self, forest_mask)
	var birds := Birds.new()
	birds.name = "Birds"
	birds.world = self
	birds.add_to_group("far_scenery")
	add_child(birds)
	var fx := AtmosphereFX.new()
	fx.add_to_group("far_scenery")  # follows the camera
	fx.name = "AtmosphereFX"
	fx.world = self
	add_child(fx)
	meadow_grass = MeadowGrass.new()
	meadow_grass.add_to_group("far_scenery")  # positioned around the camera in its shader
	meadow_grass.name = "MeadowGrass"
	add_child(meadow_grass)
	meadow_grass.build(self, _bake, forest_mask, _terrain_mat.get_shader_parameter("macro_noise"))
	if menu_mode:
		day_night.frozen = true
	else:
		reveal_map(SPAWN.x, SPAWN.y, MapData.START_REVEAL)
		_start_map_paint()
	campaign = CampaignScript.new()
	campaign.name = "Campaign"
	campaign.world = self
	add_child(campaign)
	missions = MissionsScript.new()
	missions.name = "Missions"
	missions.world = self
	add_child(missions)
	chapter = ChapterScript.new()
	chapter.name = "Chapter"
	chapter.bind(self)
	add_child(chapter)
	endings = EndingsScript.new()
	endings.name = "Endings"
	endings.bind(self)
	add_child(endings)


## Paints the world map once per seed in the background (it is cached on disk afterwards).
func _start_map_paint() -> void:
	# relief.png is the overhead map: the real ground, lit so each ridge has a face.
	var relief := load(Layout.TERRAIN_DIR + "relief.png") as Texture2D
	map_image = MapData.fit_playable(relief.get_image() if relief else MapData.cached())
	if map_image:
		return
	var heights := _bake
	var forest := forest_mask.duplicate() as Image
	var creek_lines := creeks.duplicate()
	_map_task = WorkerThreadPool.add_task(func() -> void:
		var img := MapData.paint(heights, BAKE_N - 1, SIZE, forest, WATER_LEVEL, creek_lines)
		img.save_png(MapData.cache_path())
		_set_map_image.call_deferred(img))


func _set_map_image(img: Image) -> void:
	map_image = img


## The painted map, waiting for the background job if it is still running (e.g. the map opened early).
func get_map_image() -> Image:
	if map_image == null and _map_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_map_task)
		_map_task = -1
		if map_image == null:
			map_image = MapData.fit_playable(MapData.cached())
	return map_image


func _exit_tree() -> void:
	map_atlas.drop()
	if get_tree().node_added.is_connected(_limit_view_distance):
		get_tree().node_added.disconnect(_limit_view_distance)
	if _map_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_map_task)
		_map_task = -1


func _child_root(n: String) -> Node3D:
	var r := Node3D.new()
	r.name = n
	add_child(r)
	return r


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"world", int(Time.get_ticks_usec() - t0))


## Marks explored land. The revision moves only when a cell actually changes.
func reveal_map(x: float, z: float, radius: float) -> void:
	if MapData.reveal(map_fog, x, z, radius):
		map_fog_rev += 1


func _process_work(delta: float) -> void:
	if menu_mode:
		return
	_map_t += delta
	if _map_t >= 0.5 and player:
		_map_t = 0.0
		var pp := (player as Node3D).global_position
		var reach := MapData.REVEAL_RADIUS
		var book := SkillBook.of(player)
		if book:
			reach = book.map_radius(reach)
		reveal_map(pp.x, pp.z, reach)
	_sim_accum += delta
	if _sim_accum >= 1.0:
		for n in get_tree().get_nodes_in_group("slow_sim"):
			n.simulate(_sim_accum)
		_advance_pending_regrowth(_sim_accum)
		_sim_accum = 0.0


# ---------------------------------------------------------------- terrain

func river_x(z: float) -> float:
	return Layout.river_x(Layout.data.rivers[0], z)


func river_distance(x: float, z: float) -> float:
	return distance_to_rivers(x, z, Layout.data.rivers)


func distance_to_rivers(x: float, z: float, rivers: Array) -> float:
	var d := INF
	for river: Dictionary in rivers:
		var points: Array = river.points
		var at := clampf(z, float(points[0][0]), float(points[-1][0]))
		var center := Layout.river_x(river, at)
		var slope := (Layout.river_x(river, at + 2.0) - Layout.river_x(river, at - 2.0)) * 0.25
		d = minf(d, Vector2((x - center) / sqrt(1.0 + slope * slope), z - at).length())
	return d


## Conservative bounds for a square of plant candidates. The derivative of
## a cubic Hermite segment is a quadratic Bezier bounded by its three controls.
func rivers_near_square(center: Vector2, half_side: float, clearance: float) -> Array:
	var result := []
	for river: Dictionary in Layout.data.rivers:
		var pts: Array = river.points
		if center.y < pts[0][0] - half_side - clearance or center.y > pts[-1][0] + half_side + clearance:
			continue
		var slope := 0.0
		for i in range(1, pts.size()):
			var a: Array = pts[i-1]
			var b: Array = pts[i]
			var prev: Array = pts[maxi(i-2, 0)]
			var next: Array = pts[mini(i+1, pts.size()-1)]
			var left: float = float(b[1]-prev[1]) / (b[0]-prev[0])
			var right: float = float(next[1]-a[1]) / (next[0]-a[0])
			var mid: float = 3.0 * (b[1]-a[1]) / (b[0]-a[0]) - left - right
			slope = maxf(slope, maxf(absf(mid), maxf(absf(left), absf(right))))
		var limit := half_side * (1.0 + slope) + clearance * sqrt(1.0 + slope*slope)
		if absf(center.x - Layout.river_x(river, center.y)) <= limit + 0.01:
			result.append(river)
	return result


## Distance to running water of any size: the river and its channels, or a creek. A creek's waterline is ~2–3.5 m
## from its centre (the river's ~10 m), so its distance is offset to read like the river's on the banks.
func water_distance(x: float, z: float) -> float:
	return minf(river_distance(x, z), creek_distance(x, z) + 7.0)



func region_at(x: float, z: float) -> StringName:
	var p := Vector2(x, z)
	var selected: StringName = &"aruun"
	var best := INF
	for region: StringName in REGIONS:
		var dist := p.distance_squared_to(REGIONS[region])
		if dist < best:
			best = dist
			selected = region
	return selected


func _region_blend(x: float, z: float) -> Array:
	var p := Vector2(x, z)
	var near: StringName = &"aruun"
	var next: StringName = &"aruun"
	var near_distance := INF
	var next_distance := INF
	for region: StringName in REGIONS:
		var distance := p.distance_to(REGIONS[region])
		if distance < near_distance:
			next = near
			next_distance = near_distance
			near = region
			near_distance = distance
		elif distance < next_distance:
			next = region
			next_distance = distance
	var near_weight := clampf(0.5 + (next_distance - near_distance) / 900.0, 0.5, 1.0)
	return [near, next, near_weight]


func _load_camp_sites() -> void:
	var f := FileAccess.open("res://data/factions.json", FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else {}
	for k: String in (d as Dictionary).keys():
		if (d[k] as Dictionary).has("camp"):
			_add_camp_site(Camps.site(d[k]), 10.0)
	var towns := Camps.settlements()
	for id: String in towns:
		var center := Camps.site(towns[id]) + Camps.Layout.clearing_offset(id)
		var radius := Camps.Layout.clearing_radius(id)
		_add_camp_site(center, radius)
		# Scatter queries scan adjacent 6 m cells. Tile the reserved area so even
		# the tree closest to a gate sees the city reservation.
		for x in range(-ceili(radius), ceili(radius) + 1, 6):
			for z in range(-ceili(radius), ceili(radius) + 1, 6):
				var offset := Vector2(x, z)
				if offset.length() <= radius:
					_occupy(center.x + x, center.y + z, 4.4)


func _add_camp_site(c: Vector2, flat_radius: float) -> void:
	_camp_sites.append(c)
	_camp_clearings.append(Vector2(flat_radius, flat_radius + 12.0))


var _settlement_clearings: Array[Vector3] = []


func _init() -> void:
	# Immutable layout anchors, also read by the cliff worker.
	var towns := Camps.settlements()
	for id: String in towns:
		var center := Camps.site(towns[id]) + Camps.Layout.clearing_offset(id)
		var radius := Camps.Layout.clearing_radius(id)
		_settlement_clearings.append(Vector3(center.x, center.y, radius * radius))


func in_settlement(x: float, z: float) -> bool:
	var at := Vector2(x, z)
	for c in _settlement_clearings:
		if Vector2(c.x, c.y).distance_squared_to(at) < c.z:
			return true
	return false


## The baked terrain at (x, z): the triangle of the bake grid under the point, split like the terrain mesh and the
## HeightMapShape3D collision (u + v <= 1). Outside the map square it continues the nearest edge value.
static func bake_height(x: float, z: float) -> float:
	var gx := clampf((x + HALF) / BAKE_CELL, 0.0, BAKE_N - 1.0)
	var gz := clampf((z + HALF) / BAKE_CELL, 0.0, BAKE_N - 1.0)
	var ix := mini(int(gx), BAKE_N - 2)
	var iz := mini(int(gz), BAKE_N - 2)
	var u := gx - ix
	var v := gz - iz
	var a := iz * BAKE_N + ix
	var b := _bake[a + 1]
	var c := _bake[a + BAKE_N]
	if u + v <= 1.0:
		return _bake[a] * (1.0 - u - v) + b * u + c * v
	return b * (1.0 - v) + c * (1.0 - u) + _bake[a + BAKE_N + 1] * (u + v - 1.0)


## Upward normal of the bake at a grid sample, from central differences `step` samples apart.
static func bake_normal(bx: int, bz: int, step: int = 1) -> Vector3:
	var x0 := maxi(bx - step, 0)
	var x1 := mini(bx + step, BAKE_N - 1)
	var z0 := maxi(bz - step, 0)
	var z1 := mini(bz + step, BAKE_N - 1)
	var dx := (_bake[bz * BAKE_N + x1] - _bake[bz * BAKE_N + x0]) / ((x1 - x0) * BAKE_CELL)
	var dz := (_bake[z1 * BAKE_N + bx] - _bake[z0 * BAKE_N + bx]) / ((z1 - z0) * BAKE_CELL)
	return Vector3(-dx, 1.0, -dz).normalized()


## Loads the baked relief once per run (the menu backdrop and the game session share it).
static func _load_bake() -> void:
	if _bake.size() == BAKE_N * BAKE_N:
		return
	var packed := FileAccess.get_file_as_bytes(TERRAIN_BIN)
	bake_hash = hash(packed) ^ hash(FileAccess.get_file_as_string(STREAMS_JSON))
	var raw := packed.decompress(BAKE_N * BAKE_N * 4, FileAccess.COMPRESSION_DEFLATE)
	_bake = raw.to_float32_array()
	if _bake.size() != BAKE_N * BAKE_N:
		push_error("ForestWorld: %s is missing or damaged (run tools/bake_reference_world.py)" % TERRAIN_BIN)
		_bake.resize(BAKE_N * BAKE_N)
		_bake.fill(30.0)
	_cut_river_heads()
	Divide.raise_divide(_bake)
	NorthernRange.shape(_bake, BAKE_N, BAKE_CELL, HALF)
	bake_hash ^= hash("northern_range_%d" % NorthernRange.REVISION)
	for river: Dictionary in Layout.data.rivers:
		if bends.has(river.name):
			bends[river.name].shape(river, _bake, BAKE_N, BAKE_CELL, HALF)
	# CrossingFalls enters this bend. Carve its outlet through the new gravel bar.
	_shape_headwaters()
	bake_hash ^= hash("river_bends_%d" % RiverBend.REVISION)
	bake_hash ^= hash("western_divide_%d" % Divide.REVISION)
	bake_hash ^= RIVER_HEAD_REV  # caches built from the ground (far forest, map) see the cut heads
	CampaignScript.forget_pad_wakes()


## The river heads, as tools/bake_reference_world.py's cut_features() means them: every river's channel runs
## from its source (where its Waterfall drops in) at bed -1.65 below the water line. The shipped height.bin does
## not hold that at MainRiver: there the bed at the source sits 0 to +7 m high and ~15 m west of the river's line
## for its first ~80 m (the river's water and the waterfall's plunge pool were buried in the hillside; the other
## two rivers are cut as meant). The channel's cross-profile (bank, the same sine wobble, the rolled-off rise) is
## applied here over the head only, lowering ground and never raising it, then blended back into the bake
## between 10 and 38 m out from the bank (and over the last 50 m downstream) so the valley's sides are kept.
const RIVER_HEAD_REV := 0x52480002
const RIVER_HEAD_UP := 40.0      # m upstream of the source (the rounded end of the channel)
const RIVER_HEAD_DOWN := 160.0   # m downstream, past where the bake's own channel is whole again


static func _cut_river_heads() -> void:
	for river: Dictionary in Layout.data.rivers:
		var points: Array = river.points
		var z0 := float(points[0][0])
		var half_bed := float(river.width) * 0.44
		var reach := half_bed + 40.0
		var iz0 := clampi(int(floor((z0 - RIVER_HEAD_UP + HALF) / BAKE_CELL)), 0, BAKE_N - 1)
		var iz1 := clampi(int(ceil((z0 + RIVER_HEAD_DOWN + HALF) / BAKE_CELL)), 0, BAKE_N - 1)
		for iz in range(iz0, iz1 + 1):
			var z := -HALF + iz * BAKE_CELL
			var sector := maxf(z, z0)
			var fade_z := smoothstep(z0 + RIVER_HEAD_DOWN - 50.0, z0 + RIVER_HEAD_DOWN, z)
			var cx := Layout.river_x(river, sector)
			var ix0 := clampi(int(floor((cx - reach + HALF) / BAKE_CELL)), 0, BAKE_N - 1)
			var ix1 := clampi(int(ceil((cx + reach + HALF) / BAKE_CELL)), 0, BAKE_N - 1)
			for ix in range(ix0, ix1 + 1):
				var x := -HALF + ix * BAKE_CELL
				var d := Vector2(x - cx, z - sector).length()
				var bank := maxf(0.0, d - half_bed + 1.6 * sin(z * 0.052 + x * 0.032))
				var profile := -1.65 + 4.5 * (1.0 - exp(-bank / 16.0)) + 0.035 * bank
				var i := iz * BAKE_N + ix
				# a ceiling that depends only on the river (never on the ground it cuts), so cutting twice is
				# cutting once: the bed profile, rising away from the bank and lifted clear of the ground where
				# the cut fades out downstream
				var target := profile + 25.0 * smoothstep(8.0, 40.0, bank) + 40.0 * fade_z
				if target < _bake[i]:
					_bake[i] = target


## Each section follows the local valley up to a spring or snowfield.
## Samples are (metres upstream, water elevation). Keep the western
## tributary on the near flank of the divide, clear of the ford.
static func _shape_headwaters() -> void:
	var profiles := {
		"MainRiver": [Vector2(64, 17), Vector2(104, 39), Vector2(180, 79), Vector2(288, 136), Vector2(420, 204)],
		"WestRiver": [Vector2(76, 9), Vector2(112, 18), Vector2(180, 20), Vector2(252, 21), Vector2(348, 22), Vector2(432, 23)],
		"EastRiver": [Vector2(80, 12), Vector2(132, 31), Vector2(200, 59), Vector2(268, 86), Vector2(352, 90), Vector2(412, 91)],
	}
	for river: Dictionary in Layout.data.rivers:
		var start: Array = river.points[0]
		_heads[river.name] = RiverHead.new(Vector2(start[1], start[0]), Vector2.UP,
				profiles[river.name], float(start[1]) * 0.01)
	var z := SPAWN.y - 16.0
	var west := INF
	for river: Dictionary in Layout.data.rivers:
		west = minf(west, Layout.river_x(river, z))
	_heads["Crossing"] = RiverHead.new(Vector2(west, z), Vector2(0.9, -0.436),
			[Vector2(124, 4), Vector2(180, 6), Vector2(260, 12),
			Vector2(320, 26), Vector2(356, 38), Vector2(416, 84)], 1.4)
	for head: RiverHead in _heads.values():
		head.carve(_bake)


func _load_creeks() -> void:
	var f := FileAccess.open(STREAMS_JSON, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	if not d is Dictionary:
		return
	for c: Dictionary in d.get("streams", []):
		var pts := PackedVector3Array()
		for p: Array in c.get("points", []):
			pts.append(Vector3(float(p[0]), float(p[2]), float(p[1])))
		if pts.size() < 2:
			continue
		_register_creek(pts, float(c.get("width", 0.0)))


func _register_creek(pts: PackedVector3Array, width: float) -> int:
	var ci := creeks.size()
	creeks.append(pts)
	creek_widths.append(width)
	for si in pts.size() - 1:
		var a := Vector2(pts[si].x, pts[si].z)
		var b := Vector2(pts[si + 1].x, pts[si + 1].z)
		var lo := (a.min(b) - Vector2.ONE * 48.0) / CREEK_HASH
		var hi := (a.max(b) + Vector2.ONE * 48.0) / CREEK_HASH
		for gx in range(floori(lo.x), floori(hi.x) + 1):
			for gz in range(floori(lo.y), floori(hi.y) + 1):
				var key := Vector2i(gx, gz)
				var list: PackedInt32Array = _creek_hash.get(key, PackedInt32Array())
				list.append((ci << 16) | si)
				_creek_hash[key] = list
	return ci


## Distance to the nearest creek's centre line (1e9 when none is within ~48 m).
func creek_distance(x: float, z: float) -> float:
	var list: PackedInt32Array = _creek_hash.get(Vector2i(floori(x / CREEK_HASH), floori(z / CREEK_HASH)), PackedInt32Array())
	var best := 1e9
	var p := Vector2(x, z)
	for code in list:
		var pts := creeks[code >> 16]
		var si := code & 0xFFFF
		var a := Vector2(pts[si].x, pts[si].z)
		var b := Vector2(pts[si + 1].x, pts[si + 1].z)
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
	return best


## The creek's water level near (x, z), or -INF away from creeks.
func creek_level_at(x: float, z: float, within_surface := false) -> float:
	var list: PackedInt32Array = _creek_hash.get(Vector2i(floori(x / CREEK_HASH), floori(z / CREEK_HASH)), PackedInt32Array())
	var best := 1e9
	var level := -INF
	var p := Vector2(x, z)
	for code in list:
		var pts := creeks[code >> 16]
		var si := code & 0xFFFF
		var a := Vector2(pts[si].x, pts[si].z)
		var b := Vector2(pts[si + 1].x, pts[si + 1].z)
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := p.distance_to(q)
		if within_surface and d > 4.5 + 2.5 * creek_widths[code >> 16]:
			continue
		if d < best:
			best = d
			var t := clampf(a.distance_to(q) / maxf(a.distance_to(b), 0.001), 0.0, 1.0)
			level = lerpf(pts[si].y, pts[si + 1].y, t)
	return level


## Downstream push (m/s) in the river or a creek. Zero on still water. Cheap: one river span and the creek hash.
func water_current(x: float, z: float, y: float = NAN) -> Vector2:
	if cave_system and not is_nan(y):
		var p := Vector3(x, y, z)
		if not is_nan(cave_system.water_depth(p)):
			return cave_system.water_current(p)
	var best_d := 1.0e9
	var flow := Vector2.ZERO
	for river: Dictionary in Layout.data.rivers:
		var pts: Array = river.points
		if z < float(pts[0][0]) - 2.0 or z > float(pts[-1][0]) + 2.0:
			continue
		var cx := Layout.river_x(river, z)
		var half := float(river.width) + 8.0
		var d := absf(x - cx)
		if d >= half or d >= best_d:
			continue
		var dx := Layout.river_x(river, z + 2.0) - Layout.river_x(river, z - 2.0)
		var tangent := Vector2(dx, 4.0).normalized()
		var spd := lerpf(0.7, 1.8, clampf(1.0 - float(river.width) / 36.0, 0.0, 1.0))
		spd *= lerpf(1.15, 0.65, d / half)
		best_d = d
		flow = tangent * spd
		var bend: RiverBend = bends.get(river.name)
		if bend and absf(z - bend.middle) < bend.span:
			flow = bend.current(flow, x - cx, z)
	var list: PackedInt32Array = _creek_hash.get(Vector2i(floori(x / CREEK_HASH), floori(z / CREEK_HASH)), PackedInt32Array())
	var p := Vector2(x, z)
	for code in list:
		var pts := creeks[code >> 16]
		var si := code & 0xFFFF
		var a := Vector2(pts[si].x, pts[si].z)
		var b := Vector2(pts[si + 1].x, pts[si + 1].z)
		var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
		var half_w := 4.5 + 2.5 * creek_widths[code >> 16]
		if d >= half_w or d >= best_d:
			continue
		var dir := b - a
		if dir.length() < 0.01:
			continue
		dir = dir.normalized()
		var drop := pts[si].y - pts[si + 1].y
		var spd := 0.28 if absf(drop) < 0.015 else clampf(0.45 + maxf(drop, 0.0) * 1.6, 0.35, 2.2)
		best_d = d
		flow = dir * spd
	return flow


## The caves under the hills (world/cave/, data/caves/<id>.json baked by tools/gen_cave.py). The first two caves were
## trenches cut into the heightmap under a roof mesh; tools/fill_old_cave_cuts.py put the hill back over them, and
## Kharum and Varkai are baked caves like the rest.
func _build_caves() -> void:
	if not menu_mode:
		cave_system = CaveSystem.new()
		add_child(cave_system)
		cave_system.build(self)


## True near a cave's opening, widened by `margin`: keeps trees, rocks and scatter off the mouths.
func in_cave_cut(x: float, z: float, margin: float = 0.0) -> bool:
	return cave_system != null and cave_system.near_opening(x, z, margin + 2.0)


## The cave around `pos`, or null.
func cave_at(pos: Vector3) -> UndergroundCave:
	return cave_system.cave_at(pos + Vector3.UP * 0.5) if cave_system else null


## Terrain height at (x, z) (the backdrop samples it beyond the map's edge too).
func _terrain_height(x: float, z: float) -> float:
	return bake_height(x, z)


## The tree line: forest climbs the ranges (spruce and pine) up to ~270–330 m, wavering with the terrain: the
## ordinary ranges (~200 m) are wooded nearly to their crests, the snowy plateau and the world's rim rise above it.
static func treeline(x: float, z: float) -> float:
	return 300.0 + 35.0 * sin(x * 0.0031 + 1.3) * cos(z * 0.0027 - 0.4) - 90.0 * taiga_at(x, z)


## Montane forest (0..1): the flanks between the valley floors and the tree line, where the concept paints rock
## but real ranges wear a coat of conifers broken by rockfalls and avalanche tracks.
static func montane_at(x: float, z: float, h: float) -> float:
	var band := smoothstep(35.0, 80.0, h) * (1.0 - smoothstep(treeline(x, z) - 60.0, treeline(x, z), h))
	var patches := 0.5 + 0.5 * sin(x * 0.011 + sin(z * 0.007) * 2.0) * cos(z * 0.0093 + sin(x * 0.006) * 1.7)
	return band * smoothstep(0.12, 0.5, patches) * (1.0 - redrock_at(x, z)) * (1.0 - sand_at(x, z))


## Climate read from the concept (biome maps, see _biome): keep in sync with biome.gdshaderinc.
static func jungle_at(x: float, z: float) -> float:
	return _biome(_biome_a, x, z).g


## The cold open fringe round the snowy plateau: lichen, dwarf shrubs, stunted spruce (0..1).
static func tundra_at(x: float, z: float) -> float:
	return _biome(_biome_b, x, z).r


## The snowy alpine plateau in the north (0..1): snow cover, frozen pools, conifers only.
static func taiga_at(x: float, z: float) -> float:
	return _biome(_biome_a, x, z).r


## Any cold climate (tundra or taiga): cold-hardy animals, frost, snow.
static func cold_at(x: float, z: float) -> float:
	return maxf(tundra_at(x, z), taiga_at(x, z))


## True inside the playable rectangle, `margin` metres in from the long and short edges.
static func in_playable(x: float, z: float, margin: float = 0.0) -> bool:
	return absf(x) < PLAYABLE_X - margin and absf(z) < PLAYABLE_Z - margin


## Dry, walkable ground well inside the map (hunting grounds, forage spots).
func habitat_ok_for_people(p: Vector3) -> bool:
	return height_at(p.x, p.z) > WATER_LEVEL + 0.4 and in_playable(p.x, p.z, 20.0)


func height_at(x: float, z: float) -> float:
	return bake_height(x, z)


func normal_at(x: float, z: float) -> Vector3:
	var e := 0.6
	var dx := height_at(x + e, z) - height_at(x - e, z)
	var dz := height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-dx, 2.0 * e, -dz).normalized()


## The ground under p: a cave's floor when p is in a cave's air, otherwise the heightmap.
func ground_y(p: Vector3) -> float:
	if cave_system:
		var f := cave_system.floor_at(p)
		if not is_nan(f):
			return f
	return height_at(p.x, p.z)


func ground_point(x: float, z: float) -> Vector3:
	return Vector3(x, height_at(x, z), z)


## The terrain: TerrainLod draws it (full resolution near the camera, every 4th sample beyond) and one
## HeightMapShape3D over the whole bake is its collision.
func _build_terrain() -> void:
	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = preload("res://world/shaders/terrain.gdshader")
	_terrain_mat.set_shader_parameter("albedo_tex", load("res://assets/textures/terrain/T_Terrain_albedo.jpg"))
	_terrain_mat.set_shader_parameter("normal_tex", load("res://assets/textures/terrain/T_Terrain_normal.jpg"))
	_terrain_mat.set_shader_parameter("arm_tex", load("res://assets/textures/terrain/T_Terrain_arm.jpg"))
	_terrain_mat.set_shader_parameter("map_size", SIZE)
	_terrain_mat.set_shader_parameter("water_level", WATER_LEVEL)
	_terrain_mat.set_shader_parameter("biome_tint", ImageTexture.create_from_image(_build_biome_tint()))
	if ResourceLoader.exists(TERRAIN_MASKS):
		_terrain_mat.set_shader_parameter("terrain_masks", load(TERRAIN_MASKS))
	var macro := FastNoiseLite.new()
	macro.seed = SEED + 5
	macro.frequency = 0.02
	macro.fractal_octaves = 3
	var macro_img := macro.get_seamless_image(256, 256)
	macro_img.generate_mipmaps()
	_terrain_mat.set_shader_parameter("macro_noise", ImageTexture.create_from_image(macro_img))
	terrain_lod = TerrainLod.new()
	terrain_lod.name = "Terrain"
	terrain_lod.add_to_group("far_scenery")
	add_child(terrain_lod)
	terrain_lod.build(self, _terrain_mat, spawn_position())
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("terrain")
	var shape := HeightMapShape3D.new()
	shape.map_width = BAKE_N
	shape.map_depth = BAKE_N
	shape.map_data = _bake
	var cs := Graybox.add_shape(body, shape)
	cs.scale = Vector3(BAKE_CELL, 1.0, BAKE_CELL)
	add_child(body)


func _build_water() -> void:
	var m := ShaderMaterial.new()
	_water_mat = m
	m.shader = preload("res://world/shaders/water.gdshader")
	for key in ["wave_a", "wave_b"]:
		var nt := NoiseTexture2D.new()
		nt.width = 512
		nt.height = 512
		nt.seamless = true
		nt.as_normal_map = true
		nt.bump_strength = 6.0
		var fn := FastNoiseLite.new()
		fn.seed = SEED + (11 if key == "wave_a" else 23)
		fn.frequency = 0.012 if key == "wave_a" else 0.03
		nt.noise = fn
		m.set_shader_parameter(key, nt)
	for river: Dictionary in Layout.data.rivers:
		var points: Array = river.points
		var line := func(z: float) -> float: return Layout.river_x(river, z)
		var falls := Waterfall.new()
		falls.name = "%s_Waterfall" % river.name
		add_child(falls)
		falls.build(self, _heads[river.name])
		waterfalls.append(falls)
		_build_water_channel(river.name, float(points[0][0]), float(points[-1][0]), 15.0,
			float(river.width) + 8.0, line, m, true, falls.rapids())
		if bends.has(river.name):
			bends[river.name].dress(self, line)
	crossing_falls = Waterfall.new()
	crossing_falls.name = "CrossingFalls"
	add_child(crossing_falls)
	crossing_falls.build(self, _heads["Crossing"])
	if Layout.coast_z(0.0) < SIZE:   # no sea on the C3 world
		_build_ocean(m)
	_build_lake(m)
	for i in creeks.size():
		_build_creek(i, m)
	add_child(preload("res://world/swimming_fish.gd").new())
	var fx := WaterFx.new()
	fx.name = "WaterFx"
	fx.world = self
	add_child(fx)


func _water_color(kind: float, flow: Vector2, speed: float) -> Color:
	var d := flow
	if d.length() > 0.001:
		d = d.normalized()
	return Color(kind, d.x * 0.5 + 0.5, d.y * 0.5 + 0.5, clampf(speed, 0.0, 1.0))


## Fog follows the active camera, including during cinematics. Ground separates water from caves below it.
func submersion_depth(p: Vector3) -> float:
	if cave_system:
		var cd := cave_system.water_depth(p)
		if not is_nan(cd):
			return cd
	if p.y < height_at(p.x, p.z):
		return 0.0
	var depth := WATER_LEVEL + 0.025 - p.y
	if depth > 0.0:
		if p.z >= Layout.coast_z(p.x) - 45.0 and p.x >= -7000.0 and p.x <= 3000.0 and p.z <= 7900.0:
			return maxf(0.0, WATER_LEVEL + 0.018 - p.y)
		for lk: Vector4 in LAKES:
			if Vector2((p.x - lk.x) / lk.z, (p.z - lk.y) / lk.w).length_squared() <= 1.0:
				return depth
		for river: Dictionary in Layout.data.rivers:
			var pts: Array = river.points
			if p.z >= pts[0][0] and p.z <= pts[-1][0]:
				var dx := Layout.river_x(river, p.z + 0.5) - Layout.river_x(river, p.z - 0.5)
				if absf(p.x - Layout.river_x(river, p.z)) <= (float(river.width) + 8.0) * sqrt(1.0 + dx * dx):
					return depth
	return maxf(0.0, creek_level_at(p.x, p.z, true) + 0.03 - p.y)


func _build_ocean(material: ShaderMaterial) -> void:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SECTIONS := 140
	for i in range(SECTIONS + 1):
		var x := lerpf(-7000.0, 3000.0, float(i) / SECTIONS)
		for z: float in [Layout.coast_z(x) - 45.0, 7900.0]:
			mesh.set_normal(Vector3.UP)
			mesh.set_color(_water_color(1.0, Vector2(0.2, 0.9), 0.22))
			mesh.set_uv(Vector2(x, z) / 25.0)
			mesh.add_vertex(Vector3(x, WATER_LEVEL + 0.018, z))
	for i in SECTIONS:
		var a := i * 2
		for vertex in [a, a + 2, a + 1, a + 1, a + 2, a + 3]:
			mesh.add_index(vertex)
	var ocean := MeshInstance3D.new()
	ocean.name = "SouthwestSea"
	ocean.add_to_group("far_scenery")
	ocean.mesh = mesh.commit()
	ocean.material_override = material
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ocean)


## A creek's water: a ribbon following its descending level (so it runs downhill, unlike the river at 0 m), and
## drinkable/fishable water volumes along it. Its bed is already cut into the baked relief.
func _build_creek(index: int, material: ShaderMaterial) -> void:
	var pts := creeks[index]
	# A little past the waterline (~2.3–3.5 m from the centre), so the ribbon's own edge stays under the banks.
	var half_width := 4.5 + 2.5 * creek_widths[index]
	var waterfall: Waterfall
	for falls: Waterfall in waterfalls + [crossing_falls]:
		if index == falls.lower_index or index == falls.upper_index:
			waterfall = falls
			break
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along := 0.0
	for i in pts.size():
		var a := pts[maxi(i - 1, 0)]
		var b := pts[mini(i + 1, pts.size() - 1)]
		var tangent := Vector2(b.x - a.x, b.z - a.z).normalized()
		var side := Vector2(tangent.y, -tangent.x)
		# Use the same contour as the cut on steep bends. Rotating the
		# cross-section with the flow would lift one edge above the bank.
		if waterfall:
			side = waterfall.bank_axis
		if i > 0:
			along += Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length()
		var w := half_width
		var drop := 0.0
		if i + 1 < pts.size():
			drop = pts[i].y - pts[i + 1].y
		var kind := 0.65 if not waterfall and absf(drop) < 0.02 else 0.0
		var spd := 0.22 if kind > 0.5 else clampf(0.4 + maxf(drop, 0.0) * 1.5, 0.3, 0.95)
		for edge: float in [-1.0, 1.0]:
			var p := Vector2(pts[i].x, pts[i].z) + side * w * edge
			st.set_normal(Vector3.UP)
			st.set_color(_water_color(kind, tangent, spd))
			st.set_uv(Vector2(along / 18.0, edge * 0.5 + 0.5))
			st.add_vertex(Vector3(p.x, pts[i].y + 0.03, p.y))
	for i in pts.size() - 1:
		var a := i * 2
		st.add_index(a)
		st.add_index(a + 1)
		st.add_index(a + 2)
		st.add_index(a + 1)
		st.add_index(a + 3)
		st.add_index(a + 2)
	var surface := MeshInstance3D.new()
	surface.add_to_group("far_scenery")
	surface.name = "Creek%d_Surface" % index
	surface.mesh = st.commit()
	surface.material_override = material
	if waterfall:
		surface.set_instance_shader_parameter("rapids", waterfall.rapids())
		surface.set_instance_shader_parameter("ice_start", 10000.0)
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(surface)
	var i := 0
	while i < pts.size() - 1:
		var j := mini(i + (1 if waterfall else 2), pts.size() - 1)
		var p0 := pts[i]
		var p1 := pts[j]
		var segment := WaterBody.new()
		segment.name = "Creek%d_Water_%03d" % [index, i]
		add_child(segment)
		var length := Vector2(p1.x - p0.x, p1.z - p0.z).length()
		segment.setup(half_width * 1.3, (p0.y + p1.y) * 0.5 + 0.03, length + 1.0)
		segment.position = Vector3((p0.x + p1.x) * 0.5, 0.0, (p0.z + p1.z) * 0.5)
		segment.rotation.y = atan2(p1.x - p0.x, p1.z - p0.z)
		i = j


func _build_lake(material: ShaderMaterial) -> void:
	for i in LAKES.size():
		_build_one_lake(i, LAKES[i], material)


## A lake's surface and its water volume. A lake in the cold north is frozen: an ice sheet you can walk on.
func _build_one_lake(index: int, lk: Vector4, material: ShaderMaterial) -> void:
	const SEGMENTS := 64
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(lk.x, WATER_LEVEL + 0.025, lk.y)
	for i in SEGMENTS:
		var a0 := TAU * float(i) / SEGMENTS
		var a1 := TAU * float(i + 1) / SEGMENTS
		var p0 := Vector3(lk.x + cos(a0) * lk.z, WATER_LEVEL + 0.025, lk.y + sin(a0) * lk.w)
		var p1 := Vector3(lk.x + cos(a1) * lk.z, WATER_LEVEL + 0.025, lk.y + sin(a1) * lk.w)
		for p: Vector3 in [center, p0, p1]:
			st.set_normal(Vector3.UP)
			st.set_color(_water_color(0.35, Vector2.ZERO, 0.08))
			st.set_uv(Vector2(p.x / 18.0, p.z / 18.0))
			st.add_vertex(p)
	var surface := MeshInstance3D.new()
	surface.add_to_group("far_scenery")
	surface.name = "SouthernLake_Surface" if index == 0 else "Lake%d_Surface" % index
	surface.mesh = st.commit()
	surface.material_override = material
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(surface)
	var lake := WaterBody.new()
	lake.name = "LakeWater" if index == 0 else "Lake%dWater" % index
	add_child(lake)
	lake.setup_ellipse(lk.z, lk.w, WATER_LEVEL)
	lake.position = Vector3(lk.x, 0.0, lk.y)
	if cold_at(lk.x, lk.y) > 0.5:
		_add_ice(surface.mesh, "Lake%d_Ice" % index)


## Walkable ice over frozen water: a static body on the surface mesh (the water shader draws it as ice there).
func _add_ice(mesh: Mesh, ice_name: String) -> void:
	var body := StaticBody3D.new()
	body.name = ice_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("terrain")
	body.add_to_group("ice")
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	Graybox.add_shape(body, shape)
	add_child(body)


func _build_water_channel(channel_name: String, start_z: float, end_z: float, step: float,
		half_width: float, center_x: Callable, material: ShaderMaterial, interactable: bool, rapids: Vector4) -> void:
	var sections := maxi(2, ceili((end_z - start_z) / step))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var section_length := (end_z - start_z) / sections
	var ice_start := start_z + ceilf(rapids.z * 2.0 / section_length) * section_length
	var bend: RiverBend = bends.get(channel_name)
	var last_row := 0
	var last_count := 0
	var next_row := 0
	# Extend the first cross-section under the banks around the rounded head of the baked river.
	var rows := PackedFloat32Array([-1.0])
	for section in sections + 1:
		var at := start_z + section * section_length
		var steps := 1
		if bend and absf(at - bend.middle) < bend.span + section_length:
			steps = 12 if bend.near_rocks(at + section_length * 0.5, 20.0) else 3
		for sub in steps:
			rows.append(section + float(sub) / steps)
	for i in rows:
		var z := lerpf(start_z, end_z, maxf(i, 0.0) / sections)
		var prev_z := maxf(start_z, z - 1.0)
		var next_z := minf(end_z, z + 1.0)
		var center := float(center_x.call(z))
		var tangent := Vector2(float(center_x.call(next_z)) - float(center_x.call(prev_z)), next_z - prev_z).normalized()
		var side := Vector2(tangent.y, -tangent.x)
		var upstream := -tangent * half_width if i < 0 else Vector2.ZERO
		var spd := clampf(0.32 + (24.0 - half_width) * 0.018, 0.28, 0.85)
		var detailed := bend != null and absf(z - bend.middle) < bend.span
		var count := 2
		if detailed:
			count = 41 if bend.near_rocks(z, 13.0) else 9
		for j in count:
			var edge := 2.0 * j / (count - 1) - 1.0
			var p: Vector2 = Vector2(center, z) + side * half_width * edge + upstream
			st.set_normal(Vector3.UP)
			var color := _water_color(0.0, tangent, spd)
			var detail := Vector2.ZERO
			if detailed:
				var velocity := water_current(p.x, p.y)
				detail.x = bend.weight(p.y)
				detail.y = bend.foam(p.x - float(center_x.call(p.y)), p.y)
				color = _water_color(0.0, velocity, lerpf(spd, velocity.length() / 2.0, detail.x))
			st.set_uv2(detail)
			st.set_color(color)
			st.set_uv(Vector2(z / 18.0, edge * 0.5 + 0.5))
			st.add_vertex(Vector3(p.x, WATER_LEVEL + 0.025, p.y))
		# Join unequal row lengths at the two ends without cracks.
		if last_count:
			var a := 0
			var b := 0
			while a < last_count - 1 or b < count - 1:
				st.add_index(last_row + a)
				if (a + 1) * (count - 1) <= (b + 1) * (last_count - 1):
					a += 1
					st.add_index(last_row + a)
					st.add_index(next_row + b)
				else:
					st.add_index(next_row + b + 1)
					st.add_index(next_row + b)
					b += 1
		last_count = count
		last_row = next_row
		next_row += count
	var surface := MeshInstance3D.new()
	surface.add_to_group("far_scenery")
	surface.name = "%s_Surface" % channel_name
	surface.mesh = st.commit()
	surface.material_override = material
	surface.set_instance_shader_parameter("rapids", rapids)
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.set_instance_shader_parameter("ice_start", ice_start)
	add_child(surface)
	# in the cold north the river is frozen over: walkable ice along that stretch
	var ice := SurfaceTool.new()
	ice.begin(Mesh.PRIMITIVE_TRIANGLES)
	var frozen := 0
	for i in sections:
		var za := lerpf(start_z, end_z, float(i) / sections)
		var zb := lerpf(start_z, end_z, float(i + 1) / sections)
		if i < roundi((ice_start - start_z) / section_length):
			continue  # turbulent plunge pool stays open
		if cold_at(float(center_x.call(za)), za) < 0.5 or cold_at(float(center_x.call(zb)), zb) < 0.5:
			continue
		var quad: Array[Vector3] = []
		for z: float in [za, zb]:
			var c := float(center_x.call(z))
			var tg := Vector2(float(center_x.call(z + 1.0)) - float(center_x.call(z - 1.0)), 2.0).normalized()
			var sd := Vector2(tg.y, -tg.x)
			for edge: float in [-1.0, 1.0]:
				var p: Vector2 = Vector2(c, z) + sd * half_width * edge
				quad.append(Vector3(p.x, WATER_LEVEL + 0.025, p.y))
		for v: Vector3 in [quad[0], quad[1], quad[2], quad[1], quad[3], quad[2]]:
			ice.set_normal(Vector3.UP)
			ice.add_vertex(v)
		frozen += 1
	if frozen > 0:
		_add_ice(ice.commit(), "%s_Ice" % channel_name)
	if not interactable:
		return
	var main_water_index := floori(sections * 0.5)
	for i in sections:
		var z0 := lerpf(start_z, end_z, float(i) / sections)
		var z1 := lerpf(start_z, end_z, float(i + 1) / sections)
		var x0 := float(center_x.call(z0))
		var x1 := float(center_x.call(z1))
		var segment := WaterBody.new()
		segment.name = "Water" if channel_name == "MainRiver" and i == main_water_index else "%s_Water_%02d" % [channel_name, i]
		add_child(segment)
		segment.setup(half_width * 2.0, WATER_LEVEL, z1 - z0 + 2.0)
		segment.position = Vector3((x0 + x1) * 0.5, 0.0, (z0 + z1) * 0.5)
		segment.rotation.y = atan2(x1 - x0, z1 - z0)


func _build_bounds() -> void:
	var walls := StaticBody3D.new()
	walls.name = "Bounds"
	walls.collision_layer = 1
	# East and west, north and south: the four walls of the square valley.
	var lim_x := PLAYABLE_X + 14.0
	var lim_z := PLAYABLE_Z + 14.0
	Graybox.add_shape(walls, Graybox.box_shape(Vector3(1, 80, SIZE)), Vector3(lim_x, 20, 0))
	Graybox.add_shape(walls, Graybox.box_shape(Vector3(1, 80, SIZE)), Vector3(-lim_x, 20, 0))
	Graybox.add_shape(walls, Graybox.box_shape(Vector3(SIZE, 80, 1)), Vector3(0, 20, lim_z))
	Graybox.add_shape(walls, Graybox.box_shape(Vector3(SIZE, 80, 1)), Vector3(0, 20, -lim_z))
	add_child(walls)


# ---------------------------------------------------------------- scatter

func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / 6.0), floori(z / 6.0))


## `built` false leaves out what the player has built, so a chunk's own sequence does not depend on his houses.
func is_scatter_site_free(x: float, z: float, r: float, built := true) -> bool:
	if blocks_flora(x, z) if built else _floor_over(x, z, false):
		return false
	var c := _cell(x, z)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for o: Vector3 in _occupied.get(c + Vector2i(dx, dz), []):
				if Vector2(x, z).distance_to(Vector2(o.x, o.y)) < r + o.z:
					return false
	return true


func _occupy(x: float, z: float, r: float) -> void:
	var c := _cell(x, z)
	if not _occupied.has(c):
		_occupied[c] = []
	_occupied[c].append(Vector3(x, z, r))


func _spawn_node(kind: StringName, x: float, z: float, s: float = 1.0) -> ResourceNode:
	var id := "%s_%03d" % [kind, _count_kind(kind)]
	var n: ResourceNode = TreeNode.new() if String(kind).begins_with("tree") else ResourceNode.new()
	n.setup(id, kind, s, _rng.randf() * TAU)
	n.position = ground_point(x, z)
	if kind not in [&"stones", &"sticks"]:
		n.position.y -= 0.05
	nodes_root.add_child(n)
	_nodes[id] = n
	return n


func spawn_region_resource(root: Node3D, id: String, kind: StringName, at: Vector2,
		size_scale: float, yaw: float, species: StringName = &"") -> bool:
	if _nodes.has(id):
		(_nodes[id] as ResourceNode).reparent(root)
		return false
	var n: ResourceNode
	if species != &"":
		var trunk := TreeNode.new()
		trunk.species = species
		n = trunk
	else:
		n = ResourceNode.new()
	n.setup(id, kind, size_scale, yaw)
	if species == &"spruce" and ForestWorld.tundra_at(at.x, at.y) > 0.45:
		var lean := 0.16 + float(absi(hash(id + "lean")) % 100) / 100.0 * 0.26
		n.set_lean(lean, float(absi(hash(id + "axis")) % 628) / 100.0)
	n.position = ground_point(at.x, at.y)
	_register_resource(root, n)
	return true


func spawn_scattered_resource(root: Node3D, id: String, kind: StringName, mesh: Mesh, xf: Transform3D) -> void:
	# Chunks rebuild from the same seed. A bush or shrub that was cleared for a floor must not
	# be planted again the next time the player walks back.
	if kind in [&"bush", &"shrub", &"wild_grass"] and blocks_flora(xf.origin.x, xf.origin.z):
		return
	var n := ResourceNode.new()
	n.setup_scattered(id, kind, mesh, xf)
	_register_resource(root, n)


func _register_resource(root: Node3D, n: ResourceNode) -> void:
	var id := n.node_id
	root.add_child(n)
	_nodes[id] = n
	if _pending_region_states.has(id):
		n.load_state(_pending_region_states[id])
		_pending_region_states.erase(id)


## A floor bush parked as a MultiMesh instance. Its gather state stays here so it still regrows,
## and the next time the player walks up the real node comes back with that state.
func scattered_state(id: String) -> Dictionary:
	return _pending_region_states.get(id, {})


## A persistent node that streams in with its region (a cave's finds): it takes the state the save left for it.
## Its id must begin with "region_", so apply_save keeps that state while the node is not loaded.
func register_streamed(n: Node) -> void:
	var id: String = n.get_save_id()
	_nodes[id] = n
	if _pending_region_states.has(id):
		n.load_state(_pending_region_states[id])
		_pending_region_states.erase(id)


## The region streams out: park the node's state until it comes back.
func shelve_streamed(n: Node) -> void:
	var id: String = n.get_save_id()
	if n.is_modified():
		_pending_region_states[id] = n.save_state()
	if _nodes.get(id) == n:
		_nodes.erase(id)


func resource_by_id(id: String) -> ResourceNode:
	var n: Variant = _nodes.get(id)
	if n is ResourceNode and is_instance_valid(n):
		return n
	return null


func shelve_scattered(n: ResourceNode) -> void:
	if n.is_modified():
		_pending_region_states[n.node_id] = n.save_state()
	else:
		_pending_region_states.erase(n.node_id)
	_nodes.erase(n.node_id)
	n.visible = false
	n.queue_free()


func unload_region_resources(root: Node3D) -> void:
	for child in root.get_children():
		if child is ResourceNode:
			if child.is_in_group("scattered_resource"):
				if child.is_modified():
					_pending_region_states[child.node_id] = child.save_state()
				_nodes.erase(child.node_id)
				continue
			if child.is_modified():
				# Keep felling, branch drops and regrowth running outside the loaded area.
				child.reparent(nodes_root)
			else:
				_nodes.erase(child.node_id)


var _kind_counts: Dictionary = {}


func _count_kind(kind: StringName) -> int:
	var c: int = _kind_counts.get(kind, 0)
	_kind_counts[kind] = c + 1
	return c


## Gives every newly added mesh under the world a view distance, unless it already has one or belongs to the
## far scenery (group "far_scenery": terrain, water, mountains, distant forest, sky).
func _limit_view_distance(n: Node) -> void:
	var g := n as GeometryInstance3D
	if g == null or g.visibility_range_end > 0.0 or not is_ancestor_of(g):
		return
	var p: Node = g
	while p != null and p != self:
		if p.is_in_group("far_scenery"):
			return
		p = p.get_parent()
	g.visibility_range_end = PROP_VIEW_DIST
	g.visibility_range_end_margin = 60.0


## every: spawn only each n-th placed site (the others are still drawn and occupied, so the seeded sequence of
## everything scattered after it, and its save ids, stay where they were).
func _scatter_kind(kind: StringName, count: int, radius: float, accept: Callable, attempts_per: int = 12, every: int = 1) -> void:
	var placed := 0
	var attempts := 0
	while placed < count and attempts < count * attempts_per:
		attempts += 1
		# The hand-authored tutorial valley remains resource-rich; remote regions
		# receive their own biome resources as those systems are added.
		var x := _rng.randf_range(SPAWN.x - 245.0, SPAWN.x + 245.0)
		var z := _rng.randf_range(SPAWN.y - 245.0, SPAWN.y + 245.0)
		var h := height_at(x, z)
		if h < 0.6 or normal_at(x, z).y < 0.84 or creek_distance(x, z) < 5.0:
			continue
		if not accept.call(x, z, h) or not is_scatter_site_free(x, z, radius):
			continue
		_occupy(x, z, radius)
		var sc := _rng.randf_range(0.85, 1.2)
		if placed % every == 0:
			_spawn_node(kind, x, z, sc)
		placed += 1


## A surface find on the camp's side of the river. Tries the asked spot, then neighbouring dry gravel.
func _lay_find(kind: StringName, z_off: float, from_water: float) -> bool:
	for dz: float in [0.0, 5.0, -5.0, 11.0, -11.0, 18.0, -18.0]:
		var z := SPAWN.y + z_off + dz
		var rx := river_x(z)
		var side := signf(SPAWN.x - rx)
		if side == 0.0:
			side = 1.0
		for dist: float in [from_water, from_water + 6.0, from_water + 12.0, from_water + 20.0]:
			var x := rx + side * dist
			if not in_playable(x, z) or height_at(x, z) < 0.6 or normal_at(x, z).y < 0.68:
				continue
			if in_cave_cut(x, z, 2.0) or not is_scatter_site_free(x, z, 1.1):
				continue
			_occupy(x, z, 1.4)
			_spawn_node(kind, x, z, _rng.randf_range(0.9, 1.15))
			return true
	return false


func _scatter() -> void:
	# Guaranteed starter resources around the spawn clearing (first 5-minute loop).
	var starters := [
		[&"sticks", 5.0, 3.5], [&"sticks", -6.0, 4.5], [&"sticks", 2.0, -8.0],
		[&"stones", 3.5, -5.5], [&"stones", -4.0, -7.0],
		[&"bush", -8.0, -4.0], [&"bush", 9.0, -3.0], [&"bush", -3.0, 10.0],
		[&"rock", -13.0, 9.0], [&"mushroom", 11.0, 8.0],
	]
	for s: Array in starters:
		_occupy(SPAWN.x + s[1], SPAWN.y + s[2], 1.5)
		_spawn_node(s[0], SPAWN.x + s[1], SPAWN.y + s[2])
	# Flint on the bank of the river nearest to spawn (the Temperate Valley's river on C3), on the camp's side.
	var near_river: Dictionary = Layout.data.rivers[0]
	for river: Dictionary in Layout.data.rivers:
		if absf(Layout.river_x(river, SPAWN.y) - SPAWN.x) < absf(Layout.river_x(near_river, SPAWN.y) - SPAWN.x):
			near_river = river
	for dz: float in [-6.0, 14.0]:
		var z := SPAWN.y + dz
		var rx := Layout.river_x(near_river, z)
		var side := signf(SPAWN.x - rx)
		var x := rx + side * 14.0  # on the dry bank: the waterline wanders 4-18 m from the channel centre
		while height_at(x, z) < 0.6 and absf(x - rx) < 30.0:
			x += side
		_occupy(x, z, 2.0)
		_spawn_node(&"flint", x, z)

	var away_from_spawn := func(x: float, z: float, _h: float) -> bool:
		return Vector2(x, z).distance_to(SPAWN) > 11.0 and Vector2(x, z).distance_to(OLD_CAMP) > 9.0
	var anywhere := func(x: float, z: float, _h: float) -> bool:
		return Vector2(x, z).distance_to(OLD_CAMP) > 7.0
	var on_bank := func(x: float, z: float, _h: float) -> bool:
		var d := river_distance(x, z)
		return d > 6.0 and d < 18.0
	_scatter_kind(&"tree_pine", 190, 2.2, away_from_spawn)
	_scatter_kind(&"tree_birch", 80, 2.0, func(x: float, z: float, h: float) -> bool:
		return away_from_spawn.call(x, z, h) and river_distance(x, z) < 45.0)
	_scatter_kind(&"rock", 16, 2.5, anywhere)
	_scatter_kind(&"flint", 10, 2.0, on_bank)
	_scatter_kind(&"bush", 70, 1.4, anywhere, 12, 3)  # a third of them: the valley was a hedge of berry bushes
	_scatter_kind(&"sticks", 50, 1.0, anywhere)
	_scatter_kind(&"stones", 40, 1.0, anywhere)
	_scatter_kind(&"mushroom", 30, 0.6, anywhere)
	# In sight when a new player faces east. Append after the seeded scatter for save stability.
	_spawn_node(&"sticks", SPAWN.x + (2), SPAWN.y + (0.75))
	_spawn_node(&"stones", SPAWN.x + (2.1), SPAWN.y + (-0.75))
	# Wild food and fibre plants (farming update). Appended after everything above so older save ids stay put.
	var meadow := func(x: float, z: float, h: float) -> bool:
		return anywhere.call(x, z, h) and river_distance(x, z) > 25.0
	var wet_bank := func(x: float, z: float, _h: float) -> bool:
		var d := river_distance(x, z)
		return d > 9.0 and d < 26.0
	_scatter_kind(&"wild_grain", 18, 1.2, meadow)
	_scatter_kind(&"wild_carrot", 14, 1.0, meadow)
	_scatter_kind(&"herbs", 16, 0.9, anywhere)
	_scatter_kind(&"flax", 12, 1.1, meadow)
	_scatter_kind(&"hazel", 12, 1.6, away_from_spawn)
	# a few gatherable reed clumps on the bank, not a hedge (the grass cards no longer fake one)
	_scatter_kind(&"reeds", 7, 1.0, wet_bank, 60)
	_scatter_kind(&"clay", 8, 1.2, wet_bank, 80)
	# A few right by the start so the first loop shows them.
	_spawn_node(&"wild_grain", SPAWN.x + (-6.5), SPAWN.y + (9))
	_spawn_node(&"herbs", SPAWN.x + (7.5), SPAWN.y + (10.5))
	# Dry twig bushes (sticks without hunting through the grass, as Far Cry Primal's wood bushes). Appended last so
	# older save ids stay put; a few in sight of the start.
	for offset: Vector2 in [Vector2(6.5, -3.0), Vector2(-7.5, 1.5), Vector2(1.0, 8.5), Vector2(-2.5, -9.5)]:
		var at := SPAWN + offset
		if is_scatter_site_free(at.x, at.y, 1.2):
			_occupy(at.x, at.y, 1.2)
			_spawn_node(&"deadwood", at.x, at.y, _rng.randf_range(0.9, 1.1))
	_scatter_kind(&"deadwood", 120, 1.3, anywhere)
	# Surface finds in the starter valley: lumps and nuggets on the bank, picked up by hand. Appended last so
	# older save ids stay put. The wider wilds place more of these per chunk (Vegetation._place_minerals).
	var walked := func(x: float, z: float, _h: float) -> bool:
		return Vector2(x, z).distance_to(SPAWN) > 35.0 and Vector2(x, z).distance_to(OLD_CAMP) > 9.0
	for row: Array in [
		[&"coal_seam", 22.0, 13.0], [&"coal_seam", -20.0, 16.0],
		[&"copper_nugget", 36.0, 18.0], [&"gold_nugget", -8.0, 20.0],
		[&"silver_flake", 52.0, 26.0], [&"diamond_crystal", -48.0, 30.0],
	]:
		if not _lay_find(StringName(row[0]), float(row[1]), float(row[2])):
			_lay_find(StringName(row[0]), float(row[1]) + 9.0, float(row[2]) + 4.0)
	_scatter_kind(&"coal_seam", 4, 1.4, on_bank, 36)
	_scatter_kind(&"copper_nugget", 3, 1.4, walked, 40)
	_scatter_kind(&"gold_nugget", 3, 1.3, walked, 40)
	_scatter_kind(&"silver_flake", 1, 1.3, walked, 48)
	_scatter_kind(&"diamond_crystal", 1, 1.2, walked, 60)
	# The random bank scatter almost never lands on the narrow river strip, so the valley kept only the two
	# starter veins. Walk the camp bank and set the rest. Appended last so older save ids stay put.
	_lay_valley_flint()


## Extra flint on the dry camp bank of the river nearest spawn. The two starter veins stay where they were.
func _lay_valley_flint() -> void:
	var near_river: Dictionary = Layout.data.rivers[0]
	for river: Dictionary in Layout.data.rivers:
		if absf(Layout.river_x(river, SPAWN.y) - SPAWN.x) < absf(Layout.river_x(near_river, SPAWN.y) - SPAWN.x):
			near_river = river
	var placed := 0
	for zi in range(-180, 181, 28):
		if placed >= 10:
			break
		if absi(zi + 6) < 10 or absi(zi - 14) < 10:
			continue
		var z := SPAWN.y + float(zi)
		var rx := Layout.river_x(near_river, z)
		var side := signf(SPAWN.x - rx)
		if side == 0.0:
			side = -1.0
		for dist: float in [14.0, 16.0, 18.0, 20.0, 22.0, 26.0, 30.0]:
			var x := rx + side * dist
			if not in_playable(x, z) or height_at(x, z) < 0.6 or normal_at(x, z).y < 0.84:
				continue
			if river_distance(x, z) < 8.0 or creek_distance(x, z) < 5.0 or in_cave_cut(x, z, 2.0):
				continue
			if not is_scatter_site_free(x, z, 2.0):
				continue
			_occupy(x, z, 2.0)
			_spawn_node(&"flint", x, z)
			placed += 1
			break


var _wetness := -1.0

func set_ground_wetness(v: float) -> void:
	if absf(v - _wetness) < 0.004 or _terrain_mat == null:
		return
	_wetness = v
	_terrain_mat.set_shader_parameter("rain_wetness", v)


## Forest density mask (0 clearing … 1 dense forest) from tree positions; drives terrain layers
## (needles vs grass) and decorative scatter.
func _build_forest_mask() -> void:
	const RES := 512  # ~16 m texels over the 8 km map
	const CANOPY_RADIUS := 5.0
	const COVER_PER_TREE := PI * CANOPY_RADIUS * CANOPY_RADIUS / ((SIZE / RES) * (SIZE / RES))
	var acc := PackedFloat32Array()
	acc.resize(RES * RES)
	for n: Node in _nodes.values():
		if not (n is ResourceNode and String((n as ResourceNode).kind).begins_with("tree")):
			continue
		var p := (n as Node3D).position
		# Distribute canopy area in square metres over the nearest texel centres.
		var uv := (Vector2(p.x, p.z) / SIZE + Vector2(0.5, 0.5)) * RES - Vector2(0.5, 0.5)
		for dy in 2:
			for dx in 2:
				var x := floori(uv.x) + dx
				var y := floori(uv.y) + dy
				if x < 0 or y < 0 or x >= RES or y >= RES:
					continue
				acc[y * RES + x] += COVER_PER_TREE * (1.0 - absf(uv.x - x)) * (1.0 - absf(uv.y - y))
	forest_mask = Image.create(RES, RES, false, Image.FORMAT_L8)
	for y in RES:
		for x in RES:
			var wx := (float(x) / RES - 0.5) * SIZE
			var wz := (float(y) / RES - 0.5) * SIZE
			var blend := _region_blend(wx, wz)
			var base := lerpf(_forest_density(blend[1], wx, wz), _forest_density(blend[0], wx, wz), blend[2])
			var clearing := 1.0 - smoothstep(190.0, 390.0, Vector2(wx, wz).distance_to(SPAWN))
			var value := lerpf(base, minf(base, 0.08), clearing)
			forest_mask.set_pixel(x, y, Color(clampf(maxf(value, acc[y * RES + x]), 0.0, 1.0), 0, 0))
	_terrain_mat.set_shader_parameter("forest_mask", ImageTexture.create_from_image(forest_mask))


func _build_biome_tint() -> Image:
	const RES := 256
	var img := Image.create(RES, RES, false, Image.FORMAT_RGB8)
	var colors := {
		&"aruun": Color(0.99, 1.0, 0.97),
		&"varkai": Color(1.0, 0.98, 0.93),
		&"meyra": Color(0.96, 0.99, 0.96),
		&"kharum": Color(0.96, 0.98, 1.0),
		&"ossara": Color(1.0, 0.98, 0.94),
		&"tavren": Color(0.95, 0.99, 0.94),
		&"tundra": Color(0.98, 0.99, 1.0),
		&"sakhal": Color(0.97, 0.99, 1.02),
		&"ilmar": Color(1.03, 0.97, 0.92),
		&"steppe": Color(1.04, 1.0, 0.9),
		&"canyon": Color(1.03, 0.96, 0.92),
		&"swamp": Color(0.94, 0.98, 0.93),
	}
	for y in RES:
		for x in RES:
			var wx := (float(x) / RES - 0.5) * SIZE
			var wz := (float(y) / RES - 0.5) * SIZE
			var blend := _region_blend(wx, wz)
			var tint: Color = colors[blend[1]].lerp(colors[blend[0]], blend[2])
			img.set_pixel(x, y, tint)
	return img


func _forest_density(region: StringName, x: float, z: float) -> float:
	match region:
		&"tavren": return 0.88
		&"kharum": return 0.22
		&"ossara": return 0.06
		&"meyra": return 0.48 if river_distance(x, z) < 720.0 else 0.20
		&"varkai": return 0.12
		&"tundra": return 0.10
		&"sakhal": return 0.8
		&"ilmar": return 0.15
		_: return 0.26


## Volcanic glass on the way up to the Stone Spine, along its crest and on a few far slopes. The first two lie on the
## rise east of the camp. Own RNG and ids, and nothing is marked occupied: every other generated node stays where it was.
const OBSIDIAN_SITES: Array[Vector2] = [
	Vector2(-2850.0, -760.0), Vector2(-2800.0, -300.0), Vector2(-2150.0, -1250.0), Vector2(-2100.0, -300.0),
	Vector2(-1400.0, -1100.0), Vector2(-1000.0, -1800.0), Vector2(-740.0, -1790.0), Vector2(-1017.0, 494.0),
	Vector2(200.0, -2700.0), Vector2(3000.0, -900.0), Vector2(3050.0, 2400.0),
]


func _place_obsidian() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 7411
	var n := 0
	for site: Vector2 in OBSIDIAN_SITES:
		var placed: Array[Vector2] = []
		for _attempt in 60:
			var at := site + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 50.0)
			var size := rng.randf_range(0.9, 1.25)
			var yaw := rng.randf() * TAU
			if placed.size() >= 2 or not _obsidian_ground(at, placed):
				continue
			placed.append(at)
			spawn_region_resource(nodes_root, "obsidian_%03d" % n, &"obsidian", at, size, yaw)
			n += 1


func _obsidian_ground(at: Vector2, placed: Array[Vector2]) -> bool:
	if not in_playable(at.x, at.y) or height_at(at.x, at.y) < 2.0 or normal_at(at.x, at.y).y < 0.78:
		return false
	for other: Vector2 in placed:
		if at.distance_to(other) < 5.0:
			return false
	return water_distance(at.x, at.y) > 10.0 and not in_cave_cut(at.x, at.y, 4.0) and is_scatter_site_free(at.x, at.y, 1.6)


# ---------------------------------------------------------------- POIs

## Skeletons, totems, standing stones and hunters' camps across the wilds (Landmarks), clear of the start, the
## clans' camps and the regional bases.
func _build_landmarks() -> void:
	var avoid: Array[Vector2] = [SPAWN, OLD_CAMP]
	for c: Vector2 in _camp_sites:
		avoid.append(c)
	for b: Dictionary in Camps.REGIONAL_BASES.values() + Camps.RUINS.values():
		avoid.append(Vector2(float(b.camp[0]), float(b.camp[1])))
	landmarks = Landmarks.new()
	landmarks.name = "Landmarks"
	add_child(landmarks)
	landmarks.build(self, avoid)

func _build_pois() -> void:
	# Abandoned camp above the river: a collapsed lean-to and a cold hearth, with a cache.
	# The same ruin the landmarks use, so the poles, hide and stone ring sit on the ground
	# instead of a pile of oversized boxes.
	var camp := Node3D.new()
	camp.name = "POI_OldCamp"
	camp.position = ground_point(OLD_CAMP.x, OLD_CAMP.y)
	add_child(camp)
	_occupy(OLD_CAMP.x, OLD_CAMP.y, 7.0)
	var marks := Landmarks.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 19
	var acc := BuildingVisuals.Acc.new()
	marks._old_camp(acc, rng, camp, false)
	marks.free()
	acc.commit(camp)
	var stash := Stash.new()
	stash.name = "Stash"
	stash.position = Vector3(-1.2, 0.0, -0.4)
	camp.add_child(stash)
	_nodes[stash.save_id] = stash
	var hearth_stones: Array[Mesh] = []
	for path: String in AssetLib.ROCKS[&"small"]:
		hearth_stones.append(AssetLib.mesh(path))
	var hearth := Vector3(0.6, 0.0, 1.2)
	for i in 6:
		var mesh: Mesh = hearth_stones[i % hearth_stones.size()]
		var a := TAU * i / 6.0
		var scale := 1.05
		var lift := -mesh.get_aabb().position.y * scale
		var pos := hearth + Vector3(cos(a) * 1.15, lift, sin(a) * 1.15)
		var xf := Transform3D(Basis(Vector3.UP, a).scaled(Vector3.ONE * scale), pos)
		spawn_scattered_resource(camp, "old_camp_stone_%d" % i, &"loose_stone", mesh, xf)

	# Fresh kill on the near river bank.
	var cz := SPAWN.y + 26.0
	var cx := river_x(cz) - 10.0
	var carcass := Carcass.new()
	carcass.name = "POI_Carcass"
	carcass.position = ground_point(cx, cz)
	carcass.rotation.y = 0.7
	add_child(carcass)
	_occupy(cx, cz, 3.0)
	_nodes[carcass.save_id] = carcass


# ---------------------------------------------------------------- gameplay queries

func spawn_position() -> Vector3:
	return ground_point(SPAWN.x, SPAWN.y) + Vector3(0, 0.2, 0)


func ambient_temperature_at(pos: Vector3) -> float:
	var t := day_night.ambient_temperature()
	# climate bands: the tundra is ~10 °C colder (taiga a little), the southern jungle ~8 °C warmer
	t += 8.0 * jungle_at(pos.x, pos.z) - 10.0 * tundra_at(pos.x, pos.z) - 3.0 * (1.0 - smoothstep(-1200.0, -800.0, pos.z))
	t -= 16.0 * taiga_at(pos.x, pos.z)
	if cave_system:
		var ct := cave_system.temperature_at(pos + Vector3.UP * 0.9, t + (weather.temp_offset if weather else 0.0))
		if not is_nan(ct):  # under the hill: the rock's steady cold, no wind
			return ct - (4.0 if submersion_depth(pos) > 0.3 else 0.0)
	if weather:
		t += weather.temp_offset + weather.wind_chill_at(pos)
	if submersion_depth(pos) > 0.3:
		t -= 4.0
	return t


func get_warmth_at(pos: Vector3) -> float:
	var w := 0.0
	for c: Campfire in get_tree().get_nodes_in_group("campfire"):
		w += c.warmth_at(pos)
	return minf(w, 26.0)


const STATION_PIECES: Array[StringName] = [&"drying_rack", &"smoker", &"workbench", &"tanning_rack", &"kiln"]


func get_stations_near(pos: Vector3) -> Array:
	var out: Array = []
	for c: Campfire in get_tree().get_nodes_in_group("campfire"):
		if c.is_crafting_station() and c.global_position.distance_to(pos) <= Campfire.STATION_RADIUS:
			out.append(&"campfire")
			break
	for p: BuildingPiece in pieces_near(pos, Campfire.STATION_RADIUS):
		if p.built and p.piece_id in STATION_PIECES and not out.has(p.piece_id):
			out.append(p.piece_id)
	return out


func mark_day(id: String) -> void:
	if id in days_done:
		return
	days_done.append(id)
	var label := "DAY_%s" % id.to_upper()
	if id in WEEK_STEPS:
		label = "WEEK_%s" % id.to_upper()
	elif id in HOLD_STEPS:
		label = "HOLD_%s" % id.to_upper()
	Events.notify.emit("%s  ·  %s" % [Loc.t("DAY_DONE"), Loc.t(label)], &"good")
	match id:
		"cure": add_journal("JOURNAL_CURE")
		"fish": add_journal("JOURNAL_FISH")
		"plant": add_journal("JOURNAL_PLANT")
		"sleep": add_journal("JOURNAL_SLEEP")
		"return": add_journal("JOURNAL_RETURN")


func week_done() -> bool:
	for id: String in WEEK_STEPS:
		if not days_done.has(id):
			return false
	return true


func first_days_done() -> bool:
	for id: String in ["gather", "knife", "fire", "skin", "shelter"]:
		if not days_done.has(id):
			return false
	return true


## A fire the player laid, or the roof they raised. Clan camps do not count.
func player_home() -> Vector3:
	var origin := (player as Node3D).global_position if player is Node3D else Vector3(SPAWN.x, 0.0, SPAWN.y)
	var best := Vector3.INF
	var best_d := INF
	for f: Campfire in get_tree().get_nodes_in_group("campfire"):
		if f.is_lit() and not f.eternal and is_player_structure(f.structure_id):
			var d := f.global_position.distance_squared_to(origin)
			if d < best_d:
				best_d = d
				best = f.global_position
	for p: BuildingPiece in get_tree().get_nodes_in_group("building"):
		if p.built and is_player_structure(p.structure_id) and p.piece_id in [&"hut", &"house", &"longhouse", &"canopy", &"lookout"]:
			var d := p.global_position.distance_squared_to(origin)
			if d < best_d:
				best_d = d
				best = p.global_position
	for n: Node in get_tree().get_nodes_in_group("structure"):
		if str(n.get("structure_type")) == "bed" and is_player_structure(str(n.get("structure_id"))) and n is Node3D:
			var at := (n as Node3D).global_position
			var d := at.distance_squared_to(origin)
			if d < best_d:
				best_d = d
				best = at
	return best


func has_roof_at(pos: Vector3) -> bool:
	if cave_system and cave_system.roofed(pos):
		return true
	for p: BuildingPiece in pieces_near(pos, 8.0):
		if not p.built or not is_player_structure(p.structure_id):
			continue
		var local := p.global_transform.affine_inverse() * pos
		if p.piece_id in [&"hut", &"house", &"longhouse", &"canopy"] and _inside_dwelling(p.piece_id, local + Vector3(0, 0.5, 0)):
			return true
		if p.piece_id == &"lookout" and Vector2(local.x, local.z).length() < 1.8 and local.y > -0.2 and local.y < 7.0:
			return true
	return false


## Second week: walk far enough that the camp is behind you, then come back and find it still there.
func note_return(at: Vector3) -> void:
	if not first_days_done() or days_done.has("return"):
		return
	var home := player_home()
	if home == Vector3.INF:
		return
	var d := Vector2(at.x - home.x, at.z - home.z).length()
	if d > 110.0:
		camp_left = true
	elif camp_left and d < 22.0:
		mark_day("return")


func add_journal(key: String) -> void:
	if key in journal:
		return
	journal.append(key)
	Events.journal_added.emit(key)


func spawn_pickup(stack: ItemStack, pos: Vector3) -> WorldPickup:
	if stack.id == &"log":  # a log is never a pack item: it lies as a real log
		var first: LogPiece = null
		for i in stack.count:
			var l := spawn_log(_scatter_log(pos, i, stack.count))
			if first == null:
				first = l
		return first
	var p := WorldPickup.new()
	p.setup(stack)
	pickups_root.add_child(p)
	p.global_position = pos
	return p


## A whole log on the ground at xform (axis along its basis Y), kept above the ground it lies on.
func spawn_log(xform: Transform3D, species: StringName = &"") -> LogPiece:
	var l := LogPiece.new()
	l.species = species
	l.setup_log(ItemStack.new(&"log", 1), LogPiece.generic_mesh(species), TreeNode.LOG_R, TreeNode.LOG_LEN)
	pickups_root.add_child(l)
	var o := xform.origin
	o.y = maxf(o.y, ground_y(o) + TreeNode.LOG_R + 0.05)
	l.global_transform = Transform3D(xform.basis.orthonormalized(), o)
	return l


## The i-th of n logs dropped around `centre`: lying flat, side by side across the pile.
func _scatter_log(centre: Vector3, i: int, n: int) -> Transform3D:
	var yaw := float(i) * 0.37
	var flat := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI * 0.5)
	var side := (float(i) - float(n - 1) * 0.5) * (TreeNode.LOG_R * 2.3)
	var at := centre + Basis(Vector3.UP, yaw) * Vector3(side, 0.0, 0.0) + Vector3.UP * (0.1 + 0.25 * (i % 2))
	return Transform3D(flat, at)


## Player placement allocates s_<counter>; authored camp and settlement structures use named IDs.
## The same IDs are restored from saves.
static func is_player_structure(id: String) -> bool:
	return id.begins_with("s_") and id.substr(2).is_valid_int()


func spawn_structure(type: StringName, xform: Transform3D, state: Dictionary = {}, id: String = "") -> Node3D:
	if not STRUCTURE_SCRIPTS.has(type):
		push_error("ForestWorld: unknown structure type %s" % type)
		return null
	var s: Node3D = STRUCTURE_SCRIPTS[type].new()
	if type == &"bonfire":
		s.set("structure_type", type)
		s.set("fx_size", 1.7)
	if id == "":
		_structure_counter += 1
		id = "s_%d" % _structure_counter
	s.set("structure_id", id)
	s.name = id
	if s is Campfire and state.has("fx_preset"):
		(s as Campfire).fx_preset = StringName(str(state.fx_preset))
		(s as Campfire).fx_size = float(state.get("fx_size", (s as Campfire).fx_size))
	if s.has_method("pre_setup"):
		s.pre_setup(state)
	structures_root.add_child(s)
	s.global_transform = xform
	if not state.is_empty():
		s.load_state(state)
		if float(state.get("burn_seconds", 0.0)) > 0.0:
			StructureFire.ignite(s, float(state.burn_seconds), float(state.get("burn_duration", StructureFire.LEGACY_DURATION)))
	return s


# ---------------------------------------------------------------- building

func get_piece(id: String) -> BuildingPiece:
	return structures_root.get_node_or_null(id) as BuildingPiece


func pieces_near(pos: Vector3, radius: float) -> Array[BuildingPiece]:
	var out: Array[BuildingPiece] = []
	for p: BuildingPiece in get_tree().get_nodes_in_group("building"):
		if not p.is_queued_for_deletion() and p.global_position.distance_to(pos) <= radius:
			out.append(p)
	return out


## Pieces resting on the given piece.
func dependents_of(piece: BuildingPiece) -> Array[BuildingPiece]:
	var out: Array[BuildingPiece] = []
	for p: BuildingPiece in get_tree().get_nodes_in_group("building"):
		if p != piece and not p.is_queued_for_deletion() and piece.structure_id in p.supported_by:
			out.append(p)
	return out


## Removes a piece. Refund goes to `player` (dismantle) or is dropped as pickups (collapse); logs always fall
## beside the piece as real logs.
## Dependents that lose all support collapse recursively (25 % refund dropped on the ground).
func remove_piece(piece: BuildingPiece, ratio: float, player: Node) -> void:
	if piece.is_queued_for_deletion() or (player != null and not is_player_structure(piece.structure_id)):
		return
	var refund := piece.refund(ratio)
	if piece.storage:
		for i in piece.storage.size:
			var st := piece.storage.get_slot(i)
			if st:
				spawn_pickup(st.copy(), piece.global_position + Vector3(randf() * 0.6 - 0.3, 0.8 + 0.2 * i, randf() * 0.6 - 0.3))
	for id: StringName in refund.keys():
		if id == &"log":
			for i in int(refund[id]):
				spawn_log(_scatter_log(piece.global_position + Vector3(0, 0.6, 0), i, int(refund[id])))
		elif player:
			player.give_item(id, int(refund[id]))
		else:
			spawn_pickup(ItemStack.new(id, int(refund[id])), piece.global_position + Vector3(0, 1.0, 0))
	var was_dismantle := player != null
	Events.toast(Loc.t("MSG_DISMANTLED" if was_dismantle else "MSG_COLLAPSED", {"name": piece.display_name()}),
		&"info" if was_dismantle else &"warn")
	Events.building_removed.emit(piece, was_dismantle)
	piece.remove_from_group("building")
	piece.queue_free()
	for dep in dependents_of(piece):
		dep.supported_by.erase(piece.structure_id)
		if dep.needs_support() and dep.supported_by.is_empty():
			remove_piece(dep, 0.25, null)


var _flora_frame := -1
var _flora_roofs: Array = []
var _flora_dwellings: Array[BuildingPiece] = []
var _flora_cells: Dictionary = {}
const FLORA_CELL := 64.0


func _index_flora(body: Node3D, radius: float, slot: int) -> void:
	var p := body.global_position
	for iz in range(floori((p.z - radius) / FLORA_CELL), floori((p.z + radius) / FLORA_CELL) + 1):
		for ix in range(floori((p.x - radius) / FLORA_CELL), floori((p.x + radius) / FLORA_CELL) + 1):
			var key := Vector2i(ix, iz)
			if not _flora_cells.has(key):
				_flora_cells[key] = [[], []]
			_flora_cells[key][slot].append(body)


func _flora_lists() -> void:
	var frame := Engine.get_process_frames()
	# Rebuilt once a frame. While the world is still being built the lists may be empty: retry then.
	if frame == _flora_frame and not (_flora_roofs.is_empty() and _flora_dwellings.is_empty()):
		return
	_flora_frame = frame
	_flora_cells.clear()
	_flora_roofs.clear()
	for n in get_tree().get_nodes_in_group("roofed"):
		if is_instance_valid(n) and n is Node3D and (n as Node).is_inside_tree():
			_flora_roofs.append(n)
			_index_flora(n, 30.0, 0)
	_flora_dwellings.clear()
	for p: BuildingPiece in get_tree().get_nodes_in_group("building"):
		if p.built and p.is_inside_tree() and (p.piece_class() == "roof" or p.piece_id in [&"hut", &"house", &"longhouse", &"canopy", &"lookout", &"foundation", &"platform"]):
			_flora_dwellings.append(p)
			_index_flora(p, 16.0, 1)


## True when a roofed building covers this ground point. `margin` > 0 shrinks the test (strictly inside);
## a negative margin grows it, so trees and grass stay off the walls as well as the floor.
func _roof_local(body: Node3D, pos: Vector3, margin: float) -> bool:
	var half: Vector2 = body.get_meta("flora_half", Vector2.ZERO)
	if half == Vector2.ZERO:
		return false
	if body.global_position.distance_squared_to(Vector3(pos.x, body.global_position.y, pos.z)) > 900.0:
		return false
	var local := body.global_transform.affine_inverse() * pos
	return absf(local.x) < half.x - margin and absf(local.z) < half.y - margin \
		and local.y > -0.4 and local.y < 12.0


func blocks_flora(x: float, z: float) -> bool:
	return _floor_over(x, z, true)


func _floor_over(x: float, z: float, built: bool) -> bool:
	if not is_inside_tree():
		return false
	_flora_lists()
	var key := Vector2i(floori(x / FLORA_CELL), floori(z / FLORA_CELL))
	if not _flora_cells.has(key):
		return false
	var nearby: Array = _flora_cells[key]
	var pos := Vector3(x, 2.0, z)
	for n in nearby[0]:
		if is_instance_valid(n) and n is Node3D and (n as Node).is_inside_tree() and _roof_local(n, pos, -1.6):
			return true
	for p: BuildingPiece in nearby[1]:
		if not is_instance_valid(p) or not p.is_inside_tree() or (not built and is_player_structure(p.structure_id)):
			continue
		if Vector2(p.global_position.x, p.global_position.z).distance_squared_to(Vector2(x, z)) > 256.0:
			continue
		# A high platform is a ceiling, not this patch of ground. A deck near the dirt owns it.
		if p.piece_id == &"platform":
			var deck_y := p.global_position.y + BuildingVisuals.STORY_DECK
			if deck_y - height_at(x, z) > 2.8:
				continue
		var half := _block_half(p)
		var local := p.global_transform.affine_inverse() * pos
		if absf(local.x) < half.x + 1.6 and absf(local.z) < half.y + 1.6:
			return true
	return false


func _block_half(p: BuildingPiece) -> Vector2:
	if p.piece_class() == "roof":
		return Vector2(BuildingVisuals.ROOF_HALF, BuildingVisuals.ROOF_HALF)
	if p.piece_id == &"foundation" or p.piece_id == &"platform":
		return Vector2(BuildingPiece.GRID, BuildingPiece.GRID) * 0.5
	var fp: Array = p.def.get("footprint", [4.0, 1.0, 4.0])
	return Vector2(float(fp[0]), float(fp[2])) * 0.5


## Flatten the bake under a building. Samples that still shape the interior (one cell past the footprint)
## go to `height`; a short ring outside blends back so the pad is not a cliff.
func level_ground(xform: Transform3D, half: Vector2, height: float) -> void:
	if _bake.size() != BAKE_N * BAKE_N:
		return
	var hard := BAKE_CELL
	var feather := 2.6
	var reach := maxf(half.x, half.y) + hard + feather + BAKE_CELL
	var o := xform.origin
	var ix0 := clampi(int(floor((o.x - reach + HALF) / BAKE_CELL)), 0, BAKE_N - 1)
	var ix1 := clampi(int(ceil((o.x + reach + HALF) / BAKE_CELL)), 0, BAKE_N - 1)
	var iz0 := clampi(int(floor((o.z - reach + HALF) / BAKE_CELL)), 0, BAKE_N - 1)
	var iz1 := clampi(int(ceil((o.z + reach + HALF) / BAKE_CELL)), 0, BAKE_N - 1)
	var inv := xform.affine_inverse()
	var changed := false
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var wx := -HALF + ix * BAKE_CELL
			var wz := -HALF + iz * BAKE_CELL
			var local := inv * Vector3(wx, o.y, wz)
			var dx := maxf(absf(local.x) - half.x, 0.0)
			var dz := maxf(absf(local.z) - half.y, 0.0)
			var dist := Vector2(dx, dz).length()
			if dist >= hard + feather:
				continue
			var target := height if dist <= hard else lerpf(height, _bake[iz * BAKE_N + ix], (dist - hard) / feather)
			var i := iz * BAKE_N + ix
			if absf(_bake[i] - target) > 0.004:
				_bake[i] = target
				changed = true
	if changed:
		_sync_heightmap(o)


func _sync_heightmap(at: Vector3) -> void:
	var body := get_node_or_null("TerrainBody") as StaticBody3D
	if body:
		for c in body.get_children():
			if c is CollisionShape3D and (c as CollisionShape3D).shape is HeightMapShape3D:
				((c as CollisionShape3D).shape as HeightMapShape3D).map_data = _bake.duplicate()
	if terrain_lod:
		terrain_lod.rebuild_around(at)


## Remove plants, trees, animals and people standing on a finished building's footprint.
func clear_life(xform: Transform3D, half: Vector2, top_y: float, min_y: float = -1.0e8, crush: bool = true) -> void:
	var origin := xform.origin
	var reach2 := (half.length() + 1.6) * (half.length() + 1.6)
	var drop: Array[ResourceNode] = []
	for n in _nodes.values():
		if not (n is ResourceNode) or not is_instance_valid(n):
			continue
		var rn := n as ResourceNode
		if rn.is_queued_for_deletion():
			continue
		var p := rn.global_position
		if Vector2(p.x, p.z).distance_squared_to(Vector2(origin.x, origin.z)) > reach2:
			continue
		var local := xform.affine_inverse() * p
		if absf(local.x) <= half.x + 0.45 and absf(local.z) <= half.y + 0.45 and p.y < top_y and p.y >= min_y:
			drop.append(rn)
	for rn in drop:
		_nodes.erase(rn.node_id)
		_pending_region_states.erase(rn.node_id)
		rn.queue_free()
	if crush and is_inside_tree():
		for body in get_tree().get_nodes_in_group("animal"):
			_crush_body(body, xform, half, top_y)
		for body in get_tree().get_nodes_in_group("npc"):
			_crush_body(body, xform, half, top_y)
	var veg := get_node_or_null("Vegetation") as Vegetation
	if veg:
		veg.cull_pad(xform, half, min_y, top_y)


func _crush_body(body: Node, xform: Transform3D, half: Vector2, top_y: float) -> void:
	if not body is Node3D or not is_instance_valid(body):
		return
	var n := body as Node3D
	var p := n.global_position
	var local := xform.affine_inverse() * p
	if absf(local.x) > half.x + 0.35 or absf(local.z) > half.y + 0.35 or p.y > top_y or p.y < xform.origin.y - 1.5:
		return
	if body is Animal and not (body as Animal).is_dead():
		(body as Animal).die(&"building")
	elif body is HumanNPC and not (body as HumanNPC).is_dead():
		(body as HumanNPC).die(false)


## The player is standing in a closed hut, house or hall (not under an open canopy).
func is_indoors(pos: Vector3) -> bool:
	if not is_inside_tree():
		return false
	_flora_lists()
	var cell := Vector2i(floori(pos.x / FLORA_CELL), floori(pos.z / FLORA_CELL))
	if not _flora_cells.has(cell):
		return false
	var nearby: Array = _flora_cells[cell]
	for n in nearby[0]:
		if not is_instance_valid(n) or not (n as Node).is_inside_tree():
			continue
		if bool(n.get_meta("enclosed", false)) and _roof_local(n, pos, 0.2):
			return true
	for p: BuildingPiece in nearby[1]:
		if not is_instance_valid(p) or not p.is_inside_tree():
			continue
		if p.built and p.piece_id in [&"hut", &"house", &"longhouse"]:
			# The body origin sits at the feet, so the floor test has to look a little above them.
			var local := p.global_transform.affine_inverse() * pos
			if _inside_dwelling(p.piece_id, local + Vector3(0, 0.5, 0)):
				return true
	return false


## Extra insulation (°C) from shelters: inside a built dwelling, or on a roofed foundation.
func get_shelter_at(pos: Vector3) -> float:
	var best := 10.0 if is_indoors(pos) else 0.0
	if cave_system:
		best = maxf(best, cave_system.shelter_at(pos + Vector3.UP * 0.9))
	for p: BuildingPiece in pieces_near(pos, 7.0):
		if not p.built:
			continue
		var local := p.global_transform.affine_inverse() * pos
		if _inside_dwelling(p.piece_id, local):
			best = maxf(best, p.shelter_value())
		elif p.piece_id in [&"foundation", &"platform"] and absf(local.x) <= 1.05 and absf(local.z) <= 1.05 \
				and local.y > 0.0 and local.y < BuildingPiece.WALL_H + 0.5:
			var supports := dependents_of(p)
			var walls := 0
			var roofed := false
			var extra := 0.0  # sturdier materials and closed gables keep more warmth in
			var roofs: Array[BuildingPiece] = []
			for sp in supports:
				if sp.built and sp.piece_class() == "wall" and bool(sp.def.get("shelter_wall", true)):
					walls += 1
					extra += sp.warmth()
				for r in dependents_of(sp):
					if r.built and r.piece_class() in ["roof", "story", "stair"] and not r in roofs:
						roofed = true
						roofs.append(r)
			for r in roofs:
				extra += r.warmth()
				for g in dependents_of(r):
					if g.built and g.piece_class() == "gable":
						extra += 0.75
			if roofed:
				# Roof alone shelters a bit; each wall adds more (max with 3+ walls).
				best = maxf(best, 5.0 + 2.0 * mini(walls, 3) + minf(extra, 6.0))
	return best


## True when `local` (piece space) is under a placed hut, house, longhouse or canopy.
func _inside_dwelling(id: StringName, local: Vector3) -> bool:
	if local.y < 0.05:
		return false
	match id:
		&"hut":
			return Vector2(local.x, local.z).length() < 2.15 and local.y < 3.2
		&"house":
			return absf(local.x) < 2.15 and absf(local.z) < 2.8 and local.y < 4.8
		&"longhouse":
			return absf(local.x) < 3.55 and absf(local.z) < 5.0 and local.y < 6.6
		&"canopy":
			return absf(local.x) < 1.9 and absf(local.z) < 2.35 and local.y < 3.15
	return false


## Bulk time skip (sleep): advances the clock and every time-simulated system consistently.
func advance_time(seconds: float) -> void:
	day_night.advance(seconds)
	for n in get_tree().get_nodes_in_group("time_sim"):
		n.simulate(seconds)
	_advance_pending_regrowth(seconds)


func _advance_pending_regrowth(seconds: float) -> void:
	for id: String in _pending_region_states.keys():
		var state: Dictionary = _pending_region_states[id]
		var remaining := float(state.get("g", 0.0))
		if remaining > 0.0:
			if remaining <= seconds:
				_pending_region_states.erase(id) # Fully regrown on next visit.
			else:
				state.g = remaining - seconds


# ---------------------------------------------------------------- persistence

func collect_save() -> Dictionary:
	var nodes := _pending_region_states.duplicate()
	for n in get_tree().get_nodes_in_group("persistent"):
		if n.is_modified():
			nodes[n.get_save_id()] = n.save_state()
	var pickups: Array = []
	for p: WorldPickup in get_tree().get_nodes_in_group("pickup"):
		if not p.is_queued_for_deletion():
			pickups.append(p.to_dict())
	var structures: Array = []
	for s: Node3D in get_tree().get_nodes_in_group("structure"):
		if s.is_queued_for_deletion():
			continue
		var o := s.global_position
		var fire := s.get_node_or_null("StructureFire") as StructureFire
		var state: Dictionary = s.save_state()
		if fire:
			state["burn_seconds"] = fire.seconds_left
			state["burn_duration"] = fire.duration
		structures.append({"type": String(s.get("structure_type")), "id": s.get("structure_id"),
			"pos": [o.x, o.y, o.z], "yaw": s.global_rotation.y, "state": state})
	return {
		"layout_version": Layout.VERSION,
		"divide_revision": Divide.REVISION,
		"northern_range_revision": NorthernRange.REVISION,
		"river_bend_revision": RiverBend.REVISION,
		"snow": snow.save_state() if snow else {},
		"time_hours": day_night.time_hours, "day": day_night.day, "journal": journal.duplicate(),
		"days_done": days_done.duplicate(), "camp_left": camp_left,
		"map_fog": Marshalls.raw_to_base64(map_fog.compress(FileAccess.COMPRESSION_DEFLATE)),
		"waypoint": [] if waypoint == Vector3.INF else [waypoint.x, waypoint.y, waypoint.z],
		"nodes": nodes, "pickups": pickups, "structures": structures, "structure_counter": _structure_counter,
		"regional_bases": Camps.REGIONAL_BASES.keys() if camps else [],
		"city_services": Camps.REGIONAL_BASES.keys() if camps else [],
		"court_services": Camps.Layout.COURTS.keys() if camps else [],
		"weather": weather.save_state(), "carcasses": wildlife.save_state(), "wildlife": wildlife.save_director(),
		"factions": factions.save_state() if factions else {}, "npcs": camps.save_state() if camps else {},
		"caves": cave_system.save_state() if cave_system else {},
		"campaign": campaign.save_state() if campaign else {},
		"missions": missions.save_state() if missions else {},
		"chapter": chapter.save_state() if chapter else {},
		"endings": endings.save_state() if endings else {},
	}


func restored_position(pos: Vector3, data: Dictionary) -> Vector3:
	if int(data.get("divide_revision", 0)) < Divide.REVISION:
		pos = Divide.adjusted(pos)
	if int(data.get("northern_range_revision", 0)) < NorthernRange.REVISION and NorthernRange.inside(pos.x, pos.z):
		pos.y = maxf(pos.y, height_at(pos.x, pos.z))
	if int(data.get("river_bend_revision", 0)) < RiverBend.REVISION and pos.y > -4.0:
		for river: Dictionary in Layout.data.rivers:
			var bend: RiverBend = bends.get(river.name)
			if not bend or pos.z < bend.start_z(river):
				continue
			var width := 24.0 * absf(bend.scale_x)
			if not bend.western and bend.weight(pos.z) > 0.0:
				width = RiverBend.VALLEY_RADIUS
			if absf(pos.x - Layout.river_x(river, pos.z)) < width:
				pos.y = maxf(pos.y, height_at(pos.x, pos.z))
	return pos


func apply_save(d: Dictionary) -> void:
	var current := uses_current_layout(d)
	if snow and current:
		snow.restore(d.get("snow",{}))
	day_night.time_hours = float(d.get("time_hours", 12.0))
	day_night.day = int(d.get("day", 1))
	if d.has("weather"):
		weather.load_state(d.weather)
	wildlife.load_state(d.get("carcasses", []))
	wildlife.load_director(d.get("wildlife", {}))
	if factions:
		factions.load_state(d.get("factions", {}))
	if camps:
		camps.load_state(d.get("npcs", {}))
	days_done.clear()
	for id: Variant in d.get("days_done", []):
		days_done.append(str(id))
	camp_left = bool(d.get("camp_left", false))
	journal.clear()
	if current and d.has("map_fog"):
		var raw := Marshalls.base64_to_raw(str(d.map_fog)).decompress(MapData.fog_len(), FileAccess.COMPRESSION_DEFLATE)
		if raw.size() == MapData.fog_len():
			map_fog = raw
			map_fog_rev += 1
	var wp: Array = d.get("waypoint", []) if current else []
	waypoint = Vector3(float(wp[0]), float(wp[1]), float(wp[2])) if wp.size() == 3 else Vector3.INF
	for k: Variant in d.get("journal", []):
		journal.append(str(k))
	if cave_system:
		cave_system.load_state(d.get("caves", {}))
	var nodes: Dictionary = d.get("nodes", {})
	_pending_region_states.clear()
	for id: String in nodes.keys() if current else []:
		if _nodes.has(id):
			_nodes[id].load_state(nodes[id])
		elif id.begins_with("region_"):
			_pending_region_states[id] = nodes[id]
	for p in pickups_root.get_children():
		pickups_root.remove_child(p)  # detach now so restored nodes keep their names
		p.queue_free()
	var old_heights := PackedFloat32Array()
	if not current and (not d.get("structures", []).is_empty() or not d.get("pickups", []).is_empty()):
		var old_bake := FileAccess.get_file_as_bytes("res://assets/terrain/terrain_height.bin")
		old_heights = old_bake.decompress(BAKE_N * BAKE_N * 4, FileAccess.COMPRESSION_DEFLATE).to_float32_array()
	for p: Dictionary in d.get("pickups", []):
		if bool(p.get("log", false)):
			var lp := _vec(p.pos)
			lp = restored_position(lp, d) if current else _relocate_legacy_point(lp, old_heights)
			var r: Array = p.get("rot", [0, 0, 0, 1])
			var q := Quaternion(float(r[0]), float(r[1]), float(r[2]), float(r[3])).normalized() if r.size() == 4 else Quaternion.IDENTITY
			spawn_log(Transform3D(Basis(q), lp), StringName(str(p.get("species", ""))))
			continue
		var st := ItemStack.from_dict(p.item)
		if ItemDB.get_item(st.id):
			var pos := _vec(p.pos)
			spawn_pickup(st, restored_position(pos, d) if current else _relocate_legacy_point(pos, old_heights))
	for s in structures_root.get_children():
		if not current and _layout_structure(String(s.name)):
			continue
		structures_root.remove_child(s)
		s.queue_free()
	_structure_counter = int(d.get("structure_counter", 0))
	for s: Dictionary in d.get("structures", []):
		var id := str(s.get("id", ""))
		if id.begins_with("player_camp_") or (not current and _layout_structure(id)):
			continue
		var pos := _vec(s.pos)
		var xf := Transform3D(Basis(Vector3.UP, float(s.get("yaw", 0.0))),
			restored_position(pos, d) if current else _relocate_legacy_point(pos, old_heights))
		spawn_structure(StringName(str(s.type)), xf, s.get("state", {}), id)
	if camps and current:
		camps.build_regional_bases(d.get("regional_bases", []))
		camps.build_city_services(d.get("city_services", []))
		camps.build_court_services(d.get("court_services", []))
	if campaign:
		campaign.load_state(d.get("campaign", {}))
	if missions:
		missions.load_state(d.get("missions", {}))
	if chapter:
		chapter.load_state(d.get("chapter", {}))
	if endings:
		endings.load_state(d.get("endings", {}))
	if is_inside_tree():
		for n in get_tree().get_nodes_in_group("building"):
			if n is BuildingPiece and (n as BuildingPiece).built:
				(n as BuildingPiece).reclear_plants()


func uses_current_layout(save: Dictionary) -> bool:
	return int(save.get("layout_version", 1)) == Layout.VERSION


static func _layout_structure(id: String) -> bool:
	return id.begins_with("camp_") or id.begins_with("base_") or id.begins_with("city_") \
		or id.begins_with("player_camp_")


func _relocate_legacy_point(pos: Vector3, old_heights: PackedFloat32Array) -> Vector3:
	var at := Vector2(pos.x, pos.z)
	var lift := 0.12
	if old_heights.size() == BAKE_N * BAKE_N:
		var x := clampi(roundi((at.x + HALF) / BAKE_CELL), 0, BAKE_N - 1)
		var z := clampi(roundi((at.y + HALF) / BAKE_CELL), 0, BAKE_N - 1)
		lift = pos.y - old_heights[z * BAKE_N + x]
	# Old player settlements near the original spawn move together to the new camp.
	if at.length() < 280.0:
		at += SPAWN
	return Vector3(at.x, maxf(height_at(at.x, at.y), WATER_LEVEL) + lift, at.y)


func get_node_by_save_id(id: String) -> Node:
	return _nodes.get(id)


static func _vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func _load_lakes() -> Array:
	var out: Array = []
	var path := Layout.TERRAIN_DIR + "lakes.json"
	if FileAccess.file_exists(path):
		for lk: Array in JSON.parse_string(FileAccess.get_file_as_string(path)).lakes:
			out.append(Vector4(float(lk[0]), float(lk[1]), float(lk[2]), float(lk[3])))
	return out


## Climate and ground cover read from the concept (tools/bake_reference_world.py bake_biomes): two 512² maps over
## the whole baked square, shared with the shaders (global uniforms biome_a / biome_b, biome.gdshaderinc).
const BIOME_A := Layout.TERRAIN_DIR + "biome_a.png"
const BIOME_B := Layout.TERRAIN_DIR + "biome_b.png"
static var _biome_a: Image = _load_biome(BIOME_A)
static var _biome_b: Image = _load_biome(BIOME_B)


static func _load_biome(path: String) -> Image:
	var tex := load(path) as Texture2D if ResourceLoader.exists(path) else null
	var img := tex.get_image() if tex else null
	if img and img.is_compressed():
		img.decompress()
	return img


## Bilinear sample of a biome map at world (x, z).
static func _biome(img: Image, x: float, z: float) -> Color:
	if img == null:
		return Color(0, 0, 0, 0)
	var n := img.get_width()
	var fx := clampf((x + HALF) / SIZE * (n - 1), 0.0, n - 1.001)
	var fz := clampf((z + HALF) / SIZE * (n - 1), 0.0, n - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var a := img.get_pixel(ix, iz).lerp(img.get_pixel(ix + 1, iz), tx)
	var b := img.get_pixel(ix, iz + 1).lerp(img.get_pixel(ix + 1, iz + 1), tx)
	return a.lerp(b, tz)


## The open grassland of the eastern steppe basin (0..1): few trees, tall dry grass, the herds.
static func steppe_at(x: float, z: float) -> float:
	return _biome(_biome_a, x, z).b


## The red rock of the dry badlands and the canyon corridor (0..1): stepped mesas, sparse scrub.
static func redrock_at(x: float, z: float) -> float:
	return _biome(_biome_a, x, z).a


## The sandy floor of the Arun basin (0..1).
static func sand_at(x: float, z: float) -> float:
	return _biome(_biome_b, x, z).g


## The swamp basin north of the lake (0..1): wet lowland, pools, reeds.
static func swamp_at(x: float, z: float) -> float:
	return _biome(_biome_b, x, z).b


## How wooded the concept paints the ground (0..1).
static func painted_forest_at(x: float, z: float) -> float:
	return _biome(_biome_b, x, z).a
