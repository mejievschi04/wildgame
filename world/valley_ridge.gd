extends RefCounted
## The divide east of the western river. Deform the same samples for the mesh,
## the collision heightfield, wildlife and trees. Leave the ford, the old camp,
## the western cave and the southern stream at their original elevations.

const REVISION := 1
const EDGE := Vector2(257.0, -510.0)
const END := Vector2(617.0, 305.0)
static var _origin: Vector2i
static var _size: Vector2i
static var _lift := PackedFloat32Array()


static func raise_divide(heights: PackedFloat32Array) -> void:
	var cell := ForestWorld.BAKE_CELL
	var zero := ForestWorld.SPAWN + Vector2.ONE * ForestWorld.HALF
	_origin = Vector2i((zero + EDGE) / cell)
	_size = Vector2i(((END - EDGE) / cell).ceil()) + Vector2i(2, 2)
	_lift.resize(_size.x * _size.y)
	var rock := FastNoiseLite.new()
	rock.seed = 7363
	rock.frequency = 0.012
	rock.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	rock.fractal_octaves = 4
	for j in _size.y:
		var z := (_origin.y + j) * cell - zero.y
		# A saddle leads to the western cave. The tallest spurs overlook the crossing.
		var crest := 468.0 + 21.0 * sin(z * 0.027) + 9.0 * sin(z * 0.054)
		var north := 212.0 - absf(z + 302.0) * 0.97
		var south := maxf(287.0 - absf(z - 63.0) * 1.41, 223.0 - absf(z - 163.0) * 1.21)
		var peak := maxf(0.0, maxf(north, south))
		var end_fade := smoothstep(EDGE.y, EDGE.y + 85.0, z) * (1.0 - smoothstep(218.0, END.y, z))
		for i in _size.x:
			var x := (_origin.x + i) * cell - zero.x
			var noise := rock.get_noise_2d(x * 0.63, z)
			var flank := absf(x - crest - 14.0 * noise)
			var wall := 1.0 - smoothstep(0.0, 155.0, flank)
			var edge := smoothstep(EDGE.x, 344.0, x) * (1.0 - smoothstep(533.0, END.x, x))
			var spine := maxf(0.0, peak - flank * 1.88)
			var rise := lerpf(spine, peak * wall, 0.15) * 0.49
			var ravine := rock.get_noise_2d(x * 0.54 + 100.0, z * 2.4 + x * 0.53)
			rise += wall * (8.0 + noise * (9.0 + peak * 0.112) + ravine * (5.0 + peak * 0.064))
			var k := (_origin.y + j) * ForestWorld.BAKE_N + _origin.x + i
			var added := maxf(0.0, rise) * edge * end_fade * smoothstep(2.0, 7.0, heights[k])
			_lift[j * _size.x + i] = added
			heights[k] += added


## Lift old saves by the displacement of their terrain triangle, once.
static func adjusted(p: Vector3) -> Vector3:
	var grid := (Vector2(p.x, p.z) + Vector2.ONE * ForestWorld.HALF) / ForestWorld.BAKE_CELL - Vector2(_origin)
	var ij := Vector2i(grid.floor())
	if ij.x < 0 or ij.y < 0 or ij.x + 1 >= _size.x or ij.y + 1 >= _size.y:
		return p
	var k := ij.x + ij.y * _size.x
	var uv := grid - Vector2(ij)
	var b := _lift[k + 1]
	var c := _lift[k + _size.x]
	if uv.x + uv.y <= 1.0:
		p.y += _lift[k] * (1.0 - uv.x - uv.y) + b * uv.x + c * uv.y
	else:
		p.y += b * (1.0 - uv.y) + c * (1.0 - uv.x) + _lift[k + _size.x + 1] * (uv.x + uv.y - 1.0)
	return p
