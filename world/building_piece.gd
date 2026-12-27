class_name BuildingPiece
extends StaticBody3D
## One modular building piece (data/building_pieces.json). Lifecycle:
##   blueprint (translucent, soft collision) → materials delivered in stages → built (solid).
## Structural support (GDD §9, simplified): foundation rests on terrain; walls/pillars/doors rest on
## a foundation; a roof rests on ≥1 remaining wall/pillar; a gable rests on a roof. Losing support collapses
## dependents.
## Visuals (BuildingVisuals) go up in construction STAGES as materials are delivered, and built pieces can be
## UPGRADED through material tiers (wattle -> logs -> stone, ...): more health, warmer walls.

const FOUNDATION_H := 0.3
const WALL_H := 2.2
const GRID := 2.0
## Thin walk deck. The terrain pad is kept just under it so the capsule stands on one surface.
const DECK_H := 0.05
const FLOOR_TOP := 0.06
const PAD_CLEAR := 0.08
const DOOR_W := 1.0
const DOOR_H := 1.95
const DRY_TIME := 600.0
const DRY_SLOTS := 4
const REPAIR_FRACTION := 0.4

var structure_type: StringName = &"piece"
var structure_id := ""
var piece_id: StringName
var def: Dictionary = {}
var built := false
var delivered: Dictionary = {}  # StringName -> int
## Logs are never in the pack: they are carried on the shoulder and laid in one at a time.
const LOG := &"log"
## Logs already laid in toward the next tier (StringName -> int).
var upgrade_delivered: Dictionary = {}
var max_health := 100.0
var health := 100.0
var supported_by: Array[String] = []
var door_open := false
## Set down finished out of a kit from the bag: it was paid for in the kit's own materials, not in `cost`.
var from_kit := false
var storage: Inventory
var drying: Array = []  # [{id, t}]
## Rain catcher: clean water held in the hide (units; one fills a waterskin or slakes ~30 thirst).
var water := 0.0
const CATCH_MAX := 4.0
const CATCH_HOURS := 1.5  # hours of steady rain to fill it
## Material tier (0 = base). Tier definitions: def.tiers[tier - 1] = {name, cost, health (multiplier), warmth}.
var tier := 0
## Crops when this is a garden bed (see FarmPlot).
var farm: FarmPlot

var _visual: Node3D
var _hinge: Node3D  # door only
var _dry_root: Node3D
var _stages_shown := -1  # construction stages currently shown as real material


# ---------------------------------------------------------------- setup

## Called by ForestWorld.spawn_structure before the node enters the tree.
func pre_setup(state: Dictionary) -> void:
	piece_id = StringName(str(state.get("piece", "foundation")))
	from_kit = bool(state.get("kit", false))
	def = ItemDB.get_piece(piece_id)
	tier = clampi(int(state.get("tier", 0)), 0, max_tier())
	max_health = _tier_health()
	health = max_health
	if def.has("slots"):
		storage = Inventory.new(int(def.slots))
	if piece_id == &"garden_bed":
		farm = FarmPlot.new(self)


func _ready() -> void:
	add_to_group("interactable")
	add_to_group("structure")
	add_to_group("building")
	add_to_group("time_sim")
	collision_mask = 0
	_make_visual()
	_build_collision()
	_refresh()


func _make_visual() -> void:
	if _visual:
		_visual.queue_free()
	_visual = BuildingPiece.build_visual(piece_id, tier, hash(structure_id))
	add_child(_visual)
	if is_cover() or piece_id in [&"canopy", &"house", &"hut", &"longhouse"]:
		for mesh: MeshInstance3D in _visual.find_children("*","MeshInstance3D",true,false):
			mesh.material_overlay = Vegetation.snow_overlay()
	_hinge = _visual.get_node_or_null("Hinge")
	_dry_root = _visual.get_node_or_null("DryRoot")
	_stages_shown = -1
	if farm:
		farm.attach(_visual)


# ---------------------------------------------------------------- tiers

func tiers() -> Array:
	return def.get("tiers", [])


func max_tier() -> int:
	return tiers().size()


func _tier_def(t: int) -> Dictionary:
	return tiers()[t - 1] if t > 0 and t <= tiers().size() else {}


func _tier_health() -> float:
	return float(def.get("health", 100)) * float(_tier_def(tier).get("health", 1.0))


## Extra warmth (°C) this piece adds to a roofed room at its current tier.
func warmth() -> float:
	if not built:
		return 0.0
	return float(def.get("warmth", 0.0)) + float(_tier_def(tier).get("warmth", 0.0))


## Materials for the next tier as {StringName: int}; empty when fully upgraded.
func upgrade_cost() -> Dictionary:
	var out := {}
	var c: Dictionary = _tier_def(tier + 1).get("cost", {})
	for k: String in c.keys():
		out[StringName(k)] = int(c[k])
	return out


## Logs the next tier still needs laid in by hand.
func upgrade_logs_missing() -> int:
	return maxi(int(upgrade_cost().get(LOG, 0)) - int(upgrade_delivered.get(LOG, 0)), 0)


## All logs laid in, a hammer and the rest of the cost in the pack.
func can_upgrade(inv: Inventory) -> bool:
	if not built or tier >= max_tier() or not inv.has_tag(&"tool_hammer") or upgrade_logs_missing() > 0:
		return false
	var c := upgrade_cost()
	for id: StringName in c.keys():
		if id != LOG and inv.count_of(id) < int(c[id]):
			return false
	return true


## Lays one carried log in toward the next tier. Returns true when a log was laid.
func place_upgrade_log(player: Node) -> bool:
	if not built or tier >= max_tier() or upgrade_logs_missing() <= 0 or not _take_log(player):
		return false
	upgrade_delivered[LOG] = int(upgrade_delivered.get(LOG, 0)) + 1
	return true


## Rebuilds the piece in the next material tier: the new structure goes up stage by stage in front of you.
func upgrade(inv: Inventory) -> bool:
	if not can_upgrade(inv):
		return false
	var c := upgrade_cost()
	for id: StringName in c.keys():
		if id != LOG:
			inv.remove_item(id, int(c[id]))
	upgrade_delivered.clear()
	var ratio := health / max_health
	tier += 1
	max_health = _tier_health()
	health = max_health * maxf(ratio, 0.5) if ratio < 1.0 else max_health
	_make_visual()
	_rebuild_collision()
	_refresh(false)
	if is_inside_tree():
		var n := stage_count()
		var nodes := BuildingVisuals.stage_nodes(_visual)
		var gap := minf(0.3, 1.8 / n)  # the whole rebuild takes about as long, however many stages
		for i in n:
			for s: Node3D in nodes.get(i, []):
				s.scale = Vector3(1, 0.001, 1)
			get_tree().create_timer(gap * i + 0.05).timeout.connect(_reveal_stage.bind(i, i == n - 1))
		Events.toast(Loc.t("MSG_UPGRADED", {"name": display_name()}), &"good")
	return true


func stage_count() -> int:
	return int(_visual.get_meta("stages", 1)) if _visual else 1


## Construction stages already standing in real materials: proportional to what has been delivered.
func stages_done() -> int:
	if built:
		return stage_count()
	var total := 0
	var have := 0
	var c := cost()
	for id: StringName in c.keys():
		total += int(c[id])
		have += mini(int(delivered.get(id, 0)), int(c[id]))
	if total <= 0:
		return 0
	return mini(floori(float(have) / total * stage_count()), stage_count())


func needs_support() -> bool:
	return str(def.get("snap", "")) in ["edge", "corner", "top", "doorway", "gable", "face"]


func piece_class() -> String:
	return str(def.get("class", ""))


## Flat bay cover: thatch, leaves or logs. Same socket as the grass roof.
func is_cover() -> bool:
	return piece_class() == "roof"


func provides_support() -> bool:
	return bool(def.get("support", false))


func display_name() -> String:
	var key := "BUILD_%s" % String(piece_id).to_upper()
	if tier > 0 and Loc.has_key("%s_T%d" % [key, tier]):
		return Loc.t("%s_T%d" % [key, tier])
	return Loc.t(key)


func get_display_name() -> String:
	return display_name()


# ---------------------------------------------------------------- materials

func cost() -> Dictionary:
	return ItemDB.piece_cost(piece_id)


func missing() -> Dictionary:
	var out := {}
	var c := cost()
	for id: StringName in c.keys():
		var m := int(c[id]) - int(delivered.get(id, 0))
		if m > 0:
			out[id] = m
	return out


func missing_logs() -> int:
	return int(missing().get(LOG, 0))


## Pack materials still missing (everything but logs).
func missing_from_pack() -> Dictionary:
	var m := missing()
	m.erase(LOG)
	return m


func can_deliver(inv: Inventory) -> bool:
	var m := missing_from_pack()
	for id: StringName in m.keys():
		if inv.count_of(id) > 0:
			return true
	return false


## Moves as many missing pack materials as possible from the inventory. Returns true when completed.
func deliver_from(inv: Inventory) -> bool:
	var m := missing_from_pack()
	for id: StringName in m.keys():
		var n := mini(inv.count_of(id), int(m[id]))
		if n > 0 and inv.remove_item(id, n):
			delivered[id] = int(delivered.get(id, 0)) + n
	return _settle()


## Lays one log from the player's shoulder into the blueprint. Returns true when a log was laid.
func place_log(player: Node) -> bool:
	if built or missing_logs() <= 0 or not _take_log(player):
		return false
	delivered[LOG] = int(delivered.get(LOG, 0)) + 1
	_settle()
	return true


func _settle() -> bool:
	if missing().is_empty():
		complete()
		return true
	_refresh()
	return false


static func carried_logs_of(player: Node) -> int:
	var n: Variant = player.get("carried_logs")
	return int(n) if n != null else 0


func _take_log(player: Node) -> bool:
	return carried_logs_of(player) > 0 and player.has_method("take_carried_logs") and int(player.take_carried_logs(1)) >= 1


func complete() -> void:
	built = true
	delivered.clear()
	health = max_health
	_refresh()
	_arm_trap()
	_claim_ground()
	if is_inside_tree() and ForestWorld.is_player_structure(structure_id):
		SkillBook.note(get_tree().get_first_node_in_group("player"), &"build")
	if def.has("structure") and is_inside_tree():
		call_deferred("_finish_structure")


func _finish_structure() -> void:
	var home := _world()
	if home == null or is_queued_for_deletion():
		return
	var target := StringName(str(def.structure))
	var xf := global_transform
	var id := structure_id
	# Free the name before spawning the completed structure with the same save ID.
	name = id + "_blueprint"
	home.spawn_structure(target, xf, {}, id)
	queue_free()


## Refund for dismantling/collapse: blueprints return everything delivered, built pieces a ratio of cost.
## Logs laid in toward an upgrade come back whole.
func refund(ratio: float) -> Dictionary:
	if not built:
		return delivered.duplicate()
	var out := {}
	var c := cost().duplicate()
	var kit := ItemDB.get_recipe(StringName("%s_kit" % piece_id)) if from_kit else null
	if kit:   # else six billets of wood would come back as three whole logs
		c.clear()
		for id: StringName in kit.ingredients.keys():
			c[id] = int(kit.ingredients[id])
	for t in range(1, tier + 1):  # upgrades are part of what the piece is made of
		for k: String in (_tier_def(t).get("cost", {}) as Dictionary).keys():
			c[StringName(k)] = int(c.get(StringName(k), 0)) + int(_tier_def(t).cost[k])
	for id: StringName in c.keys():
		var n := floori(int(c[id]) * ratio)
		if n > 0:
			out[id] = n
	for id: StringName in upgrade_delivered.keys():
		out[id] = int(out.get(id, 0)) + int(upgrade_delivered[id])
	return out


func damage(amount: float) -> void:
	if not built:
		return
	health = maxf(health - amount, 0.0)
	if health <= 0.0:
		var world := _world()
		if world:
			world.remove_piece(self, 0.25, null)


## Log pieces are patched with split wood from the pack.
func repair_item() -> StringName:
	var c := cost()
	var item: StringName = c.keys()[0] if not c.is_empty() else &""
	if tier > 0:  # patch an upgraded piece with what it is made of now
		var tc: Dictionary = _tier_def(tier).get("cost", {})
		if not tc.is_empty():
			item = StringName(str(tc.keys()[0]))
	return &"wood" if item == LOG else item


func repair(inv: Inventory) -> bool:
	var item := repair_item()
	if item == &"" or not inv.remove_item(item, 1):
		return false
	health = minf(health + max_health * REPAIR_FRACTION, max_health)
	_refresh()
	return true


func shelter_value() -> float:
	return float(def.get("shelter", 0.0)) if built else 0.0


# ---------------------------------------------------------------- interaction

func get_status_text() -> String:
	if not built:
		var parts := PackedStringArray()
		var c := cost()
		for id: StringName in c.keys():
			parts.append("%s %d/%d" % [ItemDB.get_item(id).display_name(), int(delivered.get(id, 0)), int(c[id])])
		return Loc.t("STATUS_BLUEPRINT", {"list": ", ".join(parts)}) + "  ·  " \
			+ Loc.t("STATUS_STAGE", {"n": stages_done(), "total": stage_count()})
	var bits := PackedStringArray()
	match piece_id:
		&"door": bits.append(Loc.t("STATUS_DOOR_OPEN" if door_open else "STATUS_DOOR_CLOSED"))
		&"storage", &"chest": bits.append(Loc.t("STATUS_STORAGE", {"n": storage.size - storage.free_slots()}))
		&"drying_rack", &"smoker":
			if not drying.is_empty():
				bits.append(Loc.t("STATUS_DRYING", {"n": drying.size()}))
		&"snare", &"noose", &"spike_trap", &"deadfall", &"defensive_spikes":
			bits.append(Loc.t("STATUS_TRAP"))
		&"garden_bed":
			bits.append(farm.status_text())
		&"rain_catcher":
			bits.append(Loc.t("STATUS_RAIN_WATER", {"n": floori(water), "max": int(CATCH_MAX)}))
	if health < max_health:
		bits.append(Loc.t("STATUS_HEALTH", {"p": roundi(health / max_health * 100.0)}))
	return " · ".join(bits)


func get_interactions(player: Node) -> Array:
	var inv: Inventory = player.inventory
	var opts: Array = []
	if not built:
		var logs := missing_logs()
		if logs > 0 and carried_logs_of(player) > 0:
			opts.append({"action": &"interact", "text": Loc.t("ACT_PLACE_LOG", {"n": int(delivered.get(LOG, 0)), "m": int(cost().get(LOG, 0))}),
				"hold": 0.35, "enabled": true, "op": &"place_log"})
		elif logs > 0 and missing_from_pack().is_empty():
			opts.append({"action": &"interact", "text": Loc.t("ACT_NEED_LOGS", {"n": logs}), "hold": 0.6, "enabled": false, "op": &"deliver"})
		else:
			var tool := StringName(str(def.get("tool", "tool_hammer")))  # a garden bed is dug, not hammered
			var has_tool := inv.has_tag(tool)
			var can := can_deliver(inv)
			var text := Loc.t("NEED_%s" % String(tool).to_upper()) if not has_tool else (Loc.t("ACT_DELIVER") if can else Loc.t("ACT_NO_MATERIALS"))
			opts.append({"action": &"interact", "text": text, "hold": 0.6, "enabled": has_tool and can, "op": &"deliver"})
	else:
		var primary := _primary_option(inv)
		if not primary.is_empty():
			opts.append(primary)
		elif health < max_health:
			var item := repair_item()
			opts.append({"action": &"interact", "text": Loc.t("ACT_REPAIR", {"item": ItemDB.get_item(item).display_name()}),
				"hold": 1.0, "enabled": inv.count_of(item) > 0, "op": &"repair"})
		elif tier < max_tier():
			opts.append(_upgrade_option(player))
	if ForestWorld.is_player_structure(structure_id):
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_DISMANTLE"), "hold": 1.5, "enabled": true, "op": &"dismantle"})
	return opts


## "Upgrade to <next tier> (materials)": lay the logs in one by one, then hold to rebuild the piece in better material.
func _upgrade_option(player: Node) -> Dictionary:
	var inv: Inventory = player.inventory
	var c := upgrade_cost()
	var key := "BUILD_%s_T%d" % [String(piece_id).to_upper(), tier + 1]
	var next_name := Loc.t(key) if Loc.has_key(key) else display_name()
	if upgrade_logs_missing() > 0 and carried_logs_of(player) > 0:
		return {"action": &"interact", "text": Loc.t("ACT_UPGRADE_LOG", {"name": next_name, "n": int(upgrade_delivered.get(LOG, 0)), "m": int(c[LOG])}),
			"hold": 0.35, "enabled": true, "op": &"place_log_upgrade"}
	var parts := PackedStringArray()
	for id: StringName in c.keys():
		var have := int(upgrade_delivered.get(LOG, 0)) if id == LOG else inv.count_of(id)
		parts.append("%s %d/%d" % [ItemDB.get_item(id).display_name(), mini(have, int(c[id])), int(c[id])])
	var text := Loc.t("ACT_UPGRADE", {"name": next_name, "cost": ", ".join(parts)})
	if not inv.has_tag(&"tool_hammer"):
		text = Loc.t("NEED_TOOL_HAMMER")
	return {"action": &"interact", "text": text, "hold": 1.4, "enabled": can_upgrade(inv), "op": &"upgrade"}


func _primary_option(inv: Inventory) -> Dictionary:
	match piece_id:
		&"garden_bed":
			return farm.option(inv)
		&"door":
			return {"action": &"interact", "text": Loc.t("ACT_CLOSE" if door_open else "ACT_OPEN"), "hold": 0.0, "enabled": true, "op": &"door"}
		&"storage", &"chest":
			return {"action": &"interact", "text": Loc.t("ACT_OPEN_CHEST" if piece_id == &"chest" else "ACT_OPEN_STORAGE"),
				"hold": 0.0, "enabled": true, "op": &"storage"}
		&"rain_catcher":
			if water >= 1.0:
				if inv.count_of(&"waterskin_empty") > 0:
					return {"action": &"interact", "text": Loc.t("ACT_FILL_SKIN"), "hold": 0.6, "enabled": true, "op": &"catch_fill"}
				return {"action": &"interact", "text": Loc.t("ACT_DRINK_RAIN"), "hold": 0.0, "enabled": true, "op": &"catch_drink"}
		&"drying_rack", &"smoker":
			var out := &"meat_cooked" if piece_id == &"smoker" else &"meat_dried"
			var ready := _dry_ready_index()
			if ready >= 0:
				return {"action": &"interact", "text": Loc.t("ACT_TAKE", {"item": ItemDB.get_item(out).display_name()}),
					"hold": 0.0, "enabled": true, "op": &"dry_take"}
			if inv.count_of(&"meat_raw") > 0 and drying.size() < DRY_SLOTS:
				return {"action": &"interact", "text": Loc.t("ACT_HANG", {"item": ItemDB.get_item(&"meat_raw").display_name()}),
					"hold": 0.0, "enabled": true, "op": &"dry_hang"}
	return {}


func perform_interaction(player: Node, action: StringName) -> void:
	var op: StringName = &""
	for o: Dictionary in get_interactions(player):
		if o.action == action and o.enabled:
			op = o.get("op", &"")
	var inv: Inventory = player.inventory
	match op:
		&"deliver":
			Sfx.play(&"build", global_position + Vector3.UP)
			if deliver_from(inv):
				_announce_built()
		&"place_log":
			if place_log(player):
				Sfx.play(&"build", global_position + Vector3.UP)
				if built:
					_announce_built()
		&"place_log_upgrade":
			if place_upgrade_log(player):
				Sfx.play(&"build", global_position + Vector3.UP)
				if upgrade_logs_missing() == 0 and can_upgrade(inv):
					upgrade(inv)
		&"repair":
			repair(inv)
		&"upgrade":
			upgrade(inv)
		&"plant", &"water", &"harvest":
			farm.perform(op, player)
		&"door":
			set_door_open(not door_open)
		&"storage":
			Events.open_storage.emit(self)
		&"dry_hang":
			if inv.remove_item(&"meat_raw", 1):
				drying.append({"id": &"meat_raw", "t": 0.0})
				_refresh()
		&"dry_take":
			var i := _dry_ready_index()
			drying.remove_at(i)
			var made: StringName = &"meat_cooked" if piece_id == &"smoker" else &"meat_dried"
			player.give_item(made, 1)
			if made == &"meat_dried":
				Events.crafted.emit(&"meat_dried")
			_refresh()
			var home := _world()
			if home:
				home.mark_day("cure")
		&"catch_fill":
			if water >= 1.0 and inv.remove_item(&"waterskin_empty", 1):
				water -= 1.0
				player.give_item(&"waterskin_boiled", 1)  # rain is clean: no boiling needed
				Sfx.play(&"drink", global_position + Vector3.UP)
		&"catch_drink":
			if water >= 1.0:
				water -= 1.0
				var st: SurvivalStats = player.get("stats")
				if st:
					st.thirst = minf(st.thirst + 30.0, SurvivalStats.MAX)
				Sfx.play(&"drink", global_position + Vector3.UP)
				Events.drank.emit()
				Events.toast(Loc.t("MSG_RAIN_DRANK"), &"good")
		&"dismantle":
			_world().remove_piece(self, 0.5, player)


func _announce_built() -> void:
	Events.toast(Loc.t("MSG_BUILT", {"name": display_name()}), &"good")
	Events.building_completed.emit(self)


func set_door_open(open: bool) -> void:
	if open != door_open and is_inside_tree():
		Sfx.play(&"door", global_position + Vector3.UP)
	door_open = open
	if _hinge:
		var tw := create_tween()
		tw.tween_property(_hinge, "rotation:y", deg_to_rad(-100.0) if open else 0.0, 0.25).set_trans(Tween.TRANS_SINE)


func _cure_time() -> float:
	return 90.0 if piece_id == &"smoker" else DRY_TIME


## Takes down everything that hangs here, cured or still raw: id -> count.
func take_drying() -> Dictionary:
	var out := {}
	var made: StringName = &"meat_cooked" if piece_id == &"smoker" else &"meat_dried"
	for d: Dictionary in drying:
		var id: StringName = made if float(d.t) >= _cure_time() else StringName(str(d.id))
		out[id] = int(out.get(id, 0)) + 1
	drying.clear()
	return out


func _dry_ready_index() -> int:
	var need := _cure_time()
	for i in drying.size():
		if float(drying[i].t) >= need:
			return i
	return -1


func _rained_on() -> bool:
	var w := get_tree().get_first_node_in_group("weather") as Weather if is_inside_tree() else null
	return w != null and w.rain_at(global_position) > 0.1


## Food in a store keeps longer than in a pack (shade, a lid), but meat still goes off: dry it to keep it.
const STORE_SPOIL_RATE := 0.5
var _store_t := 0.0


func _spoil_store(seconds: float) -> void:
	var w := _world()
	if storage and w and w.day_night:
		storage.spoil(seconds * STORE_SPOIL_RATE, w.day_night.day_length_sec)


## The hide fills while rain falls on it (not under a roof).
func _catch_rain(seconds: float) -> void:
	if piece_id != &"rain_catcher" or not built or water >= CATCH_MAX or not is_inside_tree():
		return
	var w := get_tree().get_first_node_in_group("weather") as Weather
	var home := _world()
	if w == null or home == null or home.day_night == null:
		return
	var r := w.rain_at(global_position + Vector3.UP * 1.0)
	if r > 0.05:
		water = minf(water + seconds * r / (CATCH_HOURS * home.day_night.day_length_sec / 24.0) * CATCH_MAX, CATCH_MAX)


func simulate(seconds: float) -> void:
	_spoil_store(seconds)
	_catch_rain(seconds)
	if farm and built:
		farm.grow(seconds, _rained_on())
		return
	if piece_id not in [&"drying_rack", &"smoker"] or drying.is_empty() or _rained_on():
		return
	for d: Dictionary in drying:
		d.t = float(d.t) + seconds
	_refresh()


func _process(delta: float) -> void:
	if piece_id == &"rain_catcher":
		_catch_rain(delta)
	if storage:
		_store_t += delta
		if _store_t >= 10.0:
			_spoil_store(_store_t)
			_store_t = 0.0
	if farm and built:
		farm.grow(delta, _rained_on())
	if piece_id in [&"drying_rack", &"smoker"] and not drying.is_empty() and not _rained_on():
		for d: Dictionary in drying:
			d.t = float(d.t) + delta


func _world() -> ForestWorld:
	var n := get_parent()
	while n != null and not n is ForestWorld:
		n = n.get_parent()
	return n as ForestWorld


## Finished ground pieces flatten a pad, then clear anything already living on it.
## A roof only clears: the foundation under it already owns the ground.
func _claim_ground() -> void:
	if not built or not is_inside_tree():
		return
	var w := _world()
	if w == null:
		return
	# The upper deck is a floor too. Clear what would stick through the planks, without
	# flattening the ground under a high platform.
	if piece_id == &"platform":
		var deck := Vector2(GRID * 0.5, GRID * 0.5)
		var deck_y := global_position.y + BuildingVisuals.STORY_DECK
		w.clear_life(global_transform, deck, deck_y + 0.35, deck_y - 2.6)
		return
	var half := _site_half()
	if half == Vector2.ZERO:
		return
	var surface := _walk_surface()
	if not is_cover():
		w.level_ground(global_transform, half, global_position.y + surface - PAD_CLEAR)
	w.clear_life(global_transform, half, global_position.y + _site_ceiling())
	_stand_on(half, global_position.y + surface)


## Pull plants back out of a floor that was already standing (a loaded save). Does not flatten
## the ground and does not harm anyone on the pad.
func reclear_plants() -> void:
	if not built or not is_inside_tree():
		return
	var w := _world()
	if w == null:
		return
	if piece_id == &"platform":
		var deck := Vector2(GRID * 0.5, GRID * 0.5)
		var deck_y := global_position.y + BuildingVisuals.STORY_DECK
		w.clear_life(global_transform, deck, deck_y + 0.35, deck_y - 2.6, false)
		return
	var half := _site_half()
	if half == Vector2.ZERO:
		return
	w.clear_life(global_transform, half, global_position.y + _site_ceiling(), -1.0e8, false)


func _site_half() -> Vector2:
	if is_cover():
		return Vector2(BuildingVisuals.ROOF_HALF, BuildingVisuals.ROOF_HALF)
	match piece_id:
		&"foundation":
			return Vector2(GRID * 0.5, GRID * 0.5)
		&"hut", &"house", &"longhouse", &"canopy", &"lookout":
			var fp: Array = def.get("footprint", [4.0, 1.0, 4.0])
			return Vector2(float(fp[0]), float(fp[2])) * 0.5
		_:
			return Vector2.ZERO


## Local Y of the surface the player stands on. Open shelters stand on the pad itself (just under the origin).
func _walk_surface() -> float:
	if piece_id == &"foundation":
		return FOUNDATION_H
	if piece_id in [&"hut", &"house", &"longhouse"]:
		return FLOOR_TOP
	return 0.0


func _site_ceiling() -> float:
	if is_cover():
		return 1.5
	if piece_id == &"foundation":
		return WALL_H + 1.2
	var fp: Array = def.get("footprint", [2.0, 3.0, 2.0])
	return float(fp[1]) + 0.6


## If the pad or the new floor closed over the player's feet, stand them on it instead of inside it.
func _stand_on(half: Vector2, surface_y: float) -> void:
	var p := get_tree().get_first_node_in_group("player") as CharacterBody3D
	if p == null:
		return
	var local := global_transform.affine_inverse() * p.global_position
	if absf(local.x) > half.x + 0.2 or absf(local.z) > half.y + 0.2:
		return
	if p.global_position.y < surface_y - 0.01 and p.global_position.y > surface_y - 2.4:
		p.global_position.y = surface_y + 0.02
		p.velocity.y = 0.0


# ---------------------------------------------------------------- visuals & collision

## Shows delivered construction stages in real material, the rest as a plan. New stages rise into place.
func _refresh(reveal: bool = true) -> void:
	if _visual == null:
		return
	# Traps stay soft: the look ray can deliver materials, animals and people still walk in.
	# Ladders stay soft: the body climbs through them instead of bumping the rungs.
	# Traps stay soft so a body walks into them. Ladders stay soft so the climb is not a bump.
	# Defensive spikes are a real wall: they block, and the points in front of them still wound.
	collision_layer = 4 if piece_id in [&"snare", &"noose", &"spike_trap", &"deadfall", &"ladder"] else (1 if built else 4)
	if has_meta(&"sim_layer"):
		set_meta(&"sim_layer", collision_layer)
	var n := stages_done()
	BuildingPiece.apply_stages(_visual, n)
	if reveal and _stages_shown >= 0 and n > _stages_shown and is_inside_tree():
		var nodes := BuildingVisuals.stage_nodes(_visual)
		for i in range(_stages_shown, n):
			for s: Node3D in nodes.get(i, []):
				s.scale = Vector3(1, 0.001, 1)
			get_tree().create_timer(0.25 * (i - _stages_shown) + 0.02).timeout.connect(_reveal_stage.bind(i, i == n - 1))
	_stages_shown = n
	if _dry_root:
		for c in _dry_root.get_children():
			c.queue_free()
		for i in drying.size():
			var done := float(drying[i].t) >= DRY_TIME
			Graybox.part(_dry_root, Graybox.box(Vector3(0.12, 0.28, 0.05)),
				Color(0.48, 0.29, 0.19) if done else Color(0.66, 0.25, 0.24), Vector3(-0.5 + i * 0.33, -0.2, 0))
	if _hinge:
		_hinge.rotation.y = deg_to_rad(-100.0) if door_open else 0.0


## A construction stage rises into place: grows up from its base, a knock of the maul. The last stage of a
## delivery also raises a little dust.
func _reveal_stage(i: int, puff: bool = true) -> void:
	if not is_instance_valid(_visual) or not is_inside_tree():
		return
	for s: Node3D in BuildingVisuals.stage_nodes(_visual).get(i, []):
		s.scale = Vector3(1, 0.001, 1)
		create_tween().tween_property(s, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if puff:
		_dust_puff()
	Sfx.play(&"build", global_position + Vector3.UP, -4.0, 0.15)


func _dust_puff() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.85
	p.amount = 14
	p.lifetime = 1.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.9, 0.3, 0.9)
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 1.1
	p.damping_min = 0.8
	p.damping_max = 1.6
	p.gravity = Vector3(0, -0.4, 0)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.2
	var fade := Gradient.new()
	fade.set_color(0, Color(0.55, 0.48, 0.38, 0.3))
	fade.set_color(1, Color(0.55, 0.48, 0.38, 0.0))
	p.color_ramp = fade
	p.mesh = TreeNode._puff_quad(0.5)
	add_child(p)
	p.position = Vector3(0, 0.5, 0)
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.3).timeout.connect(p.queue_free)


## Stage i looks built when i < done, otherwise like a translucent plan.
static func apply_stages(root: Node, done: int) -> void:
	var nodes := BuildingVisuals.stage_nodes(root)
	for i: int in nodes:
		for s: Node in nodes[i]:
			BuildingPiece.apply_look(s, &"built" if i < done else &"blueprint")


## Applies blueprint/ghost materials to every mesh (originals kept in meta).
static func apply_look(root: Node, look: StringName, ghost_mat: Material = null) -> void:
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not mi.has_meta("orig"):
			mi.set_meta("orig", mi.material_override)
		match look:
			&"built":
				mi.material_override = mi.get_meta("orig")
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			&"blueprint":
				mi.material_override = _blueprint_mat()
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			&"ghost":
				mi.material_override = ghost_mat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static var _bp_mat: StandardMaterial3D


static func _blueprint_mat() -> StandardMaterial3D:
	if _bp_mat == null:
		_bp_mat = StandardMaterial3D.new()
		_bp_mat.albedo_color = Color(0.77, 0.6, 0.35, 0.38)
		_bp_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_bp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _bp_mat


## World Y of the surface you stand on, for pieces that have one.
func deck_top_y() -> float:
	match piece_id:
		&"foundation":
			return global_position.y + FOUNDATION_H
		&"platform", &"stairs":
			return global_position.y + BuildingVisuals.STORY_DECK
		_:
			if is_cover():
				var thick := 0.28 if piece_id == &"log_roof" else 0.17
				return global_position.y + BuildingVisuals.ROOF_DECK_Y + thick
			return global_position.y


## True when a body at `pos` (feet) is against this ladder's rungs.
func contains_climber(pos: Vector3) -> bool:
	if piece_id != &"ladder" or not built:
		return false
	var local := global_transform.affine_inverse() * pos
	return absf(local.x) < 0.55 and local.z > -0.05 and local.z < 0.9 \
		and local.y > -0.35 and local.y < WALL_H + 0.6


## A wall the body cannot step through. The visible panel is only a hand thick, and it starts exactly
## on the deck, so a capsule slips along the seam or crosses it in one step. The solid volume is
## thicker and continues down into the floor.
const WALL_SINK := 1.2
const WALL_THICK := 0.55


func _solid_wall(width: float, height: float, thick: float, at: Vector3) -> void:
	Graybox.add_shape(self, Graybox.box_shape(Vector3(width, height + WALL_SINK, maxf(thick, WALL_THICK))),
		at + Vector3(0, -WALL_SINK * 0.5, 0))


func _stair_collision() -> void:
	var y0 := -WALL_H
	var y1 := BuildingVisuals.STORY_DECK
	var z0 := -1.0
	var z1 := 0.62
	var rise := y1 - y0
	var run := z1 - z0
	var mid := Vector3(0, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
	var cs := Graybox.add_shape(self, Graybox.box_shape(Vector3(1.35, 0.16, Vector2(run, rise).length())), mid)
	cs.rotation.x = atan2(rise, run)
	Graybox.add_shape(self, Graybox.box_shape(Vector3(1.35, DECK_H, 0.55)),
		Vector3(0, y1 - DECK_H * 0.5, 0.9))


func _rebuild_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D or c.name == "CreatureGate":
			remove_child(c)
			c.queue_free()
	_door_shape = null
	_build_collision()


## Walls, a door gap on +Z, a thin floor and a roof slab. `open` is posts plus a roof.
## The floor is a skin on top of the levelled pad: thick enough to stand on, too thin to swallow the capsule.
func _shelter_shell(shape: String, half: Vector2, height: float) -> void:
	var wall_h := minf(2.6, maxf(2.2, height * 0.55))
	var t := WALL_THICK
	var sunk := wall_h * 0.5 - WALL_SINK * 0.5
	if shape == "round":
		const N := 12
		for i in N:
			var a := TAU * (i + 0.5) / N
			var dir := Vector2(sin(a), cos(a))
			if dir.y > 0.92:
				continue
			var p := Vector2(dir.x * half.x, dir.y * half.y) * 0.88
			var cs := Graybox.add_shape(self, Graybox.box_shape(Vector3(TAU * half.x / N * 1.15, wall_h + WALL_SINK, t)),
				Vector3(p.x, sunk, p.y))
			cs.rotation.y = a
	elif shape == "rect":
		Graybox.add_shape(self, Graybox.box_shape(Vector3(t, wall_h + WALL_SINK, half.y * 2.05)), Vector3(-half.x + 0.2, sunk, 0))
		Graybox.add_shape(self, Graybox.box_shape(Vector3(t, wall_h + WALL_SINK, half.y * 2.05)), Vector3(half.x - 0.2, sunk, 0))
		Graybox.add_shape(self, Graybox.box_shape(Vector3(half.x * 2.05, wall_h + WALL_SINK, t)), Vector3(0, sunk, -half.y + 0.18))
		var jamb := (half.x - 0.85) * 0.5
		if jamb > 0.2:
			for side in [-1.0, 1.0]:
				Graybox.add_shape(self, Graybox.box_shape(Vector3(jamb * 2.0, wall_h + WALL_SINK, t)),
					Vector3(side * (0.85 + jamb), sunk, half.y - 0.18))
	else:
		for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			Graybox.add_shape(self, Graybox.box_shape(Vector3(0.5, 2.4 + WALL_SINK, 0.5)),
				Vector3(c.x * half.x * 0.92, 1.2 - WALL_SINK * 0.5, c.y * half.y * 0.92))
	Graybox.add_shape(self, Graybox.box_shape(Vector3(half.x * 1.96, 0.22, half.y * 1.96)), Vector3(0, height - 0.18, 0))
	if shape != "open":
		# Interior floor sits on the visual boards (y ≈ 0.04). Top is the walk surface.
		var fh := half * (0.78 if shape == "round" else 0.98)
		Graybox.add_shape(self, Graybox.box_shape(Vector3(fh.x * 2.0, DECK_H, fh.y * 2.0)),
			Vector3(0, FLOOR_TOP - DECK_H * 0.5, 0))
		_creature_gate(Vector3(0, 1.15, half.y * (0.86 if shape == "round" else 1.0) - 0.25), Vector3(1.9, 2.3, 0.5))


func _build_collision() -> void:
	var th: float = [0.16, 0.24, 0.3][clampi(tier, 0, 2)]  # wattle, logs, stone
	match piece_id:
		&"foundation":
			# Deck only. A box down to the dirt swallows the capsule wherever the slope comes up through it.
			Graybox.add_shape(self, Graybox.box_shape(Vector3(GRID, DECK_H, GRID)), Vector3(0, FOUNDATION_H - DECK_H * 0.5, 0))
		&"wall", &"log_wall", &"bone_wall":
			_solid_wall(GRID, WALL_H, th, Vector3(0, WALL_H * 0.5, 0))
		&"mud_wall":
			_solid_wall(GRID, WALL_H, 0.36, Vector3(0, WALL_H * 0.5, 0))
		&"half_wall":
			var hh := BuildingVisuals.HALF_WALL_H
			_solid_wall(GRID, hh, th, Vector3(0, hh * 0.5, 0))
		&"doorway":
			var side := (GRID - DOOR_W) * 0.5
			for sx in [-1.0, 1.0]:
				_solid_wall(side, WALL_H, th, Vector3(sx * (DOOR_W + side) * 0.5, WALL_H * 0.5, 0))
			Graybox.add_shape(self, Graybox.box_shape(Vector3(DOOR_W, WALL_H - DOOR_H, maxf(th, WALL_THICK))), Vector3(0, (WALL_H + DOOR_H) * 0.5, 0))
			_creature_gate(Vector3(0, DOOR_H * 0.5, 0), Vector3(DOOR_W - 0.04, DOOR_H, 0.28))
		&"window_wall":
			var w := BuildingVisuals.WINDOW
			for r: Rect2 in BuildingVisuals._rects_minus(Rect2(-GRID * 0.5, 0.0, GRID, WALL_H), w):
				var sink := WALL_SINK if r.position.y <= 0.02 else 0.0
				Graybox.add_shape(self, Graybox.box_shape(Vector3(r.size.x, r.size.y + sink, maxf(th, WALL_THICK))),
					Vector3(r.get_center().x, r.get_center().y - sink * 0.5, 0))
		&"gable":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(BuildingVisuals.ROOF_HALF * 2.0, 0.3, 0.12)), Vector3(0, 0.16, 0))
		&"door":
			# Swings with the hinge: transform synced in _physics_process.
			_door_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(DOOR_W - 0.06, DOOR_H - 0.04, 0.08)))
			_physics_process(0.0)
		&"pillar":
			Graybox.add_shape(self, Graybox.cyl_shape(0.14 if tier == 0 else 0.2, WALL_H), Vector3(0, WALL_H * 0.5, 0))
		&"roof", &"leaf_roof", &"log_roof":
			var span := BuildingVisuals.ROOF_HALF * 2.0
			var deck := 0.34 if piece_id == &"log_roof" else 0.22
			Graybox.add_shape(self, Graybox.box_shape(Vector3(span, deck, span)),
				Vector3(0, BuildingVisuals.ROOF_DECK_Y + deck * 0.5, 0))
		&"platform":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(GRID, DECK_H, GRID)),
				Vector3(0, BuildingVisuals.STORY_DECK - DECK_H * 0.5, 0))
		&"stairs":
			_stair_collision()
		&"ladder":
			# Soft volume so the build ray can deliver materials. The player does not collide with it.
			Graybox.add_shape(self, Graybox.box_shape(Vector3(0.7, WALL_H, 0.12)), Vector3(0, WALL_H * 0.5, 0.05))
		&"hut":
			_shelter_shell("round", Vector2(2.7, 2.7), 3.35)
		&"house":
			_shelter_shell("rect", Vector2(2.5, 3.2), 5.2)
		&"longhouse":
			_shelter_shell("rect", Vector2(4.0, 5.5), 7.4)
		&"canopy":
			_shelter_shell("open", Vector2(2.2, 2.7), 3.3)
		&"lookout":
			Graybox.add_shape(self, Graybox.cyl_shape(1.35, 6.2), Vector3(0, 3.1, 0))
		&"smoker":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(1.5, 1.3, 1.2)), Vector3(0, 0.65, 0))
		&"workbench":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(1.76, 0.9, 0.86)), Vector3(0, 0.45, 0))
		&"tanning_rack":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(1.8, 1.85, 0.34)), Vector3(0, 0.9, 0.02)).rotation.x = -0.2
			Graybox.add_shape(self, Graybox.box_shape(Vector3(1.6, 0.5, 0.75)), Vector3(0, 0.25, -0.1))
		&"kiln":
			Graybox.add_shape(self, Graybox.cyl_shape(0.72, 0.9), Vector3(0, 0.45, 0))
			Graybox.add_shape(self, Graybox.cyl_shape(0.34, 0.65), Vector3(0, 1.2, 0))
		&"snare":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(1.2, 1.1, 1.2)), Vector3(0, 0.55, 0))
		&"noose":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(1.4, 1.9, 1.2)), Vector3(0, 0.95, 0))
		&"spike_trap":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(1.8, 1.1, 1.8)), Vector3(0, 0.55, 0))
		&"deadfall":
			Graybox.add_shape(self, Graybox.box_shape(Vector3(1.8, 1.6, 2.2)), Vector3(0, 0.8, 0.2))
		_:
			var fp: Array = def.get("footprint", [1, 1, 1])
			var size := Vector3(float(fp[0]), float(fp[1]), float(fp[2]))
			Graybox.add_shape(self, Graybox.box_shape(size), Vector3(0, size.y * 0.5, 0))


## Doorway slab on layer 32. Creatures and soldiers collide with it; the player does not.
func _creature_gate(at: Vector3, size: Vector3) -> void:
	var gate := StaticBody3D.new()
	gate.name = "CreatureGate"
	gate.collision_layer = 32
	gate.collision_mask = 0
	add_child(gate)
	Graybox.add_shape(gate, Graybox.box_shape(size), at)


var _door_shape: CollisionShape3D
var _trap_area: Area3D
var _trap_hit: Dictionary = {}
var _spike_left := 8


func _physics_process(_delta: float) -> void:
	if _door_shape and _hinge:
		# Keep the door's collision aligned with the animated hinge.
		var xf := _hinge.transform * Transform3D(Basis(), Vector3(DOOR_W * 0.5, DOOR_H * 0.5, 0))
		_door_shape.transform = xf


func _arm_trap() -> void:
	if not built or piece_id not in [&"snare", &"noose", &"spike_trap", &"deadfall", &"defensive_spikes"] or _trap_area != null:
		return
	# The beast's body sits at belly height and a runner crosses a small box between polls.
	# The volume is tall enough to meet that body, and it trips the moment something steps in.
	_trap_area = Area3D.new()
	_trap_area.collision_layer = 0
	# A deadfall also drops on the player. The spiked wall only meets creatures pressed against it.
	_trap_area.collision_mask = Animal.LAYER_CREATURE | (2 if piece_id == &"deadfall" else 0)
	_trap_area.monitorable = false
	_trap_area.monitoring = true
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	match piece_id:
		&"noose":
			box.size = Vector3(2.2, 2.2, 2.2)
			cs.position = Vector3(0, 1.05, 0)
		&"deadfall":
			box.size = Vector3(2.2, 2.4, 2.6)
			cs.position = Vector3(0, 1.1, 0.3)
		&"defensive_spikes":
			box.size = Vector3(2.2, 2.2, 1.3)
			cs.position = Vector3(0, 1.0, 0.7)
			_spike_left = 20
		&"spike_trap":
			box.size = Vector3(2.4, 1.8, 2.4)
			cs.position = Vector3(0, 0.85, 0)
		_:
			box.size = Vector3(2.0, 1.7, 2.0)
			cs.position = Vector3(0, 0.85, 0)
	cs.shape = box
	_trap_area.add_child(cs)
	_trap_area.body_entered.connect(_on_trap_body)
	add_child(_trap_area)


func _trap_ready(body: Node) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	var key := body.get_instance_id()
	if float(_trap_hit.get(key, -999.0)) + 6.0 > now:
		return false
	_trap_hit[key] = now
	return true


func _on_trap_body(body: Node) -> void:
	if not built or not _trap_ready(body):
		return
	if body is Animal:
		var animal := body as Animal
		if animal.is_dead():
			return
		var tall := float(animal.def.get("height", 9.0))
		match piece_id:
			&"snare":
				# A loop takes a deer or a wolf. A bear walks through it.
				if tall > 1.65:
					return
				_trap_sound()
				animal.die(&"trap")
				damage(max_health)
			&"noose":
				# A heavier loop. A bear fits; a mammoth walks through.
				if tall > 2.6:
					return
				_trap_sound()
				animal.die(&"trap")
				damage(max_health)
			&"deadfall":
				if tall > 3.2:
					return
				_trap_sound()
				animal.die(&"trap")
				damage(max_health)
			_:
				_trap_sound()
				animal.take_damage(_trap_power(70.0 if piece_id == &"spike_trap" else 46.0), self, animal.global_position + Vector3.UP * 0.4)
				_spend_spike()
	elif body is HumanNPC:
		var npc := body as HumanNPC
		if npc.is_dead() or npc.factions == null or npc.factions.stance(npc.faction) != &"hostile":
			return
		_trap_sound()
		if piece_id in [&"snare", &"noose", &"deadfall"]:
			# The loop or the log takes the man. The trap is spent.
			npc.take_damage(npc.max_health, self, npc.global_position + Vector3.UP * 0.4)
			damage(max_health)
			return
		npc.take_damage(_trap_power(62.0 if piece_id == &"spike_trap" else 40.0), self, npc.global_position + Vector3.UP * 0.4)
		_spend_spike()
	elif piece_id == &"deadfall" and body is Player:
		_trap_sound()
		(body as Player).take_hit(_trap_power(48.0), &"trap", 0.2, global_position, self)
		damage(max_health)


func _trap_sound() -> void:
	var at := global_position + Vector3.UP * 0.4
	if piece_id == &"deadfall":
		Sfx.play(&"tree_rush", at, -2.0)
		Sfx.play(&"tree_landing", at, -4.0)
	elif piece_id in [&"snare", &"noose"]:
		Sfx.play(&"rustle", at, -2.0)
		Sfx.play(&"whoosh", at, -2.0)
	else:
		Sfx.play(&"branch_break", at, 0.0)


func _trap_power(amount: float) -> float:
	var who := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	var book := SkillBook.of(who)
	return amount * 1.5 if book and book.has(&"vicious_traps") else amount


func _spend_spike() -> void:
	_spike_left -= 1
	if _spike_left <= 0:
		damage(max_health)


## Visual for a piece (also used for ghost previews): procedural, staged and tiered -- see BuildingVisuals.
static func build_visual(id: StringName, p_tier: int = 0, seed: int = 0) -> Node3D:
	return BuildingVisuals.build(id, p_tier, seed)


# ---------------------------------------------------------------- persistence

func save_state() -> Dictionary:
	var dl := {}
	for id: StringName in delivered.keys():
		dl[String(id)] = delivered[id]
	var dr: Array = []
	for d: Dictionary in drying:
		dr.append({"id": String(d.id), "t": d.t})
	var out := {"piece": String(piece_id), "built": built, "delivered": dl, "health": health,
		"on": supported_by.duplicate(), "door_open": door_open, "drying": dr, "tier": tier}
	if not upgrade_delivered.is_empty():
		var ud := {}
		for id: StringName in upgrade_delivered.keys():
			ud[String(id)] = upgrade_delivered[id]
		out["upgrade_delivered"] = ud
	if from_kit:
		out["kit"] = true
	if piece_id == &"rain_catcher":
		out["water"] = water
	if storage:
		out["storage"] = storage.to_dict()
	if farm:
		out["farm"] = farm.save_state()
	return out


func load_state(d: Dictionary) -> void:
	built = bool(d.get("built", false))
	from_kit = bool(d.get("kit", false))
	var t := clampi(int(d.get("tier", tier)), 0, max_tier())
	if t != tier:
		tier = t
		max_health = _tier_health()
		if is_inside_tree():
			_make_visual()
			_rebuild_collision()
	delivered.clear()
	var dl: Dictionary = d.get("delivered", {})
	for k: String in dl.keys():
		delivered[StringName(k)] = int(dl[k])
	if delivered.has(&"wood") and cost().has(LOG):  # older saves delivered logs as wood
		delivered[LOG] = int(delivered.get(LOG, 0)) + int(delivered[&"wood"])
		delivered.erase(&"wood")
	upgrade_delivered.clear()
	var ud: Dictionary = d.get("upgrade_delivered", {})
	for k: String in ud.keys():
		upgrade_delivered[StringName(k)] = int(ud[k])
	health = float(d.get("health", max_health))
	supported_by.clear()
	for id: Variant in d.get("on", []):
		supported_by.append(str(id))
	door_open = bool(d.get("door_open", false))
	water = float(d.get("water", 0.0))
	drying.clear()
	for e: Dictionary in d.get("drying", []):
		drying.append({"id": StringName(str(e.id)), "t": float(e.get("t", 0.0))})
	if storage and d.has("storage"):
		storage.from_dict(d.storage)
	if farm and d.has("farm"):
		farm.load_state(d.farm)
	_refresh(false)  # restored pieces stand as they were; only live construction animates
	_arm_trap()
	_claim_ground()
