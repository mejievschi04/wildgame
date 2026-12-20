class_name ResourceNode
extends StaticBody3D
## Harvestable world node (tree, rock, bush, ...). Behaviour comes from data/resource_nodes.json:
##  hand_yield → gathered with [interact] (hold); hit_yield → LMB swing with a tool having hit_tag.

var node_id: String
var kind: StringName
var cfg: Dictionary = {}
var capacity := 1
var remaining := 1
var regrow_seconds := 0.0
var regrow_left := 0.0
var _cut := false

var _full_parts: Array[Node3D] = []
var _depleted_parts: Array[Node3D] = []
var _shape: CollisionShape3D
var _visual: Node3D
var _scattered_mesh: Mesh
var _scattered_basis := Basis.IDENTITY
var _scattered_scale := Vector3.ONE
var _scattered_bounds := AABB()


func setup(p_id: String, p_kind: StringName, size_scale: float = 1.0, yaw: float = 0.0) -> void:
	node_id = p_id
	kind = p_kind
	name = p_id
	cfg = ItemDB.get_node_kind(kind)
	capacity = int(cfg.get("capacity", 1))
	remaining = capacity
	regrow_seconds = float(cfg.get("regrow", 0.0))
	collision_layer = 1 if bool(cfg.get("blocking", true)) else 4
	collision_mask = 0
	add_to_group("interactable")
	add_to_group("persistent")
	add_to_group("resource_node")
	if kind in [&"sticks", &"stones"]:
		add_to_group("gather_pile")
	_visual = Node3D.new()
	_visual.rotation.y = yaw
	add_child(_visual)
	if _scattered_mesh:
		_build_scattered()
	else:
		_build(size_scale)
	_draw_range()
	_refresh()


## Tip a tundra spruce downwind. The yaw stays; the lean is the other two axes.
func set_lean(amount: float, axis: float) -> void:
	_visual.rotation.x = sin(axis) * amount
	_visual.rotation.z = cos(axis) * amount


## Keep the exact mesh, orientation and scale of the generated object.
func setup_scattered(id: String, resource_kind: StringName, mesh: Mesh, xf: Transform3D) -> void:
	add_to_group("scattered_resource")
	_scattered_mesh = mesh
	_scattered_basis = xf.basis.orthonormalized()
	_scattered_scale = xf.basis.get_scale()
	var bounds := mesh.get_aabb()
	_scattered_bounds = AABB(bounds.position * _scattered_scale, bounds.size * _scattered_scale)
	position = xf.origin
	setup(id, resource_kind)


func _build_scattered() -> void:
	var art := MeshInstance3D.new()
	art.mesh = _scattered_mesh
	art.basis = _scattered_basis.scaled_local(_scattered_scale)

	_visual.add_child(art)
	if kind != &"bush":
		_full(art)  # a gathered bush stays standing; only its berries come and go
	if bears_fruit():
		_add_berries(_scattered_scale.x)
	_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3.ONE))
	_shape.basis = _scattered_basis


## How far each kind is drawn, and whether it casts a shadow. Thousands of these stand round the player (every
## bush can be picked or cut): drawn at full detail out to 160 m with shadows they were ~16 M triangles a frame,
## most of them under the fog. Undergrowth now goes with the ferns' range for the quality setting; the few big
## rocks still carry far. Trees have their own LOD (TreeNode).
const DRAW_RANGE := {&"bush": 15.0, &"shrub": 15.0, &"wild_grass": 0.0, &"hazel": 25.0, &"sticks": 10.0,
	&"stones": 10.0, &"loose_stone": 30.0, &"deadwood": 45.0,
	&"coal_seam": 12.0, &"copper_nugget": 14.0, &"silver_flake": 16.0, &"gold_nugget": 18.0, &"diamond_crystal": 20.0}
const UNDERGROWTH := [&"bush", &"shrub", &"hazel", &"wild_grass", &"sticks", &"stones",
	&"coal_seam", &"copper_nugget", &"silver_flake", &"gold_nugget", &"diamond_crystal"]
## Nuggets and lumps lying on the ground. Picked up by hand; nothing here is broken out of a rock.
const MINERALS: Array[StringName] = [&"coal_seam", &"copper_nugget", &"silver_flake", &"gold_nugget", &"diamond_crystal"]


func _draw_range() -> void:
	if self is TreeNode or _visual == null:
		return
	var q := Settings.quality()
	var end := 160.0
	if DRAW_RANGE.has(kind):
		end = float(q.fern_range) + float(DRAW_RANGE[kind])
	var shadows: bool = kind not in UNDERGROWTH or (int(q.splits) >= 4 and kind != &"wild_grass")
	for gi: GeometryInstance3D in _visual.find_children("*", "GeometryInstance3D", true, false):
		gi.visibility_range_end = end
		gi.visibility_range_end_margin = 8.0
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if not shadows:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func get_save_id() -> String:
	return node_id


func is_modified() -> bool:
	return remaining != capacity or regrow_left > 0.0


func save_state() -> Dictionary:
	var state := {"r": remaining, "g": regrow_left}
	if _cut:
		state["cut"] = true
	return state


func load_state(d: Dictionary) -> void:
	remaining = clampi(int(d.get("r", capacity)), 0, capacity)
	_cut = bool(d.get("cut", false)) and remaining == 0
	regrow_left = float(d.get("g", 0.0))
	_refresh()


## A bush or a shrub: the player walks through it, and a building placed on it cuts it down.
func is_foliage() -> bool:
	return kind in [&"bush", &"shrub"]


## Hides the plant and drops its collision. Used when a structure is put down on top of it.
func cut_down() -> void:
	if not is_foliage() or _cut:
		return
	_cut = true
	remaining = 0
	if regrow_left <= 0.0 and regrow_seconds > 0.0:
		regrow_left = _paced_regrow()
	_refresh()


func get_display_name() -> String:
	return String(TranslationServer.translate("NODE_%s" % String(kind).to_upper()))


func get_interactions(player: Node) -> Array:
	if kind == &"shrub":
		if _cut or remaining <= 0:
			return []
		var blade := _blade(player)
		var text := Loc.t("ACT_HIT_BUSH") if blade else Loc.t("NEED_BLADE")
		return [{"action": &"primary_action", "text": text, "hold": 0.0, "enabled": blade, "swing": true}]
	if cfg.has("hand_yield"):
		if remaining <= 0:
			return [{"action": &"interact", "text": Loc.t("ACT_EMPTY"), "hold": 0.0, "enabled": false}]
		var key := "ACT_GATHER_%s" % String(kind).to_upper()
		if kind == &"bush" and not bears_fruit():
			key = "ACT_GATHER_FIBER"
		var acts := [{"action": &"interact", "text": Loc.t(key),
			"hold": float(cfg.get("hold", 0.5)), "enabled": true}]
		if kind == &"bush" and not _cut and _blade(player):
			acts.append({"action": &"primary_action", "text": Loc.t("ACT_HIT_BUSH"), "hold": 0.0, "enabled": true, "swing": true})
		return acts
	if cfg.has("hit_tag"):
		if remaining <= 0:
			return []
		var tag := StringName(str(cfg.hit_tag))
		var hand: ItemStack = player.inventory.hand
		var ok := hand != null and _takes(hand.get_data())
		var text := Loc.t("ACT_HIT_%s" % String(kind).to_upper()) if ok else Loc.t("NEED_%s" % String(tag).to_upper())
		return [{"action": &"primary_action", "text": text, "hold": 0.0, "enabled": ok, "swing": true}]
	return []


func perform_interaction(player: Node, action: StringName) -> void:
	if action != &"interact" or remaining <= 0 or not cfg.has("hand_yield"):
		return
	_give_hand_yield(player)
	_consume_one()
	Sfx.play(&"stone_knock" if kind in [&"stones", &"loose_stone"] or kind in MINERALS else &"rustle", global_position + Vector3.UP * 0.3, -4.0)


func _clock_day() -> int:
	var n: Node = self
	while n:
		if n is ForestWorld:
			var clock: DayNight = (n as ForestWorld).day_night
			return clock.day if clock != null else 1
		n = n.get_parent()
	return 1


func _paced_regrow() -> float:
	return DayPressure.regrow_for(kind, regrow_seconds, _clock_day())


func _give_hand_yield(player: Node) -> void:
	# The right tool in the pack doubles the take (a sickle for grain and flax, a digging stick for roots).
	var mult := 1
	var bonus_tag := StringName(str(cfg.get("bonus_tag", "")))
	if bonus_tag != &"" and player.inventory.has_tag(bonus_tag):
		mult = 2
	var more := 0
	var book := SkillBook.of(player)
	if book:
		more = book.gather_extra()
	var day := _clock_day()
	for id: String in (cfg.hand_yield as Dictionary).keys():
		var n := DayPressure.easy_yield(day, StringName(id), int(cfg.hand_yield[id]) * mult) + more
		if n > 0:
			player.give_item(StringName(id), n)
	SkillBook.note(player, &"gather")
	if kind == &"bush" and bears_fruit():
		var berries := DayPressure.easy_yield(day, &"berries", 1) + more
		if berries > 0:
			player.give_item(&"berries", berries)
	var extra: Dictionary = cfg.get("hand_bonus", {})  # e.g. a few seeds now and then
	for id: String in extra.keys():
		if randf() < float(extra[id]):
			player.give_item(StringName(id), 1)


## LMB swing with the equipped item. Returns true when the hit landed (tool wears).
func on_hit(player: Node, item: ItemData) -> bool:
	if kind in [&"shrub", &"bush"]:
		return _cut_shrub(player, item)
	if kind in [&"hazel", &"deadwood"]:
		if _cut or item == null or not item.is_equippable():
			return false
		var fiber := remaining * 2
		_cut = true
		remaining = 0
		if regrow_left <= 0.0:
			regrow_left = _paced_regrow()
		_refresh()
		if fiber > 0:
			player.give_item(&"fiber", _boosted(player, fiber))
			SkillBook.note(player, &"gather")
		Sfx.play(&"rustle", global_position)
		return true
	if remaining <= 0 or not cfg.has("hit_tag"):
		return false
	var tag := StringName(str(cfg.hit_tag))
	if not _takes(item):
		Events.toast(Loc.t("NEED_%s" % String(tag).to_upper()), &"warn")
		return false
	if kind == &"rock":
		_break_rock(player, item)
		return true
	_give(player, cfg.hit_yield)
	_roll_bonus(player)
	_consume_one()
	_shake()
	Sfx.play(&"axe_chop" if String(kind).begins_with("tree") else &"stone_knock", global_position + Vector3.UP * 1.0)
	return true


func _takes(item: ItemData) -> bool:
	if item == null:
		return false
	return item.has_tag(StringName(str(cfg.get("hit_tag", "")))) or (kind == &"clay" and item.has_tag(&"tool_dig"))


func _break_rock(player: Node, item: ItemData) -> void:
	var blows := mini(RockBreak.force(item), remaining)
	remaining -= blows
	RockBreak.pay(player, blows, remaining <= 0)
	var box := AssetLib.aabb(_full_parts[0])
	var middle: Vector3 = _visual.global_transform * (_full_parts[0].transform * box.get_center())
	var size := box.size * _full_parts[0].scale.x
	_refresh()
	if remaining > 0:
		_shake()
		RockBreak.strike(self, RockBreak.contact(player, self, middle), player)
	else:
		RockBreak.shatter(self, middle, size)


## A knife or an axe. A shrub is cut. A bush is picked and left standing.
func _blade(player: Node) -> bool:
	var hand: ItemStack = player.inventory.hand
	if hand == null:
		return false
	var d := hand.get_data()
	return d.has_tag(&"tool_axe") or d.has_tag(&"tool_knife")


## One bush in four carries berries. A shrub never does: it is only cut for fibre.
func bears_fruit() -> bool:
	return kind == &"bush" and absi(hash(node_id + "fruit")) % 4 == 0


## A blade takes a bush or a shrub down to the ground: fibre for what was left on it, a stick from the stems,
## and a bush's berries if it was bearing. It grows back like any other plant.
func _cut_shrub(player: Node, item: ItemData) -> bool:
	if _cut or (remaining <= 0 and kind != &"bush"):
		return false
	if item == null or not (item.has_tag(&"tool_axe") or item.has_tag(&"tool_knife")):
		Events.toast(Loc.t("NEED_BLADE"), &"warn")
		return false
	var take := maxi(remaining, 1) * 2
	player.give_item(&"stick", 1)
	if kind == &"bush" and bears_fruit() and remaining > 0:
		player.give_item(&"berries", 1)
	_cut = true
	remaining = 0
	if regrow_left <= 0.0:
		regrow_left = _paced_regrow()
	_refresh()
	if take > 0:
		player.give_item(&"fiber", _boosted(player, take))
		SkillBook.note(player, &"gather")
	Sfx.play(&"rustle", global_position)
	return true


func _add_berries(s: float) -> void:
	var berries := Node3D.new()
	_visual.add_child(berries)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(node_id + "berries")
	for i in 6:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.12, 0.58) * s
		var b := MeshInstance3D.new()
		b.mesh = AssetLib.coarse_mesh(AssetLib.item_model_path(&"berries"), 400)  # seen close when picked; the scan is 1200
		b.position = Vector3(cos(a) * r, rng.randf_range(0.2, 0.62) * s, sin(a) * r)
		b.rotation = Vector3(rng.randf_range(-0.35, 0.35), rng.randf() * TAU, rng.randf_range(-0.45, 0.45))
		b.scale = Vector3.ONE * rng.randf_range(2.4, 3.2) * s
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.visibility_range_end = 35.0
		berries.add_child(b)
	_full(berries)


## The same mesh you see in the pouch, stood in the world.
func _item_prop(id: StringName, at: Vector3, scl: float, yaw: float, tilt: Vector3) -> Node3D:
	var n := AssetLib.instance(AssetLib.item_model_path(id))
	n.position = at
	n.rotation = Vector3(tilt.x, yaw, tilt.z)
	n.scale = Vector3.ONE * scl
	return n


func simulate(seconds: float) -> void:
	if regrow_seconds <= 0.0 or remaining >= capacity or regrow_left <= 0.0:
		return
	regrow_left -= seconds
	if regrow_left > 0.0:
		return
	# A finished floor keeps its ground bare. The plant stays cut and looks again later, so
	# taking the floor down lets it come back; while the floor stands it does not push through.
	if is_foliage() and _under_floor():
		regrow_left = minf(regrow_seconds, 30.0)
		return
	regrow_left = 0.0
	_cut = false
	remaining = capacity
	_refresh()


func _under_floor() -> bool:
	var n: Node = self
	while n:
		if n is ForestWorld:
			return (n as ForestWorld).blocks_flora(global_position.x, global_position.z)
		n = n.get_parent()
	return false


func _boosted(player: Node, count: int) -> int:
	var book := SkillBook.of(player)
	return count + (book.gather_extra() if book != null and count > 0 else 0)


func _give(player: Node, yields: Dictionary) -> void:
	var extra := 0
	var book := SkillBook.of(player)
	if book:
		extra = book.gather_extra()
	for id: String in yields.keys():
		var n := int(yields[id])
		if n > 0:
			n += extra
		player.give_item(StringName(id), n)
	SkillBook.note(player, &"gather")


## Optional "hit_bonus": {item: chance} rolled after a hit that lands.
func _roll_bonus(player: Node) -> void:
	var bonus: Dictionary = cfg.get("hit_bonus", {})
	for id: String in bonus.keys():
		if randf() < float(bonus[id]):
			player.give_item(StringName(id), 1)


func _consume_one() -> void:
	remaining -= 1
	if regrow_seconds > 0.0 and regrow_left <= 0.0:
		regrow_left = _paced_regrow()
	_refresh()


func _set_simulating(active: bool) -> void:
	if active == is_in_group("slow_sim"):
		return
	if active:
		add_to_group("slow_sim")
		add_to_group("time_sim")
	else:
		remove_from_group("slow_sim")
		remove_from_group("time_sim")


func _refresh() -> void:
	_set_simulating(regrow_seconds > 0.0 and remaining < capacity and regrow_left > 0.0)
	_visual.visible = not _cut
	collision_layer = 1 if bool(cfg.get("blocking", true)) else 4
	var depleted := remaining <= 0
	var visible_parts := _full_parts.size()
	if kind == &"stones":
		visible_parts = ceili(float(visible_parts * remaining) / capacity)
	for i in _full_parts.size():
		_full_parts[i].visible = not depleted and i < visible_parts
	for p in _depleted_parts:
		p.visible = depleted
	if kind in [&"flint", &"obsidian", &"clay", &"deadwood"] or kind in MINERALS:
		var k := lerpf(0.45 if kind != &"deadwood" else 0.7, 1.0, float(remaining) / float(capacity))
		for p in _full_parts:
			p.scale = p.get_meta("base_scale", Vector3.ONE) * k
	if _shape:
		var hide_when_empty := kind != &"bush" and (_scattered_mesh != null or kind in [&"sticks", &"stones", &"mushroom", &"rock", &"flint", &"obsidian", &"clay", &"wild_grain", &"wild_carrot", &"herbs", &"flax", &"reeds"] or kind in MINERALS)
		var hide := _cut or (depleted and hide_when_empty)
		if hide:
			_shape.set_deferred("disabled", true)
		else:
			_shape.disabled = false
		if _scattered_mesh and not depleted:
			_shape.position = _scattered_basis * _scattered_bounds.get_center()
			(_shape.shape as BoxShape3D).size = _scattered_bounds.size.max(Vector3(0.32, 0.30, 0.32))
		if kind in [&"tree_pine", &"tree_birch"]:
			_shape.shape = _get_meta_shape("stump_shape") if depleted else _get_meta_shape("trunk_shape")
			_shape.position.y = (_shape.shape as CylinderShape3D).height * 0.5


func _get_meta_shape(key: String) -> Shape3D:
	return get_meta(key)


func _shake() -> void:
	if _visual == null:
		return
	var tw := create_tween()
	var base := _visual.position
	tw.tween_property(_visual, "position", base + Vector3(0.04, 0, 0.03), 0.04)
	tw.tween_property(_visual, "position", base - Vector3(0.03, 0, 0.04), 0.05)
	tw.tween_property(_visual, "position", base, 0.06)


func _full(n: Node3D) -> Node3D:
	_full_parts.append(n)
	n.set_meta("base_scale", n.scale)
	return n


func _depleted(n: Node3D) -> Node3D:
	_depleted_parts.append(n)
	return n


func _build(s: float) -> void:
	match kind:
		&"tree_pine", &"tree_birch":
			var species: StringName = &"alder"
			if kind == &"tree_pine":
				species = &"pine" if absi(hash(node_id + "sp")) % 10 < 3 else &"spruce"
			var tree_scale := s * AssetLib.TREE_MODEL_SCALE
			var tree := _art(AssetLib.pick(AssetLib.TREES[species], node_id), Vector3.ONE * tree_scale)
			_full(tree)
			var stump := _art(AssetLib.pick(AssetLib.TREES[&"stump"], node_id), Vector3.ONE * 0.5)
			_depleted(stump)
			_tree_shapes(maxf(AssetLib.aabb(tree).size.y * tree_scale, 6.0))
		&"rock":
			var rock := _art(AssetLib.pick(AssetLib.ROCKS[&"big"], node_id), Vector3.ONE * s)
			_full(rock)
			_shape = _aabb_shape(rock, s, 0.8)
			capacity = RockBreak.blows(AssetLib.aabb(rock).size * s, 8)
			remaining = capacity
		&"flint":
			var host := _art(AssetLib.pick(AssetLib.ROCKS[&"medium"], node_id), Vector3.ONE * s)
			_full(host)
			var dark := Color(0.32, 0.33, 0.37)
			for i in 3:
				var a := TAU * i / 3.0 + 0.5
				var nod := _art(AssetLib.ROCKS[&"small"][i % 3], Vector3.ONE * 2.6 * s)
				nod.position = Vector3(cos(a) * 0.45, 0.0, sin(a) * 0.4) * s
				nod.rotation = Vector3(0.4 * i, a, 0.2)
				_tint(nod, dark)
				_full(nod)
			_shape = _aabb_shape(host, s, 0.85)
		&"obsidian":
			_build_obsidian(s)
		&"bush":
			var rngb := RandomNumberGenerator.new()
			rngb.seed = hash(node_id + "bush")
			var leafy: Array = AssetLib.PLANTS[&"bush"]
			for i in 5:
				var sprig := _art(leafy[i % leafy.size()], Vector3.ONE * rngb.randf_range(1.5, 2.3) * s)
				var a := TAU * i / 5.0 + rngb.randf() * 0.4
				sprig.position = Vector3(cos(a), 0, sin(a)) * rngb.randf_range(0.05, 0.28) * s
				sprig.rotation.y = rngb.randf() * TAU
			if bears_fruit():
				_add_berries(s)
			_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(1.6, 1.0, 1.6) * s), Vector3(0, 0.45 * s, 0))
		&"shrub":
			var rngs := RandomNumberGenerator.new()
			rngs.seed = hash(node_id + "shrub")
			for i in 4:
				var sprig := _art(AssetLib.PLANTS[&"shrub"][i % 3], Vector3.ONE * rngs.randf_range(2.4, 3.2) * s)
				var a := TAU * i / 4.0
				sprig.position = Vector3(cos(a), 0, sin(a)) * rngs.randf_range(0.04, 0.22) * s
				sprig.rotation = Vector3(cos(a) * 0.3, rngs.randf() * TAU, sin(a) * 0.3)
				_full(sprig)
			_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(1.4, 1.1, 1.4) * s), Vector3(0, 0.5 * s, 0))
		&"sticks":
			var b1 := _art(AssetLib.pick(AssetLib.PLANTS[&"branches"], node_id), Vector3.ONE)
			_full(b1)
			var b2 := _art(AssetLib.pick(AssetLib.PLANTS[&"branches"], node_id + "b"), Vector3.ONE * 0.9)
			b2.rotation.y = 1.3
			b2.position = Vector3(0.15, 0.02, 0.1)
			_full(b2)
			_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(1.4, 0.5, 1.4)), Vector3(0, 0.2, 0))
		&"deadwood":
			# a dry twig bush standing out of the grass: breaking twigs off it gives sticks (TwigBush)
			var variant := absi(hash(node_id)) % TwigBush.VARIANTS
			var full := MeshInstance3D.new()
			full.mesh = TwigBush.mesh(variant)
			full.scale = Vector3.ONE * s
			_visual.add_child(full)
			_full(full)
			var stubs := MeshInstance3D.new()
			stubs.mesh = TwigBush.mesh(variant, true)
			stubs.scale = Vector3.ONE * s
			_visual.add_child(stubs)
			_depleted(stubs)
			_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(1.3, 1.2, 1.3) * s), Vector3(0, 0.6 * s, 0))
		&"stones":
			for i in 5:
				var a := TAU * i / 5.0 + 0.4
				var st := _art(AssetLib.ROCKS[&"small"][i % 3], Vector3.ONE * (2.0 + 0.4 * (i % 2)))
				st.position = Vector3(cos(a) * 0.22, 0.0, sin(a) * 0.2)
				st.rotation = Vector3(0, a * 2.0, 0)
				_full(st)
			_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(0.9, 0.45, 0.9)), Vector3(0, 0.15, 0))
		&"mushroom":
			var patch := Node3D.new()
			_visual.add_child(patch)
			var rngm := RandomNumberGenerator.new()
			rngm.seed = hash(node_id + "cap")
			var stem_m := Graybox.mat(Color(0.9, 0.84, 0.72), 0.65)
			var cap_m := Graybox.mat(Color(0.4, 0.22, 0.1), 0.55)
			var gill_m := Graybox.mat(Color(0.72, 0.58, 0.4), 0.7)
			for i in 4:
				var a := TAU * float(i) / 4.0 + rngm.randf_range(-0.4, 0.4)
				var r := rngm.randf_range(0.02, 0.16) * s
				var h := rngm.randf_range(0.11, 0.18) * s
				var cr := rngm.randf_range(0.07, 0.11) * s
				var at := Vector3(cos(a) * r, 0.0, sin(a) * r)
				var lean := Vector3(rngm.randf_range(-12.0, 12.0), 0.0, rngm.randf_range(-12.0, 12.0))
				Graybox.part_mat(patch, Graybox.cylinder(cr * 0.22, cr * 0.32, h, 8), stem_m, at + Vector3(0, h * 0.5, 0), lean)
				Graybox.part_mat(patch, Graybox.sphere(cr, 10), cap_m, at + Vector3(0, h + cr * 0.15, 0), lean, Vector3(1.15, 0.48, 1.15))
				Graybox.part_mat(patch, Graybox.cylinder(cr * 0.85, cr * 0.85, cr * 0.08, 10), gill_m, at + Vector3(0, h, 0), lean)
			_full(patch)
			_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(0.55, 0.4, 0.55)), Vector3(0, 0.16, 0))
		&"hazel":
			# A hazel bush: leafy sprigs with clusters of brown nuts in their husks.
			var rngh := RandomNumberGenerator.new()
			rngh.seed = hash(node_id + "hazel")
			for i in 11:
				var sprig := _art(AssetLib.PLANTS[&"shrub"][i % 3], Vector3.ONE * rngh.randf_range(3.0, 4.0) * s)
				var a := TAU * i / 11.0 + rngh.randf() * 0.4
				sprig.position = Vector3(cos(a), 0, sin(a)) * rngh.randf_range(0.1, 0.45) * s
				sprig.rotation = Vector3(cos(a) * 0.3, rngh.randf() * TAU, sin(a) * 0.3)
			var nuts := Node3D.new()
			_visual.add_child(nuts)
			for i in 7:
				var a := rngh.randf() * TAU
				var r := rngh.randf_range(0.18, 0.62) * s
				nuts.add_child(_item_prop(&"hazelnuts", Vector3(cos(a) * r, rngh.randf_range(0.28, 0.78) * s, sin(a) * r),
					rngh.randf_range(2.6, 3.6) * s, rngh.randf() * TAU,
					Vector3(rngh.randf_range(-0.5, 0.15), 0.0, rngh.randf_range(-0.4, 0.4))))
			_full(nuts)
			_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(1.8, 1.2, 1.8) * s), Vector3(0, 0.55 * s, 0))
		&"coal_seam", &"copper_nugget", &"silver_flake", &"gold_nugget", &"diamond_crystal":
			_build_mineral(s)
		&"wild_grain", &"wild_carrot", &"herbs", &"flax", &"reeds", &"clay":
			var plant := Node3D.new()
			_visual.add_child(plant)
			WildPlants.build(kind, plant, hash(node_id), s)
			_full(plant)
			var h: float = {&"reeds": 1.6, &"flax": 0.7, &"wild_grain": 0.8, &"clay": 0.3}.get(kind, 0.5)
			_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(1.1, h, 1.1) * s), Vector3(0, h * 0.5 * s, 0))


func _art(path: String, scl: Vector3) -> Node3D:
	var n := AssetLib.instance(path)
	n.scale = scl
	_visual.add_child(n)
	return n


func _mesh_box(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	if root is MeshInstance3D and (root as MeshInstance3D).mesh:
		box = (root as MeshInstance3D).get_aabb()
		first = false
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != root:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var b := xf * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _aabb_shape(art: Node3D, s: float, shrink: float) -> CollisionShape3D:
	var box := _mesh_box(art)
	if box.size.length() < 0.05:
		box = AssetLib.aabb(art)
	if box.size.length() < 0.05:
		box = AABB(Vector3(-0.45, 0.0, -0.45), Vector3(0.9, 0.7, 0.9))
	var size := (box.size * s * shrink).max(Vector3(0.35, 0.28, 0.35))
	var cs := Graybox.add_shape(self, Graybox.box_shape(size), Basis(Vector3.UP, _visual.rotation.y) * ((box.position + box.size * 0.5) * s))
	cs.rotation.y = _visual.rotation.y
	return cs


func _tint(root: Node3D, c: Color, rough := -1.0, emission := 0.0) -> void:
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi.mesh.surface_get_material(0)
		if m is BaseMaterial3D:
			var d := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
			d.albedo_color = c
			if rough >= 0.0:
				d.roughness_texture = null
				d.metallic_texture = null
				d.roughness = rough
				d.metallic = 0.85 if rough < 0.5 else 0.0
			if emission > 0.0:
				d.emission_enabled = true
				d.emission = c
				d.emission_energy_multiplier = emission
			mi.material_override = d


static var _glass: StandardMaterial3D


## Volcanic glass: nearly black, sharp-edged and shiny where it broke.
static func _obsidian_glass() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.albedo_color = Color(0.022, 0.024, 0.032)
		_glass.roughness = 0.09
		_glass.metallic_specular = 0.85
		_glass.rim_enabled = true
		_glass.rim = 0.35
		_glass.rim_tint = 0.2
	return _glass


## A dull dark host stone with blocks of glass broken out of it.
func _build_obsidian(s: float) -> void:
	var host := _art(AssetLib.pick(AssetLib.ROCKS[&"medium"], node_id), Vector3.ONE * s)
	_tint(host, Color(0.2, 0.195, 0.2))
	_full(host)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(node_id + "glass")
	var glass := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_obsidian_glass())
	_glass_block(st, Vector3(0.0, -0.12, 0.0), 0.34, rng.randf_range(0.72, 0.9), 0.1, rng)
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf_range(-0.25, 0.25)
		var r := rng.randf_range(0.34, 0.62)
		_glass_block(st, Vector3(cos(a) * r, -0.1, sin(a) * r), rng.randf_range(0.13, 0.25),
			rng.randf_range(0.24, 0.62), rng.randf_range(0.15, 0.5), rng)
	for i in 9:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.65, 1.0)
		_glass_block(st, Vector3(cos(a) * r, -0.02, sin(a) * r), rng.randf_range(0.04, 0.08), rng.randf_range(0.05, 0.11), 0.6, rng)
	glass.mesh = st.commit()
	glass.scale = Vector3.ONE * s
	_visual.add_child(glass)
	_full(glass)
	_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(1.15, 0.8, 1.15) * s), Vector3(0, 0.36 * s, 0))


## One broken block: an uneven five- or six-sided stump, wider at the waist, cut off at a slant. Every face is flat.
static func _glass_block(st: SurfaceTool, at: Vector3, radius: float, height: float, lean: float, rng: RandomNumberGenerator) -> void:
	var sides := rng.randi_range(5, 6)
	var out := Vector3(at.x, 0.0, at.z).normalized() * lean * height
	var slant := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.25, 0.7)
	var rings: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
	for i in sides:
		var a := TAU * (i + rng.randf_range(-0.22, 0.22)) / sides
		var dir := Vector3(cos(a), 0.0, sin(a))
		var waist := rng.randf_range(0.9, 1.15)
		var crown := rng.randf_range(0.45, 0.75)
		rings[0].append(at + dir * radius * 0.9)
		rings[1].append(at + dir * radius * waist + out * 0.45 + Vector3.UP * height * rng.randf_range(0.35, 0.55))
		rings[2].append(at + dir * radius * crown + out + Vector3.UP * (height + slant.dot(Vector2(dir.x, dir.z)) * radius))
	var tip := Vector3.ZERO
	for p: Vector3 in rings[2]:
		tip += p / float(sides)
	var mid := at + out * 0.5 + Vector3.UP * height * 0.5
	for i in sides:
		var j := (i + 1) % sides
		for k in 2:
			_glass_face(st, rings[k][i], rings[k][j], rings[k + 1][j], mid)
			_glass_face(st, rings[k][i], rings[k + 1][j], rings[k + 1][i], mid)
		_glass_face(st, rings[2][i], rings[2][j], tip, mid)


static func _glass_face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, inside: Vector3) -> void:
	var n := (b - a).cross(c - a).normalized()
	var outward := (a + b + c) / 3.0 - inside
	var flip := n.dot(outward) < 0.0
	st.set_normal(-n if flip else n)
	st.add_vertex(a)
	st.add_vertex(b if flip else c)
	st.add_vertex(c if flip else b)


## A pocket of gravel with the find sitting on it: coal, native metal, or a loose crystal.
func _build_mineral(s: float) -> void:
	var look := _mineral_look()
	var gravel := int(look.gravel)
	for i in gravel:
		var a := TAU * float(i) / float(gravel)
		var st := _art(AssetLib.ROCKS[&"small"][i % 3], Vector3.ONE * float(look.gscale) * s)
		st.position = Vector3(cos(a) * 0.16, 0.0, sin(a) * 0.14) * s
		st.rotation = Vector3(0.2 * i, a, 0.1)
		var host: Color = look.host
		if i == 0 and (look.stain as Color).a > 0.5:
			host = look.stain
		_tint(st, host)
		_full(st)
	for i in int(look.count):
		var a := TAU * (float(i) + 0.5) / float(maxi(int(look.count), 1))
		var st := _art(AssetLib.ROCKS[&"small"][(i + 1) % 3], Vector3.ONE * float(look.nscale) * s)
		st.position = Vector3(cos(a) * 0.1, 0.04, sin(a) * 0.08) * s
		st.rotation = Vector3(0.5, a * 1.7, 0.3)
		_tint(st, look.ore as Color, float(look.rough), float(look.glow))
		_full(st)
	if bool(look.gem):
		var shard := Node3D.new()
		_visual.add_child(shard)
		Graybox.part_mat(shard, Graybox.box(Vector3(0.045, 0.11, 0.04)),
			Graybox.mat(look.ore as Color, 0.08, 0.55),
			Vector3(0.02, 0.1, 0.0) * s, Vector3(24, 30, 48), Vector3.ONE * s)
		_full(shard)
	_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(0.55, 0.28, 0.55) * s), Vector3(0, 0.1 * s, 0))


func _mineral_look() -> Dictionary:
	match kind:
		&"coal_seam":
			return {"host": Color(0.28, 0.26, 0.24), "ore": Color(0.07, 0.07, 0.075), "stain": Color(0, 0, 0, 0),
				"gravel": 3, "count": 3, "gscale": 2.1, "nscale": 1.45, "rough": 0.92, "glow": 0.0, "gem": false}
		&"copper_nugget":
			return {"host": Color(0.45, 0.42, 0.38), "ore": Color(0.74, 0.38, 0.2), "stain": Color(0.25, 0.46, 0.3),
				"gravel": 3, "count": 2, "gscale": 2.0, "nscale": 1.35, "rough": 0.32, "glow": 0.0, "gem": false}
		&"silver_flake":
			return {"host": Color(0.48, 0.49, 0.5), "ore": Color(0.84, 0.86, 0.88), "stain": Color(0, 0, 0, 0),
				"gravel": 2, "count": 2, "gscale": 1.8, "nscale": 1.05, "rough": 0.22, "glow": 0.0, "gem": false}
		&"gold_nugget":
			return {"host": Color(0.5, 0.45, 0.36), "ore": Color(0.86, 0.66, 0.2), "stain": Color(0, 0, 0, 0),
				"gravel": 3, "count": 2, "gscale": 1.9, "nscale": 1.2, "rough": 0.28, "glow": 0.0, "gem": false}
		_:
			return {"host": Color(0.5, 0.5, 0.48), "ore": Color(0.78, 0.9, 0.96), "stain": Color(0, 0, 0, 0),
				"gravel": 2, "count": 0, "gscale": 1.7, "nscale": 1.0, "rough": 0.12, "glow": 0.4, "gem": true}


func _tree_shapes(h: float) -> void:
	set_meta("trunk_shape", Graybox.cyl_shape(0.38 * AssetLib.TREE_MODEL_SCALE, h))
	set_meta("stump_shape", Graybox.cyl_shape(0.36, 0.6))
	_shape = Graybox.add_shape(self, get_meta("trunk_shape"), Vector3(0, h * 0.5, 0))
