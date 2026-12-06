extends SceneTree
## Draws the clothing icons (hide armour, bone armour, fur cloak) and the spoiled meat icon as 256² PNGs into
## assets/icons/.
## Run:  godot --headless --path . --script res://tools/gen_clothing_icons.gd
## The fill is sampled from the hide icon, so they sit with the painted icons in colour and grain.

const N := 256


func _init() -> void:
	var hide := Image.load_from_file("res://assets/icons/T_Icon_hide.png")
	hide.convert(Image.FORMAT_RGBA8)
	hide.resize(N, N, Image.INTERPOLATE_BILINEAR)
	_save("hide_armor", _vest(hide, false))
	_save("bone_armor", _vest(hide, true))
	_save("fur_cloak", _cloak(hide))
	_save("meat_spoiled", _spoiled(Image.load_from_file("res://assets/icons/T_Icon_meat_raw.png")))
	quit()


## The raw meat icon gone grey-green, with dark blotches.
func _spoiled(src: Image) -> Image:
	src.convert(Image.FORMAT_RGBA8)
	src.resize(N, N, Image.INTERPOLATE_BILINEAR)
	for y in N:
		for x in N:
			var c := src.get_pixel(x, y)
			if c.a < 0.05:
				continue
			var l := c.get_luminance()
			var rot := Color(0.42, 0.46, 0.28).lerp(Color(0.62, 0.6, 0.42), l)
			var blot := sin(x * 0.11 + 1.3) * sin(y * 0.13) + sin(x * 0.05 - y * 0.07) * 0.6
			if blot > 0.75:
				rot = rot.darkened(0.45)
			src.set_pixel(x, y, Color(rot.r, rot.g, rot.b, c.a))
	return src


func _save(id: String, img: Image) -> void:
	var path := "res://assets/icons/T_Icon_%s.png" % id
	img.save_png(ProjectSettings.globalize_path(path))
	print("wrote ", path)


## Leather grain: the hide icon's colour where it is opaque, a warm brown elsewhere, with a soft tint.
func _grain(src: Image, x: int, y: int, tint: Color) -> Color:
	var c := src.get_pixel((x * 3 + 40) % N, (y * 3 + 70) % N)
	if c.a < 0.5:
		c = Color(0.52, 0.37, 0.24)
	c.a = 1.0
	return Color(c.r * tint.r, c.g * tint.g, c.b * tint.b)


static func _in_poly(p: Vector2, poly: PackedVector2Array) -> bool:
	return Geometry2D.is_point_in_polygon(p, poly)


## A sleeveless tunic seen from the front; bone plates sewn on in rows when `bone`.
func _vest(src: Image, bone: bool) -> Image:
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var body := PackedVector2Array([
		Vector2(88, 34), Vector2(110, 46), Vector2(128, 70), Vector2(146, 46), Vector2(168, 34),
		Vector2(206, 62), Vector2(190, 104), Vector2(184, 228), Vector2(72, 228), Vector2(66, 104), Vector2(50, 62)])
	var neck := PackedVector2Array([Vector2(110, 46), Vector2(128, 70), Vector2(146, 46), Vector2(128, 40)])
	for y in N:
		for x in N:
			var p := Vector2(x, y)
			if not _in_poly(p, body) or _in_poly(p, neck):
				continue
			var c := _grain(src, x, y, Color(0.95, 0.88, 0.8) if bone else Color(1.05, 0.95, 0.85))
			# light from the upper left, a darker hem
			c = c.lightened(clampf((140.0 - x) / 500.0, 0.0, 0.15)).darkened(clampf((y - 170.0) / 300.0, 0.0, 0.2))
			if bone:
				var row := int((y - 84) / 30.0)
				var ry := fposmod(y - 84.0, 30.0)
				var col := fposmod(x - 70.0 + (row % 2) * 13.0, 26.0)
				if y > 84 and y < 214 and ry > 3.0 and ry < 26.0 and col > 2.0 and col < 23.0:
					var shade := 0.86 + 0.14 * (1.0 - ry / 26.0)
					c = Color(0.9 * shade, 0.86 * shade, 0.76 * shade)
			img.set_pixel(x, y, c)
	_lacing(img, Vector2(128, 74), Vector2(128, 200))
	_outline(img, Color(0.12, 0.08, 0.05))
	return img


## A hooded cloak, fur turned out at the collar and hem.
func _cloak(src: Image) -> Image:
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var body := PackedVector2Array([
		Vector2(104, 30), Vector2(152, 30), Vector2(172, 70), Vector2(212, 226), Vector2(44, 226), Vector2(84, 70)])
	var face := PackedVector2Array([Vector2(112, 44), Vector2(144, 44), Vector2(150, 74), Vector2(106, 74)])
	for y in N:
		for x in N:
			var p := Vector2(x, y)
			if not _in_poly(p, body) or _in_poly(p, face):
				continue
			var c := _grain(src, x, y, Color(0.78, 0.66, 0.56))
			var fur := (y > 70 and y < 92) or y > 206
			if fur:
				var n := sin(x * 1.7) * 0.5 + sin(x * 0.63 + y * 0.9) * 0.5
				c = Color(0.62, 0.52, 0.4).lightened(0.1 + 0.12 * n)
			else:
				c = c.darkened(clampf(absf(x - 128.0) / 400.0, 0.0, 0.2))
			img.set_pixel(x, y, c)
	_outline(img, Color(0.1, 0.07, 0.04))
	return img


func _lacing(img: Image, a: Vector2, b: Vector2) -> void:
	var steps := int(a.distance_to(b))
	for i in steps:
		var p := a.lerp(b, float(i) / steps)
		var zig := 5.0 * sin(i * 0.35)
		for w in range(-1, 2):
			var x := int(p.x + zig + w)
			if img.get_pixel(x, int(p.y)).a > 0.5:
				img.set_pixel(x, int(p.y), Color(0.3, 0.2, 0.12))


## A dark 3 px rim round the opaque shape, the way the painted icons are drawn.
func _outline(img: Image, col: Color) -> void:
	var src := img.duplicate() as Image
	for y in N:
		for x in N:
			if src.get_pixel(x, y).a > 0.5:
				continue
			var near := false
			for dy in range(-3, 4):
				for dx in range(-3, 4):
					var xx := x + dx
					var yy := y + dy
					if xx >= 0 and yy >= 0 and xx < N and yy < N and src.get_pixel(xx, yy).a > 0.5:
						near = true
						break
				if near:
					break
			if near:
				img.set_pixel(x, y, col)
