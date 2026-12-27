extends RefCounted
## Authored districts on the baked terrain. Architecture is deterministic scenery; the
## surrounding interactive fires, supplies and people keep their normal save IDs.

const Detail := preload("res://world/settlement_detail.gd")
# (loaded late: the ledges read this layout)
static var Ledges: GDScript = load("res://world/settlement_ledges.gd")

const PLANS := {
	# the Ruins of Arun (C3): an empty old city in its sandy basin, nobody's banner over it
	"aruun": {"radius": 65.0, "style": "player", "districts": [
		["sacred_hearth", Vector2(-23, -13), "hearth"],
		["homes", Vector2(-26, 27), "homes"],
		["workshops", Vector2(17, 32), "workshops"],
		["east_homes", Vector2(31, -18), "homes"],
	]},
	"varkai": {"radius": 104.0, "style": "red", "districts": [
		["chiefs_hall", Vector2(-31, -16), "hall"],
		["barracks", Vector2(28, -21), "garrison"],
		["workers_quarter", Vector2(27, 24), "workshops"],
		["homes", Vector2(-22, 28), "homes"],
	]},
	"kharum": {"radius": 98.0, "style": "stone", "districts": [
		["stone_hall", Vector2(-6, -30), "hall"],
		["terrace_homes", Vector2(-27, 13), "homes"],
		["stonecutters", Vector2(24, 18), "workshops"],
	]},
	"north": {"radius": 108.0, "style": "north", "districts": [
		["winter_hearth", Vector2(-26, -12), "hall"],
		["hide_shelters", Vector2(24, -8), "homes"],
		["winter_stores", Vector2(-6, 28), "stores"],
	]},
}


# Courtyards in road order. The mountain village follows the shelf north
# of the keep. Its southern face drops nearly 40 m in a hundred metres.
const COURTS := {
	"north": [
		["Furriers", Vector2(-58, -59), "work"],
		["WinterHouses", Vector2(-29, -61), "homes"],
		["TuskLodge", Vector2(1, -59), "lodge"],
		["HideMarket", Vector2(31, -61), "market"],
		["Hunters", Vector2(60, -60), "homes"],
		["HighHearth", Vector2(-15, -88), "homes"],
		["SnowHouses", Vector2(16, -87), "homes"],
	],
	"kharum": [
		["EastTerrace", Vector2(69, 21), "homes"],
		["Potters", Vector2(48, 54), "work"],
		["LowHouses", Vector2(19, 70), "homes"],
		["StoneMarket", Vector2(-29, 66), "market"],
		["GatheringCourt", Vector2(-60, 40), "lodge"],
		["GoatHerders", Vector2(-72, -17), "homes"],
		["WestTerrace", Vector2(-56, -44), "homes"],
		["QuarryYard", Vector2(-19, -71), "work"],
		["HighHouses", Vector2(23, -67), "homes"],
		["Weavers", Vector2(58, -39), "market"],
	],
	"varkai": [
		["Dyers", Vector2(73, 21), "work"],
		["ReedHouses", Vector2(55, 56), "homes"],
		["SouthMarket", Vector2(21, 75), "market"],
		["HideWorkers", Vector2(-22, 72), "work"],
		["GatheringCourt", Vector2(-54, 54), "lodge"],
		["WestHouses", Vector2(-76, 20), "homes"],
		["Hunters", Vector2(-73, -21), "homes"],
		["HighMarket", Vector2(-53, -56), "market"],
		["RedLodge", Vector2(-18, -74), "lodge"],
		["CanopyHouses", Vector2(24, -73), "homes"],
		["BasketMakers", Vector2(56, -51), "work"],
		["EastHouses", Vector2(76, -18), "homes"],
	],
}


static func radius(id: String) -> float:
	return float(PLANS[id].radius)


## Keep trees on the valley face below Frosttusk. Its territory and navigation
## still extend to the high houses, measured from the original central fire.
static func clearing_offset(id: String) -> Vector2:
	return Vector2(0, -32) if id == "north" else Vector2.ZERO


static func clearing_radius(id: String) -> float:
	return 86.0 if id == "north" else radius(id)


static func court_axis(id: String, offset: Vector2) -> Vector2:
	return Vector2.UP if id == "north" else offset.normalized()


static func build(world: ForestWorld, city: Node3D, id: String, center: Vector2,
		keep_radius: float) -> Array[Vector2]:
	var plan: Dictionary = PLANS[id]
	var districts: Array = plan.districts
	var roads := SurfaceTool.new()
	roads.begin(Mesh.PRIMITIVE_TRIANGLES)
	var posts: Array[Vector2] = []
	if keep_radius > 0.0:
		var ring := keep_radius + 3.6
		for i in 24:
			var a := center + Vector2.from_angle(TAU * i / 24.0) * ring
			var b := center + Vector2.from_angle(TAU * (i + 1) / 24.0) * ring
			_road(roads, world, a, b, 3.6)
		_road(roads, world, center + Vector2(2.0, 0.0), center + Vector2(ring, 0.0), 3.9)
		if id != "varkai":
			_road(roads, world, center - Vector2(2.0, 0.0), center - Vector2(ring, 0.0), 3.9)
	for row: Array in districts:
		var district := Node3D.new()
		district.name = String(row[0]).capitalize().replace(" ", "")
		city.add_child(district)
		var hub: Vector2 = center + row[1]
		var outward := (hub - center).normalized()
		var side := Vector2(-outward.y, outward.x)
		var role: String = row[2]
		posts.append(hub)
		var junction := center + outward * (keep_radius + 3.6 if keep_radius > 0.0 else 2.4)
		_road(roads, world, junction, hub, 3.5)
		_road(roads, world, hub - side * 5.5, hub + side * 5.5, 3.1)
		var front := hub + outward * 8.5
		var primary_style: String = plan.style
		var ruin := id == "aruun"   # the Ruins of Arun: every building is a ruin (no hearth smoke, no roofs)
		if id == "aruun" and role in ["homes", "workshops"]:
			primary_style = "player"
		match role:
			"hearth":
				_hearth(world, district, hub, outward)
				place_shelter(world, district, front, hub, Vector2(8, 11), "player", "GatheringShelter", ruin)
			"hall", "garrison":
				place_shelter(world, district, front, hub, Vector2(8, 12), primary_style, "GatheringShelter", ruin)
			"homes":
				place_shelter(world, district, front - side * 4.4, hub, Vector2(5.3, 6.8),
					primary_style, "LongShelter", id == "aruun")
				place_shelter(world, district, front + side * 4.5, hub, Vector2(4.8, 6.0),
					primary_style, "FamilyShelter", id == "aruun")
			_:
				place_shelter(world, district, front, hub, Vector2(6.5, 8.4), primary_style, "SupplyShelter", ruin)
				if not ruin:
					Detail.canopy(world, district, hub + outward * 2.4 + side * 2.2, primary_style,
						atan2(-outward.x, -outward.y))
		for i: float in [-1.0, 1.0]:
			var lot := hub + side * (9.4 if role == "homes" else 10.4) * i
			place_shelter(world, district, lot, hub, Vector2(4.7, 6.4), primary_style, "SideShelter", ruin)
		if role in ["garrison", "hall"] or id != "aruun":
			banner(world, district, hub + side * 3.0, plan.style, outward.angle())
	if COURTS.has(id):
		_build_neighborhoods(world, city, id, center, keep_radius, roads)
		Detail.households(world, city, plan.style, roads)
	if id == "aruun":
		var outer := radius(id) - 7.0
		for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
			var entry := center + direction * (outer - 8.0)
			var closest: Vector2 = posts[0]
			for hub: Vector2 in posts:
				if hub.distance_squared_to(entry) < closest.distance_squared_to(entry):
					closest = hub
			_road(roads, world, closest, entry, 3.6)
			_road(roads, world, entry, center + direction * (outer + 6.0), 3.8)
	var road := MeshInstance3D.new()
	road.name = "Streets"
	road.mesh = roads.commit()
	var earth := Graybox.tex("Mud", Color("b39d83"), 0.55).duplicate() as StandardMaterial3D
	earth.vertex_color_use_as_albedo = true
	earth.cull_mode = BaseMaterial3D.CULL_DISABLED
	earth.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	road.material_override = earth
	road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	city.add_child(road)
	if id in ["aruun", "varkai"]:
		_perimeter(world, city, center, radius(id) - 7.0, id == "aruun", plan.style)
	var tower_offset: Vector2 = {
		"aruun": Vector2(10, -23), "varkai": Vector2(27, 8.5),
		"kharum": Vector2(15, -15), "north": Vector2(9, -19),
	}[id]
	if id != "aruun":   # the ruins keep no lookout
		Detail.tower(world, city, center + tower_offset, plan.style, center)
	if id in ["kharum", "north"]:
		Detail.gate(world, city, center + Vector2(keep_radius + 1.3, 0.0),
			plan.style, PI * 0.5, 4.5)
	Ledges.dress(world, city, id, plan.style)
	return posts


static func _build_neighborhoods(world: ForestWorld, city: Node3D, id: String, center: Vector2,
		keep: float, roads: SurfaceTool) -> void:
	var style: String = PLANS[id].style
	var mountain := id == "north"
	var avenue := 56.0 if id == "varkai" else 50.0
	if mountain:
		_road(roads, world, center + Vector2(-63, -44), center + Vector2(65, -44), 5.2)
		_road(roads, world, center + Vector2.UP * (keep + 3.6), center + Vector2(0, -44), 4.8)
		for end: float in [-1.0, 1.0]:
			_road(roads, world, center + Vector2(64 * end, -44), center + Vector2(92 * end, -38), 4.4)
	else:
		for i in 40:
			var a := center + Vector2.from_angle(TAU * i / 40.0) * avenue
			var b := center + Vector2.from_angle(TAU * (i + 1) / 40.0) * avenue
			_road(roads, world, a, b, 4.8)
		for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
			var start := center + direction * (keep + 3.6)
			_road(roads, world, start, center + direction * radius(id), 4.5)
	for row: Array in COURTS[id]:
		var block := Node3D.new()
		block.name = row[0]
		city.add_child(block)
		var offset: Vector2 = row[1]
		var hub := center + offset
		var axis := court_axis(id, offset)
		var side := Vector2(-axis.y, axis.x)
		var start := center + (Vector2(offset.x, -44) if mountain else axis * avenue)
		_road(roads, world, start, hub, 3.9)
		_road(roads, world, hub - side * 6.8, hub + side * 6.8, 3.2)
		var role: String = row[2]
		var yaw := atan2(-axis.x, -axis.y)
		var lodge := role == "lodge"
		var market := role in ["market", "work"]
		var front := hub + axis * (10.5 if lodge else 9.0)
		if market:
			Detail.canopy(world, block, front, style, yaw)
			for j in (4 if role == "market" else 2):
				var p := front + axis * 1.5 + side * (j - 1.5) * 0.85
				var basket := AssetLib.instance(AssetLib.PROPS[&"basket"])
				basket.position = world.ground_point(p.x, p.y)
				basket.rotation.y = yaw + j * 0.7
				block.add_child(basket)
		else:
			place_shelter(world, block, front, hub, Vector2(8, 12) if lodge else Vector2(5.4, 6.6),
					style, "GatheringShelter" if lodge else "LongShelter")
		_road(roads, world, hub, front - axis * (5.5 if lodge else 2.7), 2.9)
		for sign_side: float in [-1.0, 1.0]:
			var flank := side * sign_side
			var stagger := sin(offset.x * 0.28 + sign_side * offset.y * 0.13)
			var rear := hub + flank * (10.0 if lodge else 8.6) + axis * (6.3 + stagger)
			var near := hub + flank * (9.2 + 0.6 * stagger) - axis * (4.5 if sign_side > 0 else 3.4)
			place_shelter(world, block, rear, hub, Vector2(5.2, 6.4 + stagger * 0.6), style, "LongShelter")
			place_shelter(world, block, near, hub, Vector2(4.6, 5.2), style, "FamilyShelter")
			for door: Vector2 in [near, rear]:
				_road(roads, world, hub + flank * 3.4, door.move_toward(hub, 2.6), 2.3)
		if lodge:
			banner(world, block, hub + side * 3.7 + axis * 3.0, style, yaw)
		if role == "homes":
			var fire := AssetLib.instance(AssetLib.PROPS[&"fire_pit"])
			var p := hub + axis * 2.6 + side * 2.9
			fire.position = world.ground_point(p.x, p.y)
			block.add_child(fire)


static func _road(surface: SurfaceTool, world: ForestWorld, start: Vector2, end: Vector2, width: float) -> void:
	var dir := (end - start).normalized()
	var side := Vector2(-dir.y, dir.x) * width * 0.5
	var steps := maxi(1, ceili(start.distance_to(end) / 1.15))
	for i in steps:
		var a := start.lerp(end, float(i) / steps)
		var b := start.lerp(end, float(i + 1) / steps)
		a += side * sin(a.x * 0.31 + a.y * 0.28) * 0.13
		b += side * sin(b.x * 0.31 + b.y * 0.28) * 0.13
		var offsets := [-1.0, -0.48, 0.48, 1.0]
		var opacity := [0.0, 0.82, 0.82, 0.0]
		for strip in 3:
			var left: float = offsets[strip]
			var right: float = offsets[strip + 1]
			var wa := side * (1.0 + 0.11 * sin(a.x * 1.7 + a.y * 0.7) + 0.13 * sin(a.y - a.x * 0.42))
			var wb := side * (1.0 + 0.11 * sin(b.x * 1.7 + b.y * 0.7) + 0.13 * sin(b.y - b.x * 0.42))
			var vertices := [a + wa * left, b + wb * left, a + wa * right, b + wb * right]
			for vertex: int in [0, 1, 2, 2, 1, 3]:
				var p: Vector2 = vertices[vertex]
				surface.set_normal(Vector3.UP)
				surface.set_color(Color(1, 1, 1, opacity[strip + (1 if vertex >= 2 else 0)]))
				surface.add_vertex(world.ground_point(p.x, p.y) + Vector3.UP * 0.09)


## Which model a shelter label gets, by role: the gathering hall, family houses, small huts.
const KINDS := {"GatheringShelter": "Hall", "CoastalHall": "Hall", "LongShelter": "House",
	"SupplyShelter": "House", "FamilyShelter": "Hut", "SideShelter": "Hut"}


static func place_shelter(world: ForestWorld, district: Node3D, pos: Vector2, plaza: Vector2,
		size: Vector2, style: String, label: String, damaged := false) -> void:
	var facing := (plaza - pos).normalized()
	var yaw := atan2(facing.x, facing.y)
	# Rigid models need fairly level ground and dry feet.
	var ground := world.height_at(pos.x, pos.y)
	var slope_limit := 3.25 if size.y >= 11.0 else 2.1  # steeper ground gets a stone terrace (Detail.plinth)
	for i in 12:
		var angle := TAU * i / 12.0
		var at := pos + (Vector2(sin(angle), cos(angle)) * size * 0.5).rotated(-yaw)
		var h := world.height_at(at.x, at.y)
		if h < ForestWorld.WATER_LEVEL + 0.22 or absf(h - ground) > slope_limit:
			return
	var kind: String = "Ruin" if damaged else KINDS.get(label, "Hut")
	Detail.place(world, district, label, "player" if damaged else style, kind, pos, yaw, size)


static func _hearth(world: ForestWorld, district: Node3D, at: Vector2, axis: Vector2) -> void:
	var pit := AssetLib.instance(AssetLib.PROPS[&"fire_pit"])
	pit.position = world.ground_point(at.x, at.y)
	pit.scale = Vector3.ONE * 3.0
	district.add_child(pit)
	for i in range(-2, 3):
		var angle := axis.angle() + float(i) * 0.43
		var p := at + Vector2.from_angle(angle) * 5.3
		var stone := AssetLib.instance(AssetLib.ROCKS[&"small"][i % AssetLib.ROCKS[&"small"].size()])
		stone.position = world.ground_point(p.x, p.y)
		stone.scale = Vector3(1.4, 3.4 + (2 - absi(i)) * 0.35, 1.25)
		district.add_child(stone)


static func banner(world: ForestWorld, parent: Node3D, at: Vector2, style: String, yaw: float) -> void:
	Detail.banner(world, parent, at, style, yaw)


static func _perimeter(world: ForestWorld, parent: Node3D, center: Vector2,
		r: float, occupied: bool, style: String) -> void:
	# Southern, eastern and western entries. North keeps one broken stretch at Aruun.
	var openings := func(mid: float) -> bool:
		var gap := 5.5 / r
		return absf(sin(mid)) < gap or absf(mid - PI * 0.5) < gap or (occupied and absf(mid - PI * 1.5) < 0.15)
	Detail.ring_wall(world, parent, center, r, style, openings)
	for gate in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
		var p: Vector2 = center + gate * r
		var side := Vector2(-gate.y, gate.x)
		var yaw := atan2(gate.x, gate.y)
		Detail.gate(world, parent, p, style, yaw, 6.0)
		banner(world, parent, p + side * 5.1, style, yaw)
