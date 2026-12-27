class_name Campfire
extends StaticBody3D
## Placed campfire: fuel, ignition by friction (hold), warmth, light, cooking, crafting station.
## Behaviour is a state machine (FireState) stepped a few times a second; the look, light and sound are a
## FireFX (world/fire), which eases toward what the state asks for.
##
##   EXTINGUISHED  cold; fuel may be laid ready
##   IGNITING      caught: grows over IGNITE_TIME to its burning level
##   BURNING_LOW / NORMAL / HIGH   by the fuel left, one step lower in the rain or with wet wood
##   DYING         out of fuel or drowned by rain: the flames sink over DYING_TIME
##   EMBERS        no flames: the coals stay hot (warmth, cooking, they keep animals off) for EMBER_TIME,
##                 faster in the rain; fuel added on live coals catches again by itself
##
## Rain (Weather.rain_at, so roofs and shelters keep it off): burns the fuel faster, lowers the fire, wets the
## wood (more smoke, duller flames) and, heavy and for long enough, drowns an exposed fire.
## Eternal (tended) camp fires in the settlements never run out or drown.

enum FireState { EXTINGUISHED, IGNITING, BURNING_LOW, BURNING_NORMAL, BURNING_HIGH, DYING, EMBERS }

const MAX_FUEL := 1200.0
const IGNITE_HOLD := 4.0
const WARMTH := 20.0
const WARM_RADIUS := 4.0
const WARM_FALLOFF := 8.5
const STATION_RADIUS := 3.5
const COOK_SLOTS := 3
## Seconds a freshly lit fire takes to reach its burning level, and a dying one to lose its flames.
const IGNITE_TIME := 6.0
const DYING_TIME := 10.0
## How long the coals stay hot after the flames (simulated seconds, dry weather).
const EMBER_TIME := 900.0
## Fuel (seconds of burning) above which the fire burns NORMAL / HIGH.
const FUEL_NORMAL := 150.0
const FUEL_HIGH := 700.0
## Heavy rain (rain_at above DOUSE_RAIN) on an exposed fire for this long puts it out (scaled by how heavy).
const DOUSE_RAIN := 0.7
const DOUSE_TIME := 150.0
## Standing in the fire: damage per second at full flame (cause "burn").
const BURN_DPS := 6.0
const BURN_RADIUS := 0.55
## Logic step (seconds): fuel, rain and state are updated this often, not every frame.
const TICK := 0.25
## Warmth / flame strength per state (the warmth of the coals fades with ember_heat).
const HEAT := {FireState.EXTINGUISHED: 0.0, FireState.IGNITING: 0.6, FireState.BURNING_LOW: 0.65,
	FireState.BURNING_NORMAL: 1.0, FireState.BURNING_HIGH: 1.2, FireState.DYING: 0.5, FireState.EMBERS: 0.4}
const FLAME := {FireState.EXTINGUISHED: 0.0, FireState.IGNITING: 0.8, FireState.BURNING_LOW: 0.45,
	FireState.BURNING_NORMAL: 0.85, FireState.BURNING_HIGH: 1.25, FireState.DYING: 0.0, FireState.EMBERS: 0.0}

var structure_type: StringName = &"campfire"
## Look of the fire (FireFX.PRESETS): campfire, kiln, ceremonial... and its size.
@export var fx_preset: StringName = &"campfire"
@export var fx_size := 1.0
## Profiling: the fire without its light.
var fx_light_off := false
var structure_id := ""
var fuel := 0.0
## True while there are flames to light, cook and warm by (IGNITING .. BURNING_HIGH).
var lit := false
## Faction camp fires are tended by their people: they never run out.
var eternal := false
var cooking: Array = []  # [{id: StringName, t: float}]
var state: FireState = FireState.EXTINGUISHED
var state_time := 0.0
## Heat left in the coals (0..1).
var ember_heat := 0.0
## Wetness of the wood (0..1).
var wetness := 0.0
var _douse := 0.0
var _rain := 0.0
var _tick := 0.0
var _burn_t := 0.0
var selected_fuel: StringName = &""

var fx: FireFX
var _food_root: Node3D


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	add_to_group("interactable")
	add_to_group("structure")
	add_to_group("time_sim")
	add_to_group("campfire")
	_build()
	_refresh()


func _build() -> void:
	var pit := AssetLib.instance(AssetLib.PROPS[&"fire_pit"])
	var scale_factor := 1.7 if structure_type == &"bonfire" else 1.0
	pit.scale = Vector3.ONE * 0.85 * scale_factor
	add_child(pit)
	fx = FireFX.new()
	fx.name = "Fire"
	fx.preset = fx_preset
	fx.size = fx_size
	fx.light_enabled = not fx_light_off
	add_child(fx)
	_food_root = Node3D.new()
	_food_root.scale = Vector3.ONE * scale_factor
	add_child(_food_root)
	Graybox.add_shape(self, Graybox.cyl_shape(0.7 * scale_factor, 0.4), Vector3(0, 0.2, 0))


## The old particle flames, kept for the opening cinematic's beacon fires.
static func make_flames() -> CPUParticles3D:
	var flames := CPUParticles3D.new()
	flames.amount = Settings.particle_amount(70)
	flames.lifetime = 0.7
	flames.position = Vector3(0, 0.18, 0)
	flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	flames.emission_sphere_radius = 0.18
	flames.direction = Vector3.UP
	flames.spread = 12.0
	flames.gravity = Vector3(0, 1.2, 0)
	flames.initial_velocity_min = 0.4
	flames.initial_velocity_max = 0.9
	flames.scale_amount_min = 0.6
	flames.scale_amount_max = 1.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	flames.scale_amount_curve = curve
	var quad := QuadMesh.new()
	quad.size = Vector2(0.22, 0.3)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.albedo_color = Color(1.0, 0.55, 0.15)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.vertex_color_use_as_albedo = true
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.6)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 64
	gt.height = 64
	fm.albedo_texture = gt
	quad.material = fm
	flames.mesh = quad
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.85, 0.4, 1.0))
	grad.set_color(1, Color(0.9, 0.2, 0.05, 0.0))
	flames.color_ramp = grad
	return flames


# ---------------------------------------------------------------- simulation

func _process(delta: float) -> void:
	_tick += delta
	if _tick < TICK:
		return
	var dt := _tick
	_tick = 0.0
	_step(dt)
	_burn_check(dt)


## Time skip (sleep, far away): stepped in chunks so states, rain and coals play out in order.
func simulate(seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		var dt := minf(left, 10.0)
		_step(dt)
		left -= dt
		if state == FireState.EXTINGUISHED and fuel <= 0.0 and cooking.is_empty():
			break


func _weather() -> Weather:
	return get_tree().get_first_node_in_group("weather") as Weather if is_inside_tree() else null


func _rain_factor() -> float:
	return 1.0 + 3.0 * _rain


func _step(dt: float) -> void:
	var w := _weather()
	_rain = w.rain_at(global_position + Vector3(0, 0.5, 0)) if w else 0.0
	state_time += dt
	if eternal:
		_step_eternal(dt)
		return
	var flames := state in [FireState.IGNITING, FireState.BURNING_LOW, FireState.BURNING_NORMAL, FireState.BURNING_HIGH]
	# rain wets the wood, a burning fire dries it
	if _rain > 0.0:
		wetness = minf(wetness + _rain * dt / 90.0, 1.0)  # a downpour soaks faster than the fire dries it
	if flames:
		wetness = maxf(wetness - dt / 200.0 * HEAT[state], 0.0)
	if flames:
		var burn := minf(dt * _rain_factor(), fuel)
		fuel -= burn
		_cook(burn / _rain_factor() * clampf(HEAT[state], 0.8, 1.2))
		ember_heat = minf(ember_heat + dt / 60.0, 1.0)
		# drowned: heavy rain on an exposed fire long enough, sooner when the wood is soaked
		if _rain >= DOUSE_RAIN:
			_douse += dt * _rain * (1.0 + wetness)
		else:
			_douse = maxf(_douse - dt * 0.5, 0.0)
		if fuel <= 0.0:
			fuel = 0.0
			_set_state(FireState.DYING)
		elif _douse >= DOUSE_TIME:
			_douse = 0.0
			_set_state(FireState.DYING)
		elif state == FireState.IGNITING:
			if state_time >= IGNITE_TIME:
				_set_state(_burning_level())
		elif state != _burning_level():
			_set_state(_burning_level())
	match state:
		FireState.DYING:
			if state_time >= DYING_TIME:
				_set_state(FireState.EMBERS if ember_heat > 0.05 else FireState.EXTINGUISHED)
		FireState.EMBERS:
			_cook(dt * 0.6 * ember_heat)
			ember_heat = maxf(ember_heat - dt / EMBER_TIME * (1.0 + 6.0 * _rain), 0.0)
			if fuel > 0.0 and ember_heat > 0.15 and _rain < DOUSE_RAIN:
				_set_state(FireState.IGNITING)  # fuel on live coals catches by itself
			elif ember_heat <= 0.0:
				_set_state(FireState.EXTINGUISHED)
		FireState.EXTINGUISHED:
			ember_heat = 0.0
	_push_fx()


func _step_eternal(dt: float) -> void:
	_cook(dt)
	fuel = MAX_FUEL
	ember_heat = 1.0
	wetness = 0.0
	var want := FireState.BURNING_NORMAL if _rain < 0.5 else FireState.BURNING_LOW
	if state != want and not (state == FireState.IGNITING and state_time < IGNITE_TIME):
		_set_state(want)
	_push_fx()


func _burning_level() -> FireState:
	var level := FireState.BURNING_LOW
	if fuel > FUEL_HIGH:
		level = FireState.BURNING_HIGH
	elif fuel > FUEL_NORMAL:
		level = FireState.BURNING_NORMAL
	# rain on it or wet wood: a step lower
	if (_rain > 0.3 or wetness > 0.5) and level != FireState.BURNING_LOW:
		level = (level - 1) as FireState
	return level


func _set_state(s: FireState) -> void:
	if s == state:
		return
	state = s
	state_time = 0.0
	var was_lit := lit
	lit = s in [FireState.IGNITING, FireState.BURNING_LOW, FireState.BURNING_NORMAL, FireState.BURNING_HIGH]
	if was_lit != lit:
		_refresh()


func _cook(seconds: float) -> void:
	for c: Dictionary in cooking:
		c.t = float(c.t) + seconds


## Flames, coals, rain and wetness to the look (FireFX eases toward them).
func _push_fx() -> void:
	if fx == null:
		return
	var flame: float = FLAME[state]
	if state == FireState.IGNITING:
		flame = lerpf(0.15, FLAME[_burning_level()], clampf(state_time / IGNITE_TIME, 0.0, 1.0))
	fx.target_intensity = flame * (1.0 - wetness * 0.25)
	fx.ember_heat = ember_heat if state != FireState.EXTINGUISHED else 0.0
	fx.wetness = wetness
	fx.steam = _rain if (lit or ember_heat > 0.1) else 0.0
	fx.char_amount = clampf(0.25 + (1.0 - fuel / fuel_capacity()) * 0.75, 0.0, 1.0) if fuel > 0.0 or ember_heat > 0.0 else 0.25
	fx.logs_shown = clampi(ceili(fuel / fuel_capacity() * 4.0 + 0.5), 1, 4) if fuel > 0.0 else (2 if ember_heat > 0.2 else 0)


## Standing in the flames burns.
func _burn_check(dt: float) -> void:
	if not lit:
		return
	var p := get_tree().get_first_node_in_group("player") as Node3D if is_inside_tree() else null
	if p == null or not is_instance_valid(p) or bool(p.get("dead")):
		return
	var d := p.global_position - global_position
	if Vector2(d.x, d.z).length() > BURN_RADIUS * (1.7 if structure_type == &"bonfire" else 1.0) or d.y > 1.2 or d.y < -0.5:
		_burn_t = 0.0
		return
	_burn_t += dt
	var dmg: float = BURN_DPS * dt * HEAT[state]
	p.stats.damage(dmg, &"burn")
	if _burn_t >= dt:  # the first moment in it
		Sfx.play(&"hurt", null, -4.0)
		if p.has_method("shake"):
			p.shake(0.25)


# ---------------------------------------------------------------- queries

func is_lit() -> bool:
	return lit


## Flames, or coals that are still hot enough to cook. Crafting uses the same gate as the spit.
func is_crafting_station() -> bool:
	return _can_cook()


## Heat output now (0 cold .. 1.2 roaring): flames by state, then the coals as they cool.
func heat() -> float:
	if eternal:
		return 1.0
	match state:
		FireState.IGNITING:
			return lerpf(0.3, HEAT[_burning_level()], clampf(state_time / IGNITE_TIME, 0.0, 1.0))
		FireState.DYING:
			return lerpf(float(HEAT[FireState.BURNING_LOW]), 0.4 * ember_heat, clampf(state_time / DYING_TIME, 0.0, 1.0))
		FireState.EMBERS:
			return 0.4 * ember_heat
	return HEAT[state]


func warmth_at(pos: Vector3) -> float:
	var h := heat()
	if h <= 0.0:
		return 0.0
	var d := pos.distance_to(global_position)
	var reach := (0.6 + 0.4 * clampf(h, 0.0, 1.2)) * (1.6 if structure_type == &"bonfire" else 1.0)
	if d <= WARM_RADIUS * reach:
		return WARMTH * h
	return WARMTH * h * (1.0 - smoothstep(WARM_RADIUS * reach, WARM_FALLOFF * reach, d))


func get_display_name() -> String:
	return Loc.t("STRUCT_BONFIRE" if structure_type == &"bonfire" else "STRUCT_CAMPFIRE")


func get_status_text() -> String:
	if lit:
		var txt := Loc.t("STATUS_FIRE_LIT", {"m": ceili(fuel / 60.0 / _rain_factor())})
		return txt + (Loc.t("STATUS_FIRE_RAIN") if _rain_factor() > 1.1 else "")
	if state == FireState.EMBERS or state == FireState.DYING:
		return Loc.t("STATUS_FIRE_EMBERS")
	if fuel > 0.0:
		return Loc.t("STATUS_FIRE_READY")
	return Loc.t("STATUS_FIRE_EMPTY")


func _ready_index() -> int:
	for i in cooking.size():
		var data := ItemDB.get_item(cooking[i].id)
		if data and float(cooking[i].t) >= data.cook_time:
			return i
	return -1


## Cooking needs flames or hot coals.
func _can_cook() -> bool:
	return lit or (state == FireState.EMBERS and ember_heat > 0.25)


func available_fuels(inv: Inventory) -> Array[StringName]:
	var ids: Array[StringName] = []
	for stack: ItemStack in inv.slots:
		if stack != null and stack.get_data() and stack.get_data().is_fuel() and not ids.has(stack.id):
			ids.append(stack.id)
	return ids


func current_fuel(inv: Inventory) -> StringName:
	var fuels := available_fuels(inv)
	if selected_fuel in fuels:
		return selected_fuel
	return fuels[0] if not fuels.is_empty() else &""


func _fuel_choices(opts: Array, inv: Inventory) -> Array:
	if available_fuels(inv).size() > 1 and fuel < fuel_capacity() - 30.0:
		opts.append({"action": &"cycle_fuel", "text": Loc.t("ACT_SELECT_FUEL"), "hold": 0.0, "enabled": true, "op": &"cycle_fuel"})
	return opts


func get_interactions(player: Node) -> Array:
	var inv: Inventory = player.inventory
	var opts: Array = []
	var fuel_id := current_fuel(inv)
	var fuel_opt := {}
	if fuel_id != &"" and fuel < fuel_capacity() - 30.0:
		var fd := ItemDB.get_item(fuel_id)
		fuel_opt = {"text": Loc.t("ACT_ADD_FUEL", {"item": fd.display_name()}), "hold": 0.0, "enabled": true}
	var cook_slot := inv.find_slot(func(d: ItemData) -> bool: return d.is_cookable())
	var cook_opt := {}
	if _can_cook() and cook_slot >= 0 and cooking.size() < COOK_SLOTS:
		var cd := inv.get_slot(cook_slot).get_data()
		cook_opt = {"text": Loc.t("ACT_COOK", {"item": cd.display_name()}), "hold": 0.0, "enabled": true}

	var ready := _ready_index()
	if ready >= 0:
		var rd := ItemDB.get_item(ItemDB.get_item(cooking[ready].id).cook_result)
		opts.append({"action": &"interact", "text": Loc.t("ACT_TAKE_COOKED", {"item": rd.display_name()}),
			"hold": 0.0, "enabled": true, "op": &"take"})
		if not cook_opt.is_empty():
			opts.append(_with(cook_opt, &"alt_interact", &"cook"))
		elif not fuel_opt.is_empty():
			opts.append(_with(fuel_opt, &"alt_interact", &"fuel"))
		return _fuel_choices(opts, inv)
	if not lit:
		if fuel > 0.0 and state != FireState.EMBERS:
			opts.append({"action": &"interact", "text": Loc.t("ACT_IGNITE"), "hold": IGNITE_HOLD,
				"enabled": true, "op": &"ignite"})
			if not fuel_opt.is_empty():
				opts.append(_with(fuel_opt, &"alt_interact", &"fuel"))
		elif not fuel_opt.is_empty():
			opts.append(_with(fuel_opt, &"interact", &"fuel"))
			if not cook_opt.is_empty():
				opts.append(_with(cook_opt, &"alt_interact", &"cook"))
		elif not cook_opt.is_empty():
			opts.append(_with(cook_opt, &"interact", &"cook"))
		else:
			opts.append({"action": &"interact", "text": Loc.t("NEED_FUEL"), "hold": 0.0, "enabled": false})
		return _fuel_choices(opts, inv)
	if not fuel_opt.is_empty():
		opts.append(_with(fuel_opt, &"interact", &"fuel"))
	if not cook_opt.is_empty():
		opts.append(_with(cook_opt, &"alt_interact", &"cook"))
	if opts.is_empty():
		opts.append({"action": &"interact", "text": Loc.t("NEED_FUEL"), "hold": 0.0, "enabled": false})
	return _fuel_choices(opts, inv)


func _with(opt: Dictionary, action: StringName, op: StringName) -> Dictionary:
	var o := opt.duplicate()
	o.action = action
	o.op = op
	return o


func perform_interaction(player: Node, action: StringName) -> void:
	var op: StringName = &""
	for o: Dictionary in get_interactions(player):
		if o.action == action and o.enabled:
			op = o.get("op", &"")
	var inv: Inventory = player.inventory
	match op:
		&"take":
			var i := _ready_index()
			var raw := ItemDB.get_item(cooking[i].id)
			cooking.remove_at(i)
			player.give_item(raw.cook_result, 1)
		&"ignite":
			ignite()
			Sfx.play(&"fire_ignite", global_position)
			player.world.add_journal("JOURNAL_FIRE")
		&"fuel":
			var s := inv.first_slot_of(current_fuel(inv))
			if s >= 0:
				var st := inv.take_from_slot(s, 1)
				add_fuel(st.get_data().fuel_seconds)
				Sfx.play(&"rustle", global_position, -6.0)
		&"cycle_fuel":
			var fuels := available_fuels(inv)
			if fuels.size() > 1:
				selected_fuel = fuels[(fuels.find(current_fuel(inv)) + 1) % fuels.size()]
		&"cook":
			var s := inv.find_slot(func(d: ItemData) -> bool: return d.is_cookable())
			if s >= 0:
				var st := inv.take_from_slot(s, 1)
				cooking.append({"id": st.id, "t": 0.0})
	_refresh()


## Fuel laid on in the rain goes on wet (smokes, burns lower until it dries).
func fuel_capacity() -> float:
	return MAX_FUEL * 2.0 if structure_type == &"bonfire" else MAX_FUEL


func add_fuel(seconds: float) -> void:
	var before := fuel
	fuel = minf(fuel + seconds, fuel_capacity())
	if _rain > 0.1 and fuel > before:
		wetness = clampf(wetness + 0.25 * _rain * (fuel - before) / maxf(fuel, 1.0) * 4.0, 0.0, 1.0)
	if state == FireState.DYING and fuel > 0.0:
		_set_state(FireState.IGNITING)
	_refresh()


func ignite() -> bool:
	if fuel <= 0.0:
		return false
	if not lit:
		_set_state(FireState.IGNITING)
	_refresh()
	return true


## Put out at once (water, scripted events): no flames, the coals left to cool.
func extinguish() -> void:
	if lit or state == FireState.DYING:
		_set_state(FireState.DYING)
	_push_fx()


func _refresh() -> void:
	if fx == null:
		return
	_push_fx()
	for c in _food_root.get_children():
		c.queue_free()
	for i in cooking.size():
		var data := ItemDB.get_item(cooking[i].id)
		var done := float(cooking[i].t) >= data.cook_time
		var show_id: StringName = data.cook_result if done else data.id
		var path := AssetLib.item_model_path(show_id)
		var m: Node3D = AssetLib.instance(path) if path != "" else Node3D.new()
		if path == "":
			Graybox.part(m, Graybox.box(Vector3(0.16, 0.08, 0.12)), ItemDB.get_item(show_id).icon_color, Vector3.ZERO)
		_hang(m, (i - (cooking.size() - 1) * 0.5) * 0.22)
	if not cooking.is_empty():
		_build_spit()


const SPIT_Y := 0.62   # m, the bar over the coals


## Two poles crossed at each side and a green stick across them.
func _build_spit() -> void:
	var stick := AssetLib.item_model_path(&"stick")   # 0.9 m up +Y
	for side: float in [-1.0, 1.0]:
		for lean: float in [-1.0, 1.0]:
			var leg := AssetLib.instance(stick)
			_food_root.add_child(leg)
			leg.transform = Transform3D(Basis(Vector3.RIGHT, lean * 0.42).scaled(Vector3(0.9, 0.8, 0.9)), Vector3(side * 0.56, -0.02, -lean * 0.27))
	var bar := AssetLib.instance(stick)
	_food_root.add_child(bar)
	bar.transform = Transform3D(Basis(Vector3.BACK, -PI * 0.5).scaled(Vector3(1.35, 0.7, 0.7)), Vector3(-0.62, SPIT_Y, 0))


## Food hangs under the bar by its long end, broad side to whoever sits at the fire.
func _hang(food: Node3D, x: float) -> void:
	var holder := Node3D.new()
	_food_root.add_child(holder)
	holder.add_child(food)
	var box := AssetLib.aabb(food)
	# longest side up, thinnest front to back
	var axes := [0, 1, 2]
	axes.sort_custom(func(a: int, b: int) -> bool: return box.size[a] > box.size[b])
	var up := Vector3.ZERO
	var out := Vector3.ZERO
	up[axes[0]] = 1.0
	out[axes[2]] = 1.0
	if box.size[axes[0]] < box.size.y * 1.15:
		up = Vector3.UP   # a pot, a skin, a mushroom: as it stands
		out = Vector3.BACK
	var turn := Basis(up.cross(out), up, out).transposed()
	# (the spit of a bonfire is bigger, a steak on it is not)
	var size := minf(1.0, 0.3 / maxf(box.size[axes[0]], 0.01)) / _food_root.scale.x
	holder.basis = turn.scaled(Vector3.ONE * size)
	holder.position = Vector3(x, SPIT_Y + 0.015, 0) - holder.basis * (box.get_center() + up * box.size[up.max_axis_index()] * 0.5)


func save_state() -> Dictionary:
	var c: Array = []
	for e: Dictionary in cooking:
		c.append({"id": String(e.id), "t": e.t})
	return {"fuel": fuel, "lit": lit, "cooking": c, "eternal": eternal, "state": int(state),
		"ember_heat": ember_heat, "wetness": wetness,
		"fx_preset": String(fx_preset), "fx_size": fx_size}


func load_state(d: Dictionary) -> void:
	fuel = float(d.get("fuel", 0.0))
	eternal = bool(d.get("eternal", false))
	ember_heat = float(d.get("ember_heat", 0.0))
	wetness = float(d.get("wetness", 0.0))
	var s := FireState.EXTINGUISHED
	if d.has("state"):
		s = clampi(int(d.state), 0, FireState.size() - 1) as FireState
	elif bool(d.get("lit", false)):
		s = FireState.BURNING_NORMAL  # saves from before the state machine
	if s in [FireState.IGNITING, FireState.BURNING_LOW, FireState.BURNING_NORMAL, FireState.BURNING_HIGH] and fuel <= 0.0:
		s = FireState.EMBERS if ember_heat > 0.05 else FireState.EXTINGUISHED
	if eternal:
		s = FireState.BURNING_NORMAL
	if d.has("lit") and not bool(d.lit) and s in [FireState.IGNITING, FireState.BURNING_LOW, FireState.BURNING_NORMAL, FireState.BURNING_HIGH]:
		s = FireState.EXTINGUISHED  # an explicit lit = false (scripted) wins
	state = s
	state_time = IGNITE_TIME
	lit = s in [FireState.IGNITING, FireState.BURNING_LOW, FireState.BURNING_NORMAL, FireState.BURNING_HIGH]
	if lit:
		ember_heat = maxf(ember_heat, 0.8)
	cooking.clear()
	for e: Dictionary in d.get("cooking", []):
		if ItemDB.get_item(StringName(str(e.id))):
			cooking.append({"id": StringName(str(e.id)), "t": float(e.get("t", 0.0))})
	_refresh()
	if fx:
		fx.intensity = fx.target_intensity  # a loaded fire is already burning, not catching
