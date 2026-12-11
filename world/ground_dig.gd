class_name GroundDig
extends Node
## Dig and place one block of ground. The valley is a heightmap, so a block is one terrain
## cell (about two metres across) and one metre thick. The digging stick lifts that layer
## into the pack as soil; with the soil in hand the same click lays it back.
## This is not mining. Rocks, loose stones and ore seams are left to their own rules.

const SOIL := &"soil"
const STEP := 1.0
const MAX_STEP := 8
const STAMINA := 6.0
const COOLDOWN := 0.32
const REACH := 2.7  # the same reach as the player's interaction ray

var world: ForestWorld
var player
var _base: Dictionary = {}  # bake index -> height before the first edit
var _steps: Dictionary = {}  # bake index -> metres of soil added (negative when dug)
var _cool := 0.0
var _ghost: MeshInstance3D
var _ghost_mat: StandardMaterial3D


static func ensure_items() -> void:
	var name_key := "ITEM_" + String(SOIL).to_upper()
	_teach(name_key, "Земля")
	_teach(name_key + "_DESC", "Вынутый грунт. Возьмите в руку и положите обратно.")
	if ItemDB.items.has(SOIL):
		return
	ItemDB.items[SOIL] = ItemData.from_dict({
		"id": "soil",
		"category": "resource",
		"weight": 2.4,
		"max_stack": 10,
		"tags": ["equippable", "ground_block"],
		"damage": 1,
		"icon": "#6b5344",
	})


## &"dig" for the digging stick, &"place" for a block of soil, &"" for everything else.
static func action_for(item: ItemData) -> StringName:
	if item == null:
		return &""
	if item.id == SOIL or item.has_tag(&"ground_block"):
		return &"place"
	if item.has_tag(&"tool_hoe"):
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


## Primary click, and only when the hand and the ground agree. Anything else (a tree, an animal,
## a rock) is left for the swing, which does not mine stone.
static func try_use(p) -> bool:
	ensure_items()
	if p == null or p.world == null or p.dead or not p.input_enabled:
		return false
	if p.placement.active or p.build.active:
		return false
	var item: ItemData = p.inventory.hand.get_data() if p.inventory.hand else null
	var act := action_for(item)
	if act == &"":
		return false
	var hit := _terrain_hit(p)
	if hit.is_empty():
		return false
	var dig := attach(p)
	if dig == null:
		return false
	if dig._cool > 0.0:
		return true
	var placing := act == &"place"
	var cell := dig._aim_cell(hit.position, hit.normal, placing)
	var why := dig._why(cell, placing)
	if why != &"":
		dig._toast(why)
		return true
	if not p.stats.use_stamina(STAMINA):
		Events.toast(Loc.t("MSG_NO_STAMINA"), &"warn")
		return true
	var ok := dig.place_cell(cell, false) if placing else dig.dig_cell(cell, false)
	if ok:
		dig._cool = COOLDOWN
		p._noise_burst = maxf(p._noise_burst, 0.55)
	return true


static func save_of(w: ForestWorld) -> Dictionary:
	var dig := w.get_node_or_null("GroundDig") as GroundDig if w else null
	return dig.save_state() if dig else {"v": []}


static func apply_saved(w: ForestWorld, data: Dictionary) -> void:
	if w == null:
		return
	var dig := w.get_node_or_null("GroundDig") as GroundDig
	if dig == null:
		var rows: Array = data.get("v", [])
		if rows.is_empty():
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
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat.albedo_color = Color(0.45, 0.72, 0.38, 0.38)
	var mesh := BoxMesh.new()
	var side := ForestWorld.BAKE_CELL * 0.92
	mesh.size = Vector3(side, 0.07, side)
	_ghost = MeshInstance3D.new()
	_ghost.name = "DigGhost"
	_ghost.mesh = mesh
	_ghost.material_override = _ghost_mat
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.visible = false
	add_child(_ghost)


func _exit_tree() -> void:
	_revert_all()


func _physics_process(delta: float) -> void:
	_cool = maxf(_cool - delta, 0.0)
	_aim_ghost()


func dig_cell(cell: Vector2i, tell := true) -> bool:
	ensure_items()
	var why := _why(cell, false)
	if why != &"":
		if tell:
			_toast(why)
		return false
	_shift(cell, -1)
	if player:
		player.give_item(SOIL, 1)
		_wear_hoe()
		SkillBook.note(player, &"gather")
	var c := center_of(cell)
	Sfx.play(&"rustle", Vector3(c.x, world.height_at(c.x, c.y) if world else 0.0, c.y), -6.0)
	return true


func place_cell(cell: Vector2i, tell := true) -> bool:
	ensure_items()
	var why := _why(cell, true)
	if why != &"":
		if tell:
			_toast(why)
		return false
	if player and not _has_soil():
		if tell:
			_toast(&"empty")
		return false
	_shift(cell, 1)
	if player:
		_spend_soil()
	var c := center_of(cell)
	Sfx.play(&"place", Vector3(c.x, world.height_at(c.x, c.y) if world else 0.0, c.y))
	return true


func save_state() -> Dictionary:
	var rows: Array = []
	for key in _steps.keys():
		var step := int(_steps[key])
		if step != 0:
			rows.append([int(key), step])
	return {"v": rows}


func load_state(data: Dictionary) -> void:
	var had := not _steps.is_empty()
	_revert_all()
	var focus := Vector3.ZERO
	var any := false
	for row in data.get("v", []):
		if not row is Array or (row as Array).size() < 2:
			continue
		var i := int(row[0])
		var step := int(row[1])
		if step == 0 or i < 0 or i >= ForestWorld._bake.size():
			continue
		_base[i] = ForestWorld._bake[i]
		_steps[i] = step
		ForestWorld._bake[i] = float(_base[i]) + float(step) * STEP
		if not any:
			var ix := i % ForestWorld.BAKE_N
			var iz := int(i / ForestWorld.BAKE_N)
			focus = Vector3(-ForestWorld.HALF + ix * ForestWorld.BAKE_CELL, ForestWorld._bake[i],
				-ForestWorld.HALF + iz * ForestWorld.BAKE_CELL)
		any = true
	if had or any:
		if not any and player:
			focus = player.global_position
		_flush(focus)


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
				var placing := act == &"place"
				var cell := _aim_cell(hit.position, hit.normal, placing)
				var c := center_of(cell)
				var y := world.height_at(c.x, c.y) if world else 0.0
				_ghost.global_position = Vector3(c.x, y + 0.05, c.y)
				var ok := _why(cell, placing) == &""
				_ghost_mat.albedo_color = Color(0.42, 0.74, 0.38, 0.4) if ok else Color(0.82, 0.28, 0.22, 0.42)
				show = true
	_ghost.visible = show


func _aim_cell(point: Vector3, normal: Vector3, placing: bool) -> Vector2i:
	var p := point
	if placing and normal.y < 0.65:
		var flat := Vector3(normal.x, 0.0, normal.z)
		if flat.length_squared() > 0.0001:
			p += flat.normalized() * ForestWorld.BAKE_CELL * 0.55
	else:
		p -= normal * 0.08
	return cell_of(p.x, p.z)


func _why(cell: Vector2i, placing: bool) -> StringName:
	if world == null or ForestWorld._bake.size() != ForestWorld.BAKE_N * ForestWorld.BAKE_N:
		return &"cave"
	var c := center_of(cell)
	if _in_cave(c):
		return &"cave"
	# Wetness follows the ground before it was dug, so a hole can be filled back
	# even when its floor sits under the water line.
	var natural := _natural_top(cell)
	var y := world.height_at(c.x, c.y)
	if natural <= ForestWorld.WATER_LEVEL + 0.25:
		return &"wet"
	if world.submersion_depth(Vector3(c.x, natural + 0.3, c.y)) > 0.08:
		return &"wet"
	if _structure_on(cell, y):
		return &"built"
	if not _within(cell, 1 if placing else -1):
		return &"high" if placing else &"deep"
	if placing and _body_blocks(cell, y + STEP):
		return &"body"
	if placing and player and not _has_soil():
		return &"empty"
	return &""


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


func _body_blocks(cell: Vector2i, new_top: float) -> bool:
	if player == null:
		return false
	if cell_of(player.global_position.x, player.global_position.z) != cell:
		return false
	var feet: float = player.global_position.y
	return new_top > feet + 0.08 and new_top < feet + 1.9


func _within(cell: Vector2i, delta: int) -> bool:
	for i in _corners(cell):
		var step := int(_steps.get(i, 0)) + delta
		if step < -MAX_STEP or step > MAX_STEP:
			return false
	return true


func _natural_top(cell: Vector2i) -> float:
	var corners := _corners(cell)
	# The cell centre sits on the diagonal between these two corners.
	return (_corner_base(corners[1]) + _corner_base(corners[2])) * 0.5


func _corner_base(i: int) -> float:
	return float(_base[i]) if _base.has(i) else ForestWorld._bake[i]


func _corners(cell: Vector2i) -> Array[int]:
	var n := ForestWorld.BAKE_N
	var ix := cell.x
	var iz := cell.y
	return [iz * n + ix, iz * n + ix + 1, (iz + 1) * n + ix, (iz + 1) * n + ix + 1]


func _shift(cell: Vector2i, delta: int) -> void:
	var bake := ForestWorld._bake
	for i in _corners(cell):
		if not _base.has(i):
			_base[i] = bake[i]
			_steps[i] = 0
		var step := int(_steps[i]) + delta
		if step == 0:
			bake[i] = float(_base[i])
			_steps.erase(i)
			_base.erase(i)
		else:
			_steps[i] = step
			bake[i] = float(_base[i]) + float(step) * STEP
	var c := center_of(cell)
	_flush(Vector3(c.x, world.height_at(c.x, c.y) if world else 0.0, c.y))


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


func _wear_hoe() -> void:
	if player == null or player.inventory.hand == null:
		return
	var data: ItemData = player.inventory.hand.get_data()
	if data == null or not data.has_tag(&"tool_hoe"):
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
			text = _line("HIGH", "Выше уже не положить.")
		&"body":
			text = _line("BODY", "Здесь не встать.")
		&"empty":
			text = _line("EMPTY", "Нет земли, чтобы положить.")
		_:
			text = Loc.t("MSG_CANNOT_PLACE")
	Events.toast(text, &"warn")


func _line(suffix: String, text: String) -> String:
	var key := "GROUND_" + suffix
	_teach(key, text)
	return Loc.t(key)
