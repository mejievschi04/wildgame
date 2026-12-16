extends RefCounted
## Longitudinal sections measured on the baked slopes. Distances run uphill
## from the confluence. The first control point is the brink of the falls.
const RUNOUT := 9.0
var mouth: Vector2
var uphill: Vector2
var side: Vector2
var profile: PackedVector2Array
var phase: float


func _init(origin: Vector2, direction: Vector2, section: Array, seed_phase: float) -> void:
	mouth = origin
	uphill = direction.normalized()
	side = Vector2(-uphill.y, uphill.x)
	profile = PackedVector2Array(section)
	phase = seed_phase


func offset(d: float) -> float:
	var t := d - profile[0].x
	var bend := 9.0 * sin(t * 0.032 + phase) + 2.8 * sin(t * 0.083 - phase)
	return bend * smoothstep(0.0, 44.0, t) * (1.0 - smoothstep(0.72, 1.0, d / profile[-1].x))


func level(d: float) -> float:
	for i in range(1, profile.size()):
		var a := profile[i - 1]
		var b := profile[i]
		if d <= b.x:
			return lerpf(a.y, b.y, clampf((d - a.x) / (b.x - a.x), 0.0, 1.0))
	return profile[-1].y


func path(upper: bool) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var end := profile[0].x if upper else 0.0
	var d := profile[-1].x + 4.0 if upper else profile[0].x - 4.0
	while true:
		var p := mouth + uphill * d + side * offset(d)
		pts.append(Vector3(p.x, level(d) if upper else 0.0, p.y))
		if d <= end:
			break
		d = maxf(end, d - 4.0)
	return pts


## Cut only. The old hillside remains on both sides of the gorge and
## forms the cliff itself. The water continues under rock at the spring.
func carve(heights: PackedFloat32Array) -> void:
	var cell := ForestWorld.BAKE_CELL
	var origin := mouth + Vector2.ONE * ForestWorld.HALF
	var end := origin + uphill * profile[-1].x
	var margin := Vector2.ONE * 46.0
	var lo := Vector2i(((origin.min(end) - margin) / cell).floor())
	var hi := Vector2i(((origin.max(end) + margin) / cell).ceil())
	for iz in range(lo.y, hi.y + 1):
		for ix in range(lo.x, hi.x + 1):
			var delta := Vector2(ix, iz) * cell - origin
			var d := delta.dot(uphill)
			if d < -4.0 or d > profile[-1].x + 4.0:
				continue
			var r := absf(delta.dot(side) - offset(d))
			if r > 32.0:
				continue
			var brink := profile[0].x
			var cliff := smoothstep(brink - 5.0, brink - 0.5, d)
			var basin := 1.0 - smoothstep(6.0, 18.0, absf(d - brink + RUNOUT))
			var width := 3.6 + 0.55 * sin(d * 0.11 + phase) + 1.4 * basin * (1.0 - cliff)
			var bed := level(d) * cliff - 1.1 - 1.0 * basin * (1.0 - cliff)
			var bank := smoothstep(width - 1.6, width + 2.2, r)
			var target := bed + bank * (2.4 + basin * (1.0 - cliff))
			var k := iz * ForestWorld.BAKE_N + ix
			var blend := smoothstep(width + 2.2, 30.0, r)
			blend = maxf(blend, smoothstep(profile[-1].x + 2.1, profile[-1].x + 4.0, d))
			heights[k] = minf(heights[k], lerpf(target, heights[k], blend))
