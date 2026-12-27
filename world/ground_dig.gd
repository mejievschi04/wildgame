class_name GroundDig
extends Node
## A scoop of soil, not a block. Each click of the shovel lifts one spadeful (a quarter of a metre) and throws it out
## round the edge: nothing goes into the bag. Crouched, the shovel puts it back and the hole closes.
## The bake (2 m between samples) only gives a dent; the hole one sees - cut turf, steep wall, layers of earth, spoil -
## is a fine mesh of its own (dug_soil.gdshader), and the terrain shader leaves the ground out over it.
## Soil from older saves can still be tipped out: into a hole first, otherwise a low pile.
## Dig deep enough in the right place and the shovel turns up buried ore.
## The digging stick only sows, lifts roots and takes clay. Stone is broken with a pick (ResourceNode, Vegetation).

const SOIL := &"soil"
const BITE := 0.25
const MAX_DIG := 1.5
const MAX_PILE := 0.75
const MERGE := 0.7
const STAMINA := 6.0
const COOLDOWN := 0.32
const REACH := 2.7
const FINE := 0.08      # m between the vertices of a hole's mesh
const SPREAD := 1.55   # the thrown earth reaches this many radii
const SHOWN := 24      # holes the terrain shader leaves out at once (terrain.gdshader dug[])

## x, z, radius, depth of every hole: what grows there is gone (MeadowGrass, Vegetation).
static var holes: Array[Vector4] = []
## Is there a hole or a heap anywhere?
static var disturbed := false

var world: ForestWorld
var player
var _base: Dictionary = {}
var _steps: Dictionary = {}
var _sites: Array = []
var _found: Dictionary = {}
var _cool := 0.0
var _ghost: MeshInstance3D
var _ghost_mat: StandardMaterial3D
var _marks: Node3D
var _soil: ShaderMaterial
var _told := false
var _shown_from := Vector2.INF   # where the nearest holes were last picked from


static func ensure_items() -> void:
	var name_key := "ITEM_" + String(SOIL).to_upper()
	_teach(name_key, "Земля")
	_teach(name_key + "_DESC", "Пригоршня грунта. Высыпьте её обратно — ляжет рыхлой кучкой или закроет ямку.")
	if ItemDB.items.has(SOIL):
		return
	ItemDB.items[SOIL] = ItemData.from_dict({
		"id": "soil",
		"category": "resource",
		"weight": 0.8,
		"max_stack": 20,
		"tags": ["equippable", "ground_block"],
		"damage": 1,
		"icon": "#6b5344",
	})


static func action_for(item: ItemData) -> StringName:
	if item == null:
		return &""
	if item.id == SOIL or item.has_tag(&"ground_block"):
		return &"place"
	if item.has_tag(&"tool_dig"):
		return &"dig"
	return &""


static func attach(p) -> GroundDig:
	ensure_items()
	if p == null or p.world == null:
		return null
	var found := p.world.get_node_or_null("GroundDig") as GroundDig
	if found:
		found.player = p
		found.world = p.world
		return found
	var g := GroundDig.new()
	g.name = "GroundDig"
	g.player = p
	g.world = p.world
	p.world.add_child(g)
	return g


static func cell_of(x: float, z: float) -> Vector2i:
	var ix := clampi(int(floor((x + ForestWorld.HALF) / ForestWorld.BAKE_CELL)), 0, ForestWorld.BAKE_N - 2)
	var iz := clampi(int(floor((z + ForestWorld.HALF) / ForestWorld.BAKE_CELL)), 0, ForestWorld.BAKE_N - 2)
	return Vector2i(ix, iz)


static func center_of(cell: Vector2i) -> Vector2:
	return Vector2(
		-ForestWorld.HALF + (float(cell.x) + 0.5) * ForestWorld.BAKE_CELL,
		-ForestWorld.HALF + (float(cell.y) + 0.5) * ForestWorld.BAKE_CELL)


static func try_use(p) -> bool:
	ensure_items()
	if p == null or p.world == null or p.dead or not p.input_enabled:
		return false
	if p.placement.active or p.build.active:
		return false
	var item: ItemData = p.inventory.hand.get_data() if p.inventory.hand else null
	var act := action_for(item)
	if act == &"":
		if item != null and item.has_tag(&"tool_hoe") and p.look_target == null and _bare_ground_ahead(p):
			Events.toast(Loc.t("NEED_TOOL_DIG"), &"warn")
		return false
	var hit := _terrain_hit(p)
	if hit.is_empty():
		return false
	var dig := attach(p)
	if dig == null:
		return false
	if dig._cool > 0.0:
		return true
	var point: Vector3 = hit.position
	var back: bool = act == &"dig" and p._crouching and dig._dug_near(point.x, point.z)
	var placing := act == &"place" or back
	var why := dig._why_at(point.x, point.z, placing, back)
	if why != &"":
		dig._toast(why)
		return true
	if not p.stats.use_stamina(STAMINA):
		Events.toast(Loc.t("MSG_NO_STAMINA"), &"warn")
		return true
	var ok := dig.place_at(point.x, point.z, false, back) if placing else dig.dig_at(point.x, point.z, false)
	if ok:
		dig._cool = COOLDOWN
		p._noise_burst = maxf(p._noise_burst, 0.45)
	return true


static func save_of(w: ForestWorld) -> Dictionary:
	var dig := w.get_node_or_null("GroundDig") as GroundDig if w else null
	return dig.save_state() if dig else {"sites": [], "found": []}


static func apply_saved(w: ForestWorld, data: Dictionary) -> void:
	if w == null:
		return
	var dig := w.get_node_or_null("GroundDig") as GroundDig
	if dig == null:
		var sites: Array = data.get("sites", [])
		var legacy: Array = data.get("v", [])
		if sites.is_empty() and legacy.is_empty():
			return
		dig = attach(w.player) if w.player else null
		if dig == null:
			dig = GroundDig.new()
			dig.name = "GroundDig"
			dig.world = w
			w.add_child(dig)
	dig.load_state(data)


static func _terrain_hit(p) -> Dictionary:
	if p.camera == null or p.get_world_3d() == null:
		return {}
	if p.inventory.hand != null and action_for(p.inventory.hand.get_data()) == &"dig" and _meant_for_another(p):
		return {}
	var from: Vector3 = p.camera.global_position
	var to: Vector3 = from - p.camera.global_transform.basis.z * REACH
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, [p.get_rid()])
	var hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	var col: Object = hit.collider
	if not col is Node or not (col as Node).is_in_group("terrain"):
		return {}
	return hit


## The swing has something else in its way: a bank of clay, an animal, a man.
static func _meant_for_another(p) -> bool:
	var clay := p.look_target as ResourceNode
	if clay != null and clay.kind == &"clay":
		return true
	var ahead: Object = p.ray.get_collider() if p.ray != null and p.ray.is_colliding() else null
	return ahead is Animal or ahead is HumanNPC


static func _bare_ground_ahead(p) -> bool:
	if p.ray == null or not p.ray.is_colliding():
		return false
	var ahead := p.ray.get_collider() as Node
	return ahead != null and ahead.is_in_group("terrain")


static func _teach(key: String, text: String) -> void:
	var tables: Dictionary = Loc.tables
	if not tables.has("ru"):
		return
	var table: Dictionary = tables["ru"]
	if table.has(key):
		return
	table[key] = text
	var tr := TranslationServer.get_translation_object("ru")
	if tr:
		tr.add_message(key, text)


func _ready() -> void:
	_soil = ShaderMaterial.new()
	_soil.shader = preload("res://world/shaders/dug_soil.gdshader")
	if world and world._terrain_mat:
		for key: String in ["albedo_tex", "normal_tex", "macro_noise"]:
			_soil.set_shader_parameter(key, world._terrain_mat.get_shader_parameter(key))
	_marks = Node3D.new()
	_marks.name = "Marks"
	add_child(_marks)
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat.albedo_color = Color(0.45, 0.62, 0.32, 0.4)
	var pad := TorusMesh.new()
	pad.inner_radius = 0.40
	pad.outer_radius = 0.43
	_ghost = MeshInstance3D.new()
	_ghost.name = "DigGhost"
	_ghost.mesh = pad
	_ghost.material_override = _ghost_mat
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.visible = false
	add_child(_ghost)


func _exit_tree() -> void:
	_revert_all()
	holes.clear()
	disturbed = false


func _physics_process(delta: float) -> void:
	_cool = maxf(_cool - delta, 0.0)
	_aim_ghost()
	if holes.size() > SHOWN and player:
		var me := Vector2(player.global_position.x, player.global_position.z)
		if me.distance_to(_shown_from) > 8.0:
			_open_ground()


func dig_cell(cell: Vector2i, tell := true) -> bool:
	var c := center_of(cell)
	return dig_at(c.x, c.y, tell)


func place_cell(cell: Vector2i, tell := true) -> bool:
	var c := center_of(cell)
	return place_at(c.x, c.y, tell)


func dig_at(x: float, z: float, tell := true) -> bool:
	ensure_items()
	var why := _why_at(x, z, false)
	if why != &"":
		if tell:
			_toast(why)
		return false
	var site := _site_at(x, z, true)
	var loose := _pile_of(site) > 0.001
	if loose:
		site["pile"] = maxf(_pile_of(site) - BITE, 0.0)
	else:
		site["dig"] = minf(_dig_of(site) + BITE, MAX_DIG)
	_rebuild(x, z)
	if not loose:
		_grant(site)
	if player:
		_wear_tool()
		SkillBook.note(player, &"gather")
	var at := Vector3(x, _height(x, z, false), z)
	Sfx.play(&"dig", at)
	DustFx.puff(world, at + Vector3.UP * 0.15, 0.35)
	if player and not _told:
		_told = true
		Events.toast(_line("FILL", "Присядьте и копните яму ещё раз — земля ляжет обратно."), &"info")
	return true


## `back`: the spoil beside the hole goes in again, no soil from the bag.
func place_at(x: float, z: float, tell := true, back := false) -> bool:
	ensure_items()
	var why := _why_at(x, z, true, back)
	if why != &"":
		if tell:
			_toast(why)
		return false
	if player and not back and not _has_soil():
		if tell:
			_toast(&"empty")
		return false
	var site := _hole_at(x, z) if back else _site_at(x, z, true)
	if _dig_of(site) > 0.001:
		site["dig"] = maxf(_dig_of(site) - BITE, 0.0)
	else:
		site["pile"] = minf(_pile_of(site) + BITE, MAX_PILE)
	if player and not back:
		_spend_soil()
	_rebuild(x, z)
	Sfx.play(&"dig", Vector3(x, _height(x, z, false), z), -3.0, 0.08, 0.85)
	return true


func save_state() -> Dictionary:
	var sites: Array = []
	for site: Dictionary in _sites:
		if _dig_of(site) <= 0.001 and _pile_of(site) <= 0.001:
			continue
		sites.append([site["x"], site["z"], _dig_of(site), _pile_of(site)])
	var found: Array = []
	for key in _found.keys():
		found.append(String(key))
	return {"sites": sites, "found": found}


func load_state(data: Dictionary) -> void:
	var before := _steps.duplicate()
	_sites.clear()
	_found.clear()
	_revert_all()
	for row in data.get("sites", []):
		if row is Array and (row as Array).size() >= 4:
			var spot: Array = row
			_sites.append({
				"x": float(spot[0]), "z": float(spot[1]),
				"dig": float(spot[2]), "pile": float(spot[3]),
			})
	for key in data.get("found", []):
		_found[String(key)] = true
	if _sites.is_empty():
		_load_legacy(data.get("v", []))
	for site: Dictionary in _sites:
		_stamp(float(site["x"]), float(site["z"]), _pile_of(site) - _dig_of(site), ForestWorld._bake)
	_list_holes()
	var spots: Array[Vector2] = []
	for site: Dictionary in _sites:
		spots.append(Vector2(float(site["x"]), float(site["z"])))
	_settle(before, spots)
	_refresh_marks()


func _load_legacy(rows: Array) -> void:
	for row in rows:
		if not row is Array or (row as Array).size() < 2:
			continue
		var spot: Array = row
		var i := int(spot[0])
		var step := int(spot[1])
		if step == 0 or i < 0 or i >= ForestWorld._bake.size():
			continue
		_base[i] = ForestWorld._bake[i]
		_steps[i] = float(step)
		ForestWorld._bake[i] = float(_base[i]) + float(step)


func _aim_ghost() -> void:
	if _ghost == null:
		return
	var show := false
	if player and is_instance_valid(player) and player.input_enabled and not player.dead \
			and not player.placement.active and not player.build.active:
		var item: ItemData = player.inventory.hand.get_data() if player.inventory.hand else null
		var act := action_for(item)
		if act != &"":
			var hit := _terrain_hit(player)
			if not hit.is_empty():
				var point: Vector3 = hit.position
				var back: bool = act == &"dig" and player._crouching and _dug_near(point.x, point.z)
				var placing := act == &"place" or back
				_ghost.global_position = Vector3(point.x, _height(point.x, point.z, false) + 0.04, point.z)
				var ok := _why_at(point.x, point.z, placing, back) == &""
				_ghost_mat.albedo_color = Color(0.45, 0.62, 0.32, 0.42) if ok else Color(0.75, 0.28, 0.18, 0.45)
				show = true
	_ghost.visible = show


func _why_at(x: float, z: float, placing: bool, back := false) -> StringName:
	if world == null or ForestWorld._bake.size() != ForestWorld.BAKE_N * ForestWorld.BAKE_N:
		return &"cave"
	var c := Vector2(x, z)
	if _in_cave(c):
		return &"cave"
	var natural := _height(x, z, true)
	if natural <= ForestWorld.WATER_LEVEL + 0.25:
		return &"wet"
	if world.submersion_depth(Vector3(x, natural + 0.3, z)) > 0.08:
		return &"wet"
	var cell := cell_of(x, z)
	if _structure_on(cell, _height(x, z, false)):
		return &"built"
	var site := _hole_at(x, z) if back else _site_at(x, z, false)
	if back and site.is_empty():
		return &"high"
	var dug := 0.0 if site.is_empty() else _dig_of(site)
	var piled := 0.0 if site.is_empty() else _pile_of(site)
	if placing:
		if player and not back and not _has_soil():
			return &"empty"
		if dug <= 0.001 and piled + BITE > MAX_PILE:
			return &"high"
		if dug <= 0.001 and _body_blocks(x, z, piled):
			return &"body"
	elif piled <= 0.001 and dug + BITE > MAX_DIG:
		return &"deep"
	return &""


func _dug_near(x: float, z: float) -> bool:
	return not _hole_at(x, z).is_empty()


## The nearest hole that reaches this point.
func _hole_at(x: float, z: float) -> Dictionary:
	var best := {}
	var best_d := INF
	for site: Dictionary in _sites:
		var d := Vector2(x, z).distance_to(Vector2(float(site["x"]), float(site["z"])))
		if _dig_of(site) > 0.001 and d < best_d and d < maxf(hole_radius(_dig_of(site)) * 1.15, MERGE):
			best = site
			best_d = d
	return best


func _in_cave(c: Vector2) -> bool:
	if player and player._terrain_ghost:
		return true
	return world.in_cave_cut(c.x, c.y, 0.5)


func _structure_on(cell: Vector2i, top: float) -> bool:
	if world.structures_root == null:
		return false
	for s in world.structures_root.get_children():
		if not s is Node3D or (s as Node).is_queued_for_deletion():
			continue
		var at := (s as Node3D).global_position
		if cell_of(at.x, at.z) != cell:
			continue
		if at.y > top + 3.2 or at.y < top - 1.2:
			continue
		return true
	return false


func _body_blocks(x: float, z: float, piled: float) -> bool:
	if player == null:
		return false
	var feet := Vector2(player.global_position.x, player.global_position.z)
	if feet.distance_to(Vector2(x, z)) > 0.55:
		return false
	return piled + BITE > 0.5


func _site_at(x: float, z: float, create: bool) -> Dictionary:
	var at := Vector2(x, z)
	var best := {}
	var best_d := MERGE
	for site: Dictionary in _sites:
		var d := at.distance_to(Vector2(float(site["x"]), float(site["z"])))
		if d <= best_d:
			best = site
			best_d = d
	if not best.is_empty():
		return best
	if not create:
		return {}
	var site := {"x": x, "z": z, "dig": 0.0, "pile": 0.0}
	_sites.append(site)
	return site


func _grant(site: Dictionary) -> void:
	if player == null:
		return
	var dug := _dig_of(site)
	for pocket: Dictionary in BuriedOre.near(float(site["x"]), float(site["z"]), BuriedOre.REACH):
		var key := String(pocket["key"])
		if _found.has(key):
			continue
		if dug + 0.001 < float(pocket["depth"]):
			continue
		_found[key] = true
		var id := StringName(pocket["id"])
		player.give_item(id, int(pocket["count"]))
		Events.toast(_find_line(id), &"info")
		Sfx.play(&"pop", Vector3(float(site["x"]), _height(float(site["x"]), float(site["z"]), false), float(site["z"])))


func _find_line(id: StringName) -> String:
	var key := "GROUND" + "_" + "FIND" + "_" + String(id).to_upper()
	var name := String(BuriedOre.NAMES.get(id, "камень"))
	_teach(key, "В земле %s." % name)
	return Loc.t(key)


func _rebuild(x: float, z: float) -> void:
	var before := _steps.duplicate()
	_sites = _sites.filter(func(s: Dictionary) -> bool: return _dig_of(s) > 0.001 or _pile_of(s) > 0.001)
	_revert_all()
	var bake := ForestWorld._bake
	for site: Dictionary in _sites:
		var h := _pile_of(site) - _dig_of(site)
		if absf(h) < 0.0001:
			continue
		_stamp(float(site["x"]), float(site["z"]), h, bake)
	_list_holes()
	_settle(before, [Vector2(x, z)])
	_refresh_marks(Vector2(x, z))


static func hole_radius(dug: float) -> float:
	return 0.56 + 0.24 * dug


static func in_hole(x: float, z: float, grow := 1.0) -> bool:
	for h in holes:
		if Vector2(x - h.x, z - h.y).length_squared() < h.z * h.z * grow * grow:
			return true
	return false


func _list_holes() -> void:
	holes.clear()
	disturbed = not _steps.is_empty()
	for site: Dictionary in _sites:
		if _dig_of(site) > 0.02:
			holes.append(Vector4(float(site["x"]), float(site["z"]), hole_radius(_dig_of(site)), _dig_of(site)))
	_open_ground()


## The nearest holes are left out of the terrain that is drawn.
func _open_ground() -> void:
	if world == null or world._terrain_mat == null or world.terrain_lod == null:
		return
	var near := holes.duplicate()
	if near.size() > SHOWN and player:
		var me := Vector2(player.global_position.x, player.global_position.z)
		_shown_from = me
		near.sort_custom(func(a: Vector4, b: Vector4) -> bool:
			return me.distance_squared_to(Vector2(a.x, a.y)) < me.distance_squared_to(Vector2(b.x, b.y)))
	var dug := PackedVector4Array(near.slice(0, SHOWN))
	var count := dug.size()
	dug.resize(SHOWN)
	for m: ShaderMaterial in [world._terrain_mat, world.terrain_lod.far_material]:
		m.set_shader_parameter("dug", dug)
		m.set_shader_parameter("dug_count", count)


## What stands round the hole goes down (or up) with the ground; what grew in it is gone.
## `before`: the steps the ground had until now; `spots`: holes to look at even if the ground did not move there.
func _settle(before: Dictionary, spots: Array[Vector2]) -> void:
	var change := {}
	for i: int in before:
		change[i] = -float(before[i])
	for i: int in _steps:
		change[i] = float(change.get(i, 0.0)) + float(_steps[i])
	var laid: Array[Vector2] = []
	for i: int in change:
		if absf(float(change[i])) < 0.0001:
			continue
		var at := Vector2(i % ForestWorld.BAKE_N, int(i / ForestWorld.BAKE_N)) * ForestWorld.BAKE_CELL \
			- Vector2.ONE * ForestWorld.HALF
		spots.append(at)
		# one flush lays everything within 24 m again
		if not laid.any(func(p: Vector2) -> bool: return p.distance_to(at) < 10.0):
			laid.append(at)
	for at in laid:
		_flush(Vector3(at.x, 0.0, at.y))
	var moved := func(px: float, pz: float) -> float:
		var gx := (px + ForestWorld.HALF) / ForestWorld.BAKE_CELL
		var gz := (pz + ForestWorld.HALF) / ForestWorld.BAKE_CELL
		var u := gx - floorf(gx)
		var v := gz - floorf(gz)
		var a := int(gz) * ForestWorld.BAKE_N + int(gx)
		var b := float(change.get(a + 1, 0.0))
		var c := float(change.get(a + ForestWorld.BAKE_N, 0.0))
		if u + v <= 1.0:
			return float(change.get(a, 0.0)) * (1.0 - u - v) + b * u + c * v
		return b * (1.0 - v) + c * (1.0 - u) + float(change.get(a + ForestWorld.BAKE_N + 1, 0.0)) * (u + v - 1.0)
	world.settle_life(spots, moved)


## Moves the triangle under the scoop so the ground at (x, z) changes by `h` metres.
## The nearest corner takes most of it, so the bite is a dent rather than a flat cell.
func _stamp(x: float, z: float, h: float, bake: PackedFloat32Array) -> void:
	var n := ForestWorld.BAKE_N
	var gx := clampf((x + ForestWorld.HALF) / ForestWorld.BAKE_CELL, 0.0, n - 1.0)
	var gz := clampf((z + ForestWorld.HALF) / ForestWorld.BAKE_CELL, 0.0, n - 1.0)
	var ix := mini(int(gx), n - 2)
	var iz := mini(int(gz), n - 2)
	var u := gx - float(ix)
	var v := gz - float(iz)
	var a := iz * n + ix
	var corners: Array[int] = []
	var weights: Array[float] = []
	if u + v <= 1.0:
		corners = [a, a + 1, a + n]
		weights = [1.0 - u - v, u, v]
	else:
		corners = [a + 1, a + n, a + n + 1]
		weights = [1.0 - v, 1.0 - u, u + v - 1.0]
	var sum_sq := 0.0
	for w: float in weights:
		sum_sq += w * w
	if sum_sq < 0.0001:
		return
	for i in corners.size():
		var idx: int = corners[i]
		var add := h * weights[i] / sum_sq
		if not _base.has(idx):
			_base[idx] = bake[idx]
			_steps[idx] = 0.0
		_steps[idx] = float(_steps[idx]) + add
		bake[idx] = float(_base[idx]) + float(_steps[idx])


func _height(x: float, z: float, natural: bool) -> float:
	if world == null or ForestWorld._bake.is_empty():
		return 0.0
	var gx := clampf((x + ForestWorld.HALF) / ForestWorld.BAKE_CELL, 0.0, ForestWorld.BAKE_N - 1.0)
	var gz := clampf((z + ForestWorld.HALF) / ForestWorld.BAKE_CELL, 0.0, ForestWorld.BAKE_N - 1.0)
	var ix := mini(int(gx), ForestWorld.BAKE_N - 2)
	var iz := mini(int(gz), ForestWorld.BAKE_N - 2)
	var u := gx - float(ix)
	var v := gz - float(iz)
	var a := iz * ForestWorld.BAKE_N + ix
	var b := _sample(a + 1, natural)
	var c := _sample(a + ForestWorld.BAKE_N, natural)
	if u + v <= 1.0:
		return _sample(a, natural) * (1.0 - u - v) + b * u + c * v
	return b * (1.0 - v) + c * (1.0 - u) + _sample(a + ForestWorld.BAKE_N + 1, natural) * (u + v - 1.0)


func _sample(i: int, natural: bool) -> float:
	if natural and _base.has(i):
		return float(_base[i])
	if i < 0 or i >= ForestWorld._bake.size():
		return 0.0
	return ForestWorld._bake[i]


func _flush(at: Vector3) -> void:
	if world:
		world._sync_heightmap(at)


func _revert_all() -> void:
	var bake := ForestWorld._bake
	if not bake.is_empty():
		for key in _base.keys():
			var i := int(key)
			if i >= 0 and i < bake.size():
				bake[i] = float(_base[key])
	_base.clear()
	_steps.clear()


## Redraws the holes and piles round `at` (all of them without it).
func _refresh_marks(at := Vector2.INF) -> void:
	if _marks == null:
		return
	for child in _marks.get_children():
		var c := child as Node3D
		if at == Vector2.INF or at.distance_to(Vector2(c.position.x, c.position.z)) < 6.0:
			c.free()
	for site: Dictionary in _sites:
		var p := Vector2(float(site["x"]), float(site["z"]))
		if at != Vector2.INF and at.distance_to(p) >= 6.0:
			continue
		if _dig_of(site) > 0.02:
			_add_mark("Hole", p, hole_radius(_dig_of(site)))
		elif _pile_of(site) > 0.02:
			_add_mark("Pile", p, 0.62 + _pile_of(site) * 0.3)


## The earth laid bare round one site. Where two holes run into each other every cell belongs to the nearer one.
func _add_mark(kind: String, c: Vector2, radius: float) -> void:
	var near: Array[Vector4] = []   # x, z, radius, depth (negative: a pile)
	var mine := -1
	for site: Dictionary in _sites:
		var p := Vector2(float(site["x"]), float(site["z"]))
		var h := _dig_of(site) if _dig_of(site) > 0.02 else -_pile_of(site)
		if absf(h) <= 0.02 or p.distance_to(c) > 4.0:
			continue
		if p == c:
			mine = near.size()
		near.append(Vector4(p.x, p.y, hole_radius(h) if h > 0.0 else 0.62 - h * 0.3, h))
	var half := ceili(radius * SPREAD / FINE) + 1
	var n := half * 2 + 1
	# one grid for the whole world, so that neighbours meet vertex to vertex
	var o := Vector2(roundf(c.x / FINE), roundf(c.y / FINE)) * FINE
	var pos := PackedVector3Array()
	var uv2 := PackedVector2Array()
	pos.resize(n * n)
	uv2.resize(n * n)
	var y0 := _height(c.x, c.y, false)
	for iz in n:
		for ix in n:
			var p := o + Vector2(ix - half, iz - half) * FINE
			var ground := _height(p.x, p.y, false)
			var form := _form(p, near)
			var y := ground + form.x
			pos[iz * n + ix] = Vector3(p.x - c.x, y - y0, p.y - c.y)
			uv2[iz * n + ix] = Vector2(_height(p.x, p.y, true) - y, form.y)
	var normals := PackedVector3Array()
	normals.resize(n * n)
	for iz in n:
		for ix in n:
			var l := pos[iz * n + maxi(ix - 1, 0)]
			var r := pos[iz * n + mini(ix + 1, n - 1)]
			var b := pos[maxi(iz - 1, 0) * n + ix]
			var f := pos[mini(iz + 1, n - 1) * n + ix]
			normals[iz * n + ix] = (f - b).cross(r - l).normalized()
	var index := PackedInt32Array()
	for iz in n - 1:
		for ix in n - 1:
			var a := iz * n + ix
			var p := o + Vector2(ix - half + 0.5, iz - half + 0.5) * FINE
			var best := 0
			var best_d := INF
			for i in near.size():
				var d := p.distance_to(Vector2(near[i].x, near[i].y)) / near[i].z
				if d < best_d:
					best_d = d
					best = i
			if best == mine and best_d < SPREAD:
				index.append_array([a, a + 1, a + n, a + 1, a + n + 1, a + n])
	if index.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv2
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = index
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = kind
	mi.mesh = st.commit()
	mi.material_override = _soil
	mi.position = Vector3(c.x, y0, c.y)
	_marks.add_child(mi)


## x: metres above (below) the dented ground at p; y: how far out of the nearest hole p is, 1 at its edge.
func _form(p: Vector2, near: Array[Vector4]) -> Vector2:
	var rough := sin(p.x * 11.3 + sin(p.y * 7.1) * 1.7) * cos(p.y * 9.7 + sin(p.x * 5.3)) \
		+ 0.6 * sin(p.x * 23.0 + p.y * 17.0) * cos(p.y * 29.0 - p.x * 13.0)
	var cut := 0.0
	var lip := 0.0
	var out := 9.0
	for h in near:
		var v := p - Vector2(h.x, h.y)
		var a := v.angle()
		var own := h.x * 1.7 + h.y * 2.3
		var d := v.length() / h.z
		if h.w < 0.0:
			out = minf(out, d)
			lip = maxf(lip, 0.03 * (1.0 - smoothstep(0.9, 1.4, d)))
			continue
		d *= 1.0 + 0.035 * sin(a * 3.0 + own) + 0.035 * sin(a * 7.0 - own)
		out = minf(out, d)
		cut = maxf(cut, minf(0.14 + h.w * 0.12, 0.26) * (1.0 - smoothstep(0.78, 0.99, d)))
		# most of it was thrown to one side
		var side := 0.45 + 0.9 * maxf(cos(a - own), 0.0)
		lip = maxf(lip, (0.05 + 0.07 * h.w) * side * smoothstep(1.0, 1.14, d) * (1.0 - smoothstep(1.18, SPREAD, d)))
	if out < 1.0 and cut > 0.0:
		return Vector2(-cut + rough * 0.026, out)
	return Vector2(lip + 0.012 + rough * 0.016 * (1.0 - smoothstep(1.2, SPREAD, out)), out)


func _dig_of(site: Dictionary) -> float:
	return float(site.get("dig", 0.0))


func _pile_of(site: Dictionary) -> float:
	return float(site.get("pile", 0.0))


func _has_soil() -> bool:
	var inv: Inventory = player.inventory
	if inv.hand != null and inv.hand.id == SOIL and inv.hand.count > 0:
		return true
	return inv.count_of(SOIL) > 0


func _spend_soil() -> void:
	var inv: Inventory = player.inventory
	if inv.hand != null and inv.hand.id == SOIL and inv.hand.count > 0:
		inv.hand.count -= 1
		if inv.hand.count <= 0:
			inv.hand = null
		inv.changed.emit()
		return
	inv.remove_item(SOIL, 1)


func _wear_tool() -> void:
	if player == null or player.inventory.hand == null:
		return
	var data: ItemData = player.inventory.hand.get_data()
	if data == null or not data.has_tag(&"tool_dig"):
		return
	if player.inventory.wear_hand(1):
		Events.toast(Loc.t("MSG_TOOL_BROKE", {"item": data.display_name()}), &"danger")
		Sfx.play(&"tool_break", null)


func _toast(code: StringName) -> void:
	var text := ""
	match code:
		&"wet":
			text = _line("WET", "Здесь вода.")
		&"cave":
			text = _line("CAVE", "Здесь копать нечего.")
		&"built":
			text = _line("BUILT", "Под постройкой не копают.")
		&"deep":
			text = _line("DEEP", "Дальше грунт не берётся.")
		&"high":
			text = _line("HIGH", "Выше уже не насыпать.")
		&"body":
			text = _line("BODY", "Здесь не встать.")
		&"empty":
			text = _line("EMPTY", "Нет земли, чтобы высыпать.")
		_:
			text = Loc.t("MSG_CANNOT_PLACE")
	Events.toast(text, &"warn")


func _line(suffix: String, text: String) -> String:
	var key := "GROUND_" + suffix
	_teach(key, text)
	return Loc.t(key)
