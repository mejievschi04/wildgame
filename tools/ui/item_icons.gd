extends Node
## Bakes the item pictures (assets/icons/T_Icon_<id>.png, 256 px) from the game's own item models, all under one light:
##   Godot --path . --windowed res://tools/ui/item_icons.tscn        (OUT=<dir> to write elsewhere, ONLY=a,b for some)
## The longest side of a thing lies along the diagonal, so a stick fills its cell as well as a stone does. Things that
## borrow a model (MODEL_ALIAS) keep borrowing the picture too, but for the log, drawn from the one on the shoulder.

const PX := 256
const FILL := 0.9
const KEEP: Array[StringName] = [&"hide_armor", &"bone_armor", &"fur_cloak"]

func _ready() -> void:
	var out := OS.get_environment("OUT") if OS.get_environment("OUT") != "" else "res://assets/icons"
	var only := OS.get_environment("ONLY")
	var vp := SubViewport.new()
	vp.size = Vector2i(PX, PX) * 2
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.82, 0.9)
	env.ambient_light_energy = 0.9
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	for l: Array in [[Vector3(-45, -35, 0), Color(1.0, 0.93, 0.82), 1.9], [Vector3(-20, 150, 0), Color(1.0, 0.75, 0.5), 1.2]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = l[0]
		sun.light_color = l[1]
		sun.light_energy = l[2]
		vp.add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.position = Vector3(0, 0, 20)
	cam.near = 0.05
	vp.add_child(cam)
	for id: StringName in ItemDB.items:
		if only != "" and not String(id) in only.split(","):
			continue
		if id in KEEP or (AssetLib.MODEL_ALIAS.has(id) and id != &"log"):
			continue
		var path := AssetLib.item_model_path(id)
		if path == "":
			print("R no model ", id)
			continue
		var pivot := Node3D.new()
		vp.add_child(pivot)
		var m: Node3D
		if id == &"log":
			m = Node3D.new()
			var trunk := MeshInstance3D.new()
			trunk.mesh = LogPiece.generic_mesh(&"")
			m.add_child(trunk)
		else:
			m = AssetLib.instance(path)
		pivot.add_child(m)
		var pts := PackedVector3Array()
		for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
			for v in mi.mesh.get_faces():
				pts.append(mi.global_transform * v)
		var box := AABB(pts[0], Vector3.ZERO)
		for p in pts:
			box = box.expand(p)
		# lay the long side along x, the next one up, the thin one toward the eye; squat things are seen from above
		var s := box.size
		var order := [0, 1, 2]
		order.sort_custom(func(a: int, b: int) -> bool: return s[a] > s[b])
		var long: float = s[order[0]] / maxf(s[order[1]], 0.001)
		var turn := Basis.IDENTITY
		if long > 1.9:
			var rows := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
			rows[0][order[0]] = 1.0
			rows[1][order[1]] = 1.0
			rows[2] = rows[0].cross(rows[1])
			turn = Basis(Vector3(rows[0].x, rows[1].x, rows[2].x), Vector3(rows[0].y, rows[1].y, rows[2].y), Vector3(rows[0].z, rows[1].z, rows[2].z))
			turn = Basis(Vector3.BACK, deg_to_rad(45.0)) * Basis(Vector3.RIGHT, deg_to_rad(18.0)) * Basis(Vector3.UP, deg_to_rad(-34.0) if id == &"log" else 0.0) * turn
		else:
			turn = Basis(Vector3.RIGHT, deg_to_rad(28.0)) * Basis(Vector3.UP, deg_to_rad(-32.0))
		var lo := Vector2.INF
		var hi := -Vector2.INF
		for p in pts:
			var q := turn * p
			lo = lo.min(Vector2(q.x, q.y))
			hi = hi.max(Vector2(q.x, q.y))
		pivot.basis = turn
		var mid := (lo + hi) * 0.5
		pivot.position = Vector3(-mid.x, -mid.y, 0)
		cam.size = maxf(hi.x - lo.x, hi.y - lo.y) / FILL
		for i in 3:
			await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(PX, PX, Image.INTERPOLATE_LANCZOS)
		_lift(img)
		img.save_png("%s/T_Icon_%s.png" % [out, id])
		pivot.queue_free()
		await get_tree().process_frame
	print("R done")
	get_tree().quit()


## Dark stuff (flint, bark, hide) is raised until it stands out from the dark cell it lies in.
func _lift(img: Image) -> void:
	var sum := 0.0
	var n := 0
	for y in range(0, PX, 2):
		for x in range(0, PX, 2):
			var c := img.get_pixel(x, y)
			if c.a > 0.5:
				sum += c.get_luminance()
				n += 1
	var mean := sum / maxf(n, 1.0)
	var g := clampf(log(0.44) / log(clampf(mean, 0.02, 0.95)), 0.45, 1.05)
	for y in PX:
		for x in PX:
			var c := img.get_pixel(x, y)
			if c.a > 0.0:
				img.set_pixel(x, y, Color(pow(c.r, g), pow(c.g, g), pow(c.b, g), c.a))
