extends RefCounted
## The hill every settlement stands on. The bake leaves each town a level plate; here it becomes shelves of rock at
## different heights: the hearth lies low, each quarter and court has a shelf of its own, the shelves climb toward a
## bluff at the back, and the streets cut through them as ramps with log steps. The lookout has its own knoll.
##
## carve() runs once when ForestWorld loads the bake, before anything reads it, so houses, streets, walls, people,
## paths, trees and grass all stand on the result. What it adds is kept (lift_at): older saves are raised by it.
## The layout itself (where things stand) is settlement_layout.gd; the numbers below follow it.

const Layout := preload("res://world/settlement_layout.gd")
const Geography := preload("res://world/world_layout.gd")

## Goes into ForestWorld.bake_hash (map, far forest) and into saves. Raise it when the shapes change.
const REV := 1

## at: key of the centre in world_layout.json. keep: wall radius (Camps.REGIONAL_BASES). avenue: radius of the ring
## street. top: height of the highest shelf. back: where the bluff stands (degrees, 0 = east, 90 = south).
const HILLS := {
	"varkai": {"at": "red", "keep": 15.0, "avenue": 56.0, "top": 9.5, "back": -50.0, "bluff": 9.0, "tower": Vector2(27, 8.5)},
	"kharum": {"at": "stone", "keep": 10.0, "avenue": 50.0, "top": 11.0, "back": -50.0, "bluff": 12.0, "tower": Vector2(15, -15)},
	"north": {"at": "north", "keep": 8.0, "avenue": 0.0, "top": 14.0, "back": -90.0, "bluff": 11.0, "tower": Vector2(9, -19)},
	"aruun": {"at": "aruun", "keep": 0.0, "avenue": 0.0, "top": 5.0, "back": 240.0, "bluff": 6.0},
}
const GATES: Array[Vector2] = [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]
const KNOLL := 2.8          # the lookout's ground above what is round it
const KNOLL_R := 2.9
## Uneven shelves: added in turn to neighbours, so that no two courts side by side are level.
const JITTER: Array[float] = [0.0, 1.5, -0.9, 0.7]
## Frosttusk climbs in rows instead of rings (its courts lie on the shelf north of the keep).
const NORTH_STREET := 4.0
const NORTH_ROWS := [6.0, 8.6, 10.0, 7.6, 5.4, 14.0, 12.6]

static var _towns: Dictionary = {}  # id -> {center, x0, z0 (grid index), n, lift, road (0..1)}


static func center_of(id: String) -> Vector2:
	return Geography.point(HILLS[id].at)


# ---------------------------------------------------------------- heights

## How far round toward the back of the town a direction is: 0 in front, 1 at the bluff.
static func _rise(id: String, v: Vector2) -> float:
	return 0.5 + 0.5 * cos(v.angle() - deg_to_rad(float(HILLS[id].back)))


static func street_level(id: String, v: Vector2) -> float:
	return 0.4 + float(HILLS[id].top) * 0.52 * pow(_rise(id, v), 1.15)


static func court_level(id: String, i: int) -> float:
	if id == "north":
		return NORTH_ROWS[i]
	var at: Vector2 = Layout.COURTS[id][i][1]
	return maxf(0.8, 0.9 + float(HILLS[id].top) * pow(_rise(id, at), 1.1) + JITTER[i % JITTER.size()])


static func district_level(id: String, i: int) -> float:
	var at: Vector2 = Layout.PLANS[id].districts[i][1]
	if id == "aruun":
		return 0.8 + float(HILLS[id].top) * _rise(id, at)
	return clampf(1.0 + float(HILLS[id].top) * 0.3 * _rise(id, at) + JITTER[(i + 1) % JITTER.size()], 0.9, 4.6)


## The shelf under a point (metres above the plate), without streets and knolls.
static func _shelf(id: String, v: Vector2) -> float:
	# the rims wander, so a shelf ends like rock and not like a cake
	v += Vector2(sin(v.y * 0.21 + v.x * 0.07) + 0.5 * sin(v.y * 0.53), sin(v.x * 0.19 - v.y * 0.05) + 0.5 * sin(v.x * 0.47)) * 0.9
	var r := v.length()
	var hill: Dictionary = HILLS[id]
	var plaza: float = float(hill.keep) + 8.5 if id != "aruun" else 11.0
	if r < plaza:
		return 0.0
	if id == "north":
		return _north_shelf(v, r)
	# past the last houses the rim runs in and out like a hillside, not like a coin
	var a := v.angle()
	var edge := Layout.radius(id) + 4.0 + 3.0 * sin(a * 3.0 + 0.7) + 2.2 * sin(a * 7.0 + 2.1)
	if id == "aruun":
		return district_level(id, _nearest_district(id, v)) if r < edge else _bluff(id, v, r, edge)
	var avenue: float = hill.avenue
	if r < avenue - 3.6:
		return district_level(id, _nearest_district(id, v))
	if r < avenue + 4.6:
		return street_level(id, v)
	if r < edge + 3.0:
		return court_level(id, _nearest_court(id, v))
	return _bluff(id, v, r, edge + 3.0)


static func _north_shelf(v: Vector2, r: float) -> float:
	if v.y > -38.5:
		return district_level("north", _nearest_district("north", v)) if r < 47.0 else 0.0
	if v.y > -48.0:
		return NORTH_STREET if absf(v.x) < 72.0 else 0.0
	var back := absf(v.x) < 42.0
	if v.y > (-75.5 if back else -84.0):
		return court_level("north", _nearest_court("north", v, 0, 5)) if absf(v.x) < 79.0 else 0.0
	if back and v.y > -105.0:
		return court_level("north", _nearest_court("north", v, 5, 7))
	var side := 1.0 - smoothstep(34.0, 88.0, absf(v.x))
	return (14.0 + float(HILLS.north.bluff)) * side * (1.0 - smoothstep(14.0, 62.0, -105.0 - v.y)) if v.y < -84.0 else 0.0


## The rock wall behind the houses: sheer toward them, a long slope on the far side, sinking away to both sides.
static func _bluff(id: String, v: Vector2, r: float, edge: float) -> float:
	var off := absf(wrapf(v.angle() - deg_to_rad(float(HILLS[id].back)), -PI, PI))
	var side := 1.0 - smoothstep(0.3, 0.84, off)
	var crest := float(HILLS[id].top) + float(HILLS[id].bluff) + 1.8 * sin(v.angle() * 7.0) + 1.1 * sin(v.x * 0.11) * cos(v.y * 0.09)
	return crest * side * (1.0 - smoothstep(10.0, 58.0, r - edge))


static func _nearest_district(id: String, v: Vector2) -> int:
	var best := 0
	var rows: Array = Layout.PLANS[id].districts
	for i in rows.size():
		if v.distance_squared_to(rows[i][1]) < v.distance_squared_to(rows[best][1]):
			best = i
	return best


static func _nearest_court(id: String, v: Vector2, from := 0, to := -1) -> int:
	var rows: Array = Layout.COURTS[id]
	var best := from
	for i in range(from, rows.size() if to < 0 else to):
		if v.distance_squared_to(rows[i][1]) < v.distance_squared_to(rows[best][1]):
			best = i
	return best


# ---------------------------------------------------------------- streets

## Every street that has to climb: [from, to, height at from, height at to, half width], offsets from the centre.
static func ramps(id: String) -> Array:
	var out := []
	var hill: Dictionary = HILLS[id]
	var keep: float = hill.keep
	var ring := keep + 3.6 if keep > 0.0 else 2.4
	var rows: Array = Layout.PLANS[id].districts
	for i in rows.size():
		var hub: Vector2 = rows[i][1]
		out.append([hub.normalized() * ring, hub, 0.0, district_level(id, i), 1.75])
	if id == "aruun":
		for g in GATES:
			var entry := g * (Layout.radius(id) - 15.0)
			var near := _nearest_district_hub(id, entry)
			var low := district_level(id, near) * 0.45
			out.append([rows[near][1], entry, district_level(id, near), low, 1.8])
			out.append([entry, g * (Layout.radius(id) + 9.0), low, 0.0, 1.9])
		return out
	if id == "north":
		out.append([Vector2.UP * ring, Vector2(0, -43), 0.0, NORTH_STREET, 2.4])
		out.append([Vector2(-66, -44), Vector2(66, -44), NORTH_STREET, NORTH_STREET, 2.6])
		for side: float in [-1.0, 1.0]:
			out.append([Vector2(66 * side, -44), Vector2(92 * side, -38), NORTH_STREET, 0.0, 2.4])
	else:
		var avenue: float = hill.avenue
		for i in 48:
			var a := Vector2.from_angle(TAU * i / 48.0) * avenue
			var b := Vector2.from_angle(TAU * (i + 1) / 48.0) * avenue
			out.append([a, b, street_level(id, a), street_level(id, b), 2.4])
		for g in GATES:
			out.append([g * ring, g * avenue, 0.0, street_level(id, g), 2.25])
			out.append([g * avenue, g * (Layout.radius(id) + 9.0), street_level(id, g), 0.0, 2.25])
	var courts: Array = Layout.COURTS[id]
	for i in courts.size():
		var hub: Vector2 = courts[i][1]
		var from := Vector2(hub.x, -44) if id == "north" else Layout.court_axis(id, hub) * float(hill.avenue)
		out.append([from, hub, NORTH_STREET if id == "north" else street_level(id, from), court_level(id, i), 1.95])
	return out


## The same hub Layout.build leads a gate's street to.
static func _nearest_district_hub(id: String, entry: Vector2) -> int:
	return _nearest_district(id, entry)


## Height along a ramp at t (0..1): level ground at both ends, the climb in between.
static func _along(ramp: Array, t: float) -> float:
	return lerpf(ramp[2], ramp[3], clampf((t - 0.1) / 0.74, 0.0, 1.0))


# ---------------------------------------------------------------- carving

static func carve(bake: PackedFloat32Array) -> void:
	for id: String in HILLS:
		if not _towns.has(id):
			_towns[id] = _shape(id)
		var t: Dictionary = _towns[id]
		var n: int = t.n
		var lift: PackedFloat32Array = t.lift
		for z in n:
			for x in n:
				var add := lift[z * n + x]
				if add != 0.0:
					bake[(int(t.z0) + z) * ForestWorld.BAKE_N + int(t.x0) + x] += add


static func _shape(id: String) -> Dictionary:
	var c := center_of(id)
	var cell := ForestWorld.BAKE_CELL
	var reach := Layout.radius(id) + 74.0
	var x0 := int(floor((c.x - reach + ForestWorld.HALF) / cell))
	var z0 := int(floor((c.y - reach + ForestWorld.HALF) / cell))
	var n := int(ceil(reach * 2.0 / cell)) + 1
	var origin := Vector2(x0 * cell - ForestWorld.HALF, z0 * cell - ForestWorld.HALF) - c
	var lift := PackedFloat32Array()
	lift.resize(n * n)
	for z in n:
		for x in n:
			lift[z * n + x] = _shelf(id, origin + Vector2(x, z) * cell)
	if HILLS[id].has("tower"):
		var at: Vector2 = HILLS[id].tower
		var level := _shelf(id, at) + KNOLL
		_stamp(lift, null, n, origin, [at, at, level, level, KNOLL_R])
	var road := PackedFloat32Array()
	road.resize(n * n)
	var tall := PackedFloat32Array()
	tall.resize(n * n)
	for ramp: Array in ramps(id):
		_stamp(tall, road, n, origin, ramp)
	for i in n * n:
		lift[i] = lerpf(lift[i], tall[i], road[i])
	if HILLS[id].has("tower"):  # a way up the knoll, from the side the ladder does not stand on
		var at: Vector2 = HILLS[id].tower
		var way := at.normalized().orthogonal() * (-1.0 if id == "varkai" else 1.0)
		var foot := at + way * 15.0
		var level := lift[_index(n, origin, foot)]
		_stamp(lift, null, n, origin, [foot, at + way * 3.0, level, _shelf(id, at) + KNOLL, 1.5])
	return {"center": c, "x0": x0, "z0": z0, "n": n, "lift": lift, "road": road}


static func _index(n: int, origin: Vector2, v: Vector2) -> int:
	var g := ((v - origin) / ForestWorld.BAKE_CELL).round()
	return clampi(int(g.y), 0, n - 1) * n + clampi(int(g.x), 0, n - 1)


## Lays a ramp into `field`: its full width level across, a cell and a half of bank beside it. With `weight` the
## strongest ramp at each cell wins and its share is kept there; without it the ramp is blended into the field.
static func _stamp(field: PackedFloat32Array, weight: Variant, n: int, origin: Vector2, ramp: Array) -> void:
	var cell := ForestWorld.BAKE_CELL
	var a: Vector2 = ramp[0]
	var b: Vector2 = ramp[1]
	var hard: float = float(ramp[4]) + 0.7
	var soft := hard + cell * 1.2
	var lo := ((a.min(b) - Vector2.ONE * soft - origin) / cell).floor().max(Vector2.ZERO)
	var hi := ((a.max(b) + Vector2.ONE * soft - origin) / cell).ceil().min(Vector2.ONE * (n - 1))
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 0.0001)
	for z in range(int(lo.y), int(hi.y) + 1):
		for x in range(int(lo.x), int(hi.x) + 1):
			var p := origin + Vector2(x, z) * cell
			var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			if d >= soft:
				continue
			var w := 1.0 - smoothstep(hard, soft, d)
			var i := z * n + x
			if weight == null:
				field[i] = lerpf(field[i], _along(ramp, t), w)
			elif w > (weight as PackedFloat32Array)[i]:
				weight[i] = w
				field[i] = _along(ramp, t)


# ---------------------------------------------------------------- reading

## What the hills add to the bake at (x, z).
static func lift_at(x: float, z: float) -> float:
	return _read("lift", x, z)


## 1 on a street that climbs, 0 away from it.
static func street_at(x: float, z: float) -> float:
	return _read("road", x, z)


static func _read(what: String, x: float, z: float) -> float:
	var gx := (x + ForestWorld.HALF) / ForestWorld.BAKE_CELL
	var gz := (z + ForestWorld.HALF) / ForestWorld.BAKE_CELL
	for id: String in _towns:
		var t: Dictionary = _towns[id]
		var u := gx - int(t.x0)
		var v := gz - int(t.z0)
		var n: int = t.n
		if u < 0.0 or v < 0.0 or u >= n - 1.0 or v >= n - 1.0:
			continue
		var f: PackedFloat32Array = t[what]
		var i := int(v) * n + int(u)
		return lerpf(lerpf(f[i], f[i + 1], fmod(u, 1.0)), lerpf(f[i + n], f[i + n + 1], fmod(u, 1.0)), fmod(v, 1.0))
	return 0.0


## A save made before the hills: everything with a place of its own in a town is raised onto them. `d` is changed.
static func raise_save(d: Variant) -> void:
	if d is Array:
		for e: Variant in d:
			if e is Dictionary or e is Array:
				raise_save(e)
	elif d is Dictionary:
		for k: Variant in (d as Dictionary).keys():
			var e: Variant = d[k]
			if str(k) in ["pos", "respawn", "waypoint"] and e is Array and e.size() == 3 and (e[0] is float or e[0] is int):
				e[1] = float(e[1]) + lift_at(float(e[0]), float(e[2]))
			elif e is Dictionary or e is Array:
				raise_save(e)
