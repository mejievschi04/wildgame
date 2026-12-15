extends SceneTree
## Makes T_RockGrain.png from T_Rock_diff.jpg: its light and dark only, with the linear mean at 0.5, so that
## AssetLib._grained can multiply it over any rock scan and give the light back by a plain doubling.
##   godot --headless --path . --script tools/rock_grain.gd

const SRC := "res://assets/textures/materials/T_Rock_diff.jpg"
const OUT := "res://assets/textures/materials/T_RockGrain.png"


func _init() -> void:
	var img := Image.load_from_file(SRC)
	var w := img.get_width()
	var h := img.get_height()
	var v := PackedFloat32Array()
	v.resize(w * h)
	var sum := 0.0
	for y in h:
		for x in w:
			var l := pow(img.get_pixel(x, y).srgb_to_linear().get_luminance() + 0.004, 0.45)
			v[y * w + x] = l
			sum += l
	var k := 0.5 * w * h / sum
	var out := Image.create_empty(w, h, false, Image.FORMAT_L8)
	for y in h:
		for x in w:
			var l := clampf(v[y * w + x] * k, 0.0, 1.0)
			out.set_pixel(x, y, Color(l, l, l).linear_to_srgb())
	out.save_png(OUT)
	print("GRAIN saved")
	quit()
