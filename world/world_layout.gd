extends RefCounted
## Shared anchors for the world bake, the interactive map, and the session.

const PATH := "res://data/world_layout.json"
const TERRAIN_DIR := "res://assets/terrain/realm/"
## 4: the Stone Bowl. Saves made on the valley maps before it do not fit (SaveManager.SAVE_VERSION 3).
const VERSION := 4

static var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
## The floors of the passes between the basins, where they climb between walls: kept clear of trees and rocks.
static var trails: Array[PackedVector2Array] = _load_trails()


static func _load_trails() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for line: Array in data.get("trails", []):
		var pts := PackedVector2Array()
		for p: Array in line:
			pts.append(spot(p))
		out.append(pts)
	return out


static func on_trail(at: Vector2, clearance: float) -> bool:
	for line in trails:
		for p in line:
			if p.distance_squared_to(at) < clearance * clearance:
				return true
	return false


static func spot(value: Array) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))


static func point(key: String) -> Vector2:
	return spot(data[key])


static func river_x(river: Dictionary, z: float) -> float:
	var points: Array = river.points
	if z <= float(points[0][0]):
		return float(points[0][1])
	for i in range(1, points.size()):
		var b: Array = points[i]
		if z > float(b[0]):
			continue
		var a: Array = points[i - 1]
		var t := inverse_lerp(float(a[0]), float(b[0]), z)
		var previous: Array = points[maxi(i - 2, 0)]
		var next: Array = points[mini(i + 1, points.size() - 1)]
		var slope_a := (float(b[1]) - float(previous[1])) / (float(b[0]) - float(previous[0]))
		var slope_b := (float(next[1]) - float(a[1])) / (float(next[0]) - float(a[0]))
		var span := float(b[0]) - float(a[0])
		return lerpf(float(a[1]), float(b[1]), t * t * (3.0 - 2.0 * t)) \
			+ span * t * (1.0 - t) * (slope_a * (1.0 - t) - slope_b * t)
	return float(points[-1][1])
