class_name BuriedOre
extends RefCounted
## Coal, copper, silver, gold and diamond under undisturbed ground.
## The lumps on the surface stay pick-up-by-hand. These pockets are what the digging stick turns up.


const KINDS: Array[StringName] = [&"coal", &"copper", &"silver", &"gold", &"diamond"]

## Metres of soil to lift before the pocket comes free. Each figure is a whole number of scoops.
const DEPTH := {
	&"coal": 0.5,
	&"copper": 0.75,
	&"silver": 1.0,
	&"gold": 1.25,
	&"diamond": 1.5,
}
const COUNT := {
	&"coal": 2,
	&"copper": 1,
	&"silver": 1,
	&"gold": 1,
	&"diamond": 1,
}
const NAMES := {
	&"coal": "уголь",
	&"copper": "медь",
	&"silver": "серебро",
	&"gold": "золото",
	&"diamond": "алмаз",
}

const CELL := 36.0
const REACH := 1.15

## Metres from camp. Not the same places as the surface finds.
const VALLEY: Array = [
	[&"coal", 26.0, 13.0],
	[&"copper", 36.0, 23.0],
	[&"silver", 47.0, 26.0],
	[&"gold", -8.0, 14.0],
	[&"diamond", -42.0, 30.0],
]


static func valley_pockets() -> Array:
	var origin := ForestWorld.SPAWN
	var out: Array = []
	for row in VALLEY:
		var spot: Array = row
		out.append(_make(StringName(spot[0]), origin.x + float(spot[1]), origin.y + float(spot[2]),
			"valley:%s" % String(spot[0])))
	return out


## Pockets whose centre is within `radius` of the scoop.
static func near(x: float, z: float, radius: float) -> Array:
	var out: Array = []
	var at := Vector2(x, z)
	for pocket: Dictionary in valley_pockets():
		if at.distance_to(Vector2(float(pocket["x"]), float(pocket["z"]))) <= radius:
			out.append(pocket)
	var ix := int(floor(x / CELL))
	var iz := int(floor(z / CELL))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var pocket := _procedural(ix + dx, iz + dz)
			if pocket.is_empty():
				continue
			if at.distance_to(Vector2(float(pocket["x"]), float(pocket["z"]))) > radius:
				continue
			if _close_to_valley(float(pocket["x"]), float(pocket["z"])):
				continue
			out.append(pocket)
	return out


static func _close_to_valley(x: float, z: float) -> bool:
	var at := Vector2(x, z)
	for pocket: Dictionary in valley_pockets():
		if at.distance_to(Vector2(float(pocket["x"]), float(pocket["z"]))) < 12.0:
			return true
	return false


static func _procedural(ix: int, iz: int) -> Dictionary:
	var h := _hash(ix, iz)
	if h % 8 != 0:
		return {}
	var kind: StringName = KINDS[(h / 8) % KINDS.size()]
	var jx := (float(h % 97) / 97.0 - 0.5) * CELL * 0.5
	var jz := (float((h / 97) % 97) / 97.0 - 0.5) * CELL * 0.5
	var x := (float(ix) + 0.5) * CELL + jx
	var z := (float(iz) + 0.5) * CELL + jz
	return _make(kind, x, z, "cell:%d:%d" % [ix, iz])


static func _make(kind: StringName, x: float, z: float, key: String) -> Dictionary:
	return {
		"id": kind,
		"x": x,
		"z": z,
		"depth": float(DEPTH[kind]),
		"count": int(COUNT[kind]),
		"key": key,
	}


static func _hash(ix: int, iz: int) -> int:
	var n := ix * 374761393 + iz * 668265263
	n = (n ^ (n >> 13)) * 1274126177
	return n & 0x7fffffff
