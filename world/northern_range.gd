extends RefCounted
## A narrow summit ridge with branching buttresses on the south face.
## Keep the old valley floor, the settlement and the map boundary untouched.

const REVISION := 1
const CENTER := Vector2(200, -3704)
const RADIUS := Vector2(680, 450)


static func inside(x: float, z: float) -> bool:
	return absf(x - CENTER.x) < RADIUS.x and absf(z - CENTER.y) < RADIUS.y


static func shape(heights: PackedFloat32Array, n: int, cell: float, half: float) -> void:
	var lo := Vector2i(((CENTER - RADIUS + Vector2.ONE * half) / cell).floor())
	var hi := Vector2i(((CENTER + RADIUS + Vector2.ONE * half) / cell).ceil())
	var fault := FastNoiseLite.new()
	fault.seed = 12071
	fault.frequency = 0.007
	fault.fractal_octaves = 3
	fault.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	for iz in range(lo.y, hi.y + 1):
		var z := iz * cell - half - CENTER.y
		var fade := smoothstep(-295.0, -160.0, z) * (1.0 - smoothstep(260.0, RADIUS.y, z))
		if fade <= 0.0:
			continue
		for ix in range(lo.x, hi.x + 1):
			var k := iz * n + ix
			var x := ix * cell - half - CENTER.x
			var mask := fade * (1.0 - smoothstep(465.0, RADIUS.x, absf(x))) * smoothstep(220.0, 430.0, heights[k])
			if mask <= 0.0:
				continue
			var seam := z - 36.0 * sin(x * 0.014) - 12.0 * sin(x * 0.043)
			var south := maxf(seam, 0.0)
			var offset := x - 0.16 * south + 9.0 * sin(z * 0.037)
			# Unequal summits, separated by saddles. The shaded north face drops more abruptly.
			var crest := maxf(186.0 - absf(offset) * 0.94, 134.0 - absf(offset + 252.0) * 0.68)
			crest = maxf(crest, 112.0 - absf(offset - 326.0) * 0.54)
			var spine := maxf(0.0, crest - absf(seam) * (0.56 if seam > 0.0 else 1.22))
			# Fractures run down the fall line. The grooves widen towards their fans.
			var rib := fault.get_noise_2d(offset * 1.38, z * 0.38)
			var tooth := fault.get_noise_2d(offset * 4.3 + 43.0, z * 1.1)
			var shoulder := 1.0 - smoothstep(30.0, 360.0, absf(seam))
			var rock := maxf(0.0, 17.0 + rib * 36.0 + tooth * 9.0)
			var trough := absf(offset + 73.0 + 0.39 * south + 8.0 * sin(z * 0.029))
			var gully := (1.0 - smoothstep(2.0, 12.0 + south * 0.10, trough)) * smoothstep(0.0, 90.0, south)
			heights[k] += mask * (spine + shoulder * rock) * (1.0 - 0.82 * gully)
