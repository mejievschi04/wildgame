class_name FireManager
extends Node
## One node looks after every FireFX in the world, a few times a second (never per fire per frame):
##  - level of detail from the distance to the camera (LOD_DISTANCES, scaled by each fire's lod_bias),
##  - a global budget of fires whose light casts shadows (the nearest MAX_SHADOW_LIGHTS within LOD 0:
##    each shadowed omni light renders the scene six more times),
##  - stepping the far fires (LOD 2-3) at the tick rate instead of every frame,
##  - the wind, applied once to the shared particle materials.
## Created on demand under the scene tree's root when the first fire appears.
##
## The distances are meant to be tuned from profiling: change LOD_DISTANCES / MAX_SHADOW_LIGHTS here, or at run
## time through FireManager.configure().

## Upper bounds of LOD 0, 1, 2, 3 in metres; beyond the last, nothing is drawn (logic only).
static var LOD_DISTANCES := PackedFloat32Array([15.0, 40.0, 80.0, 150.0])
## Measured (docs/FIRE_SYSTEM.md): each shadowed fire light costs ~1.5 ms on the test GPU, a plain one ~0.08 ms.
static var MAX_SHADOW_LIGHTS := 1
## Only fires this close (LOD level) may cast shadows.
static var SHADOW_MAX_LOD := 0
## Seconds between updates.
static var TICK := 0.2
## Distance changes smaller than this (m) around a boundary do not switch LOD back and forth.
const HYSTERESIS := 3.0

static var _instance: FireManager
static var _fires: Array[FireFX] = []

var _t := 0.0
var _wind := Vector2.INF
var _near: Array = []   # reused each tick: [distance, fire] of fires that may cast shadows


static func configure(distances: PackedFloat32Array, max_shadows: int = MAX_SHADOW_LIGHTS) -> void:
	if distances.size() == 4:
		LOD_DISTANCES = distances
	MAX_SHADOW_LIGHTS = max_shadows


static func register(fx: FireFX) -> void:
	if not fx in _fires:
		_fires.append(fx)
	if _instance == null or not is_instance_valid(_instance):
		_instance = FireManager.new()
		_instance.name = "FireManager"
		fx.get_tree().root.add_child.call_deferred(_instance)


static func unregister(fx: FireFX) -> void:
	_fires.erase(fx)


static func fire_count() -> int:
	return _fires.size()


## Fires per LOD level (for profiling overlays and the fire benchmark).
static func lod_histogram() -> PackedInt32Array:
	var h := PackedInt32Array([0, 0, 0, 0, 0])
	for f in _fires:
		if is_instance_valid(f) and f.lod >= 0:
			h[f.lod] += 1
	return h


static func shadowed_count() -> int:
	var n := 0
	for f in _fires:
		if is_instance_valid(f) and f.light and f.light.shadow_enabled:
			n += 1
	return n


func _process(delta: float) -> void:
	_t += delta
	if _t < TICK:
		return
	var dt := _t
	_t = 0.0
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	_update_wind()
	_near.clear()
	for f in _fires:
		if not is_instance_valid(f) or not f.is_inside_tree():
			continue
		var d := f.global_position.distance_to(eye) / f.lod_bias
		var level := _level(d, f.lod)
		# a fire with nothing left to show (cold, smoke gone) costs nothing at any distance
		if not f.is_active() and f.lod >= 0:
			level = 4
		# inside something hidden (a torch model not in hand, a sleeping settlement): nothing to draw
		var parent := f.get_parent_node_3d()
		if parent and not parent.is_visible_in_tree():
			level = 4
		f.set_lod(level)
		if f.lod >= 2 and f.lod <= 3:
			f.tick_far(dt)
		if f.lod <= SHADOW_MAX_LOD and f.wants_shadow():
			_near.append([d, f])
		else:
			f.set_shadow(false)
	_near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in _near.size():
		(_near[k][1] as FireFX).set_shadow(k < MAX_SHADOW_LIGHTS)


func _level(d: float, current: int) -> int:
	var level := 4
	for k in 4:
		if d < LOD_DISTANCES[k]:
			level = k
			break
	# hysteresis: only step to a coarser level once clearly past the boundary
	if current >= 0 and current < 4 and level == current + 1 and d < LOD_DISTANCES[current] + HYSTERESIS:
		return current
	return level


func _update_wind() -> void:
	var w := get_tree().get_first_node_in_group("weather") as Weather
	var wind := (w.wind_dir.normalized() * (0.15 + w.wind * 1.1)) if w else Vector2(0.1, 0.05)
	if wind.distance_to(_wind) < 0.02:
		return
	_wind = wind
	FireMaterials.apply_wind(wind)


func _exit_tree() -> void:
	if _instance == self:
		_instance = null
