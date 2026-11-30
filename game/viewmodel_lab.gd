extends Node3D
## ViewmodelTestLab (scenes/viewmodel_test_lab.tscn): every item that can be held, in the player's own viewmodel
## hierarchy (Camera3D → ViewRoot → hand anchor → item root → Model → Hand), without loading the world. For checking
## the static hold and grip of each item, its blows, guard and aim, the clearance to a wall in front, and how it sits
## at different FOVs and aspect ratios.
##
##   godot --path . res://scenes/viewmodel_test_lab.tscn -- [options]
##     --lab-items=all | stone_axe,spear,...     (default all equippable items, then empty hands)
##     --lab-poses=rest,windup,strike,through,heavy_windup,heavy_strike,heavy_through,block,aim   (default rest)
##     --lab-fov=80                              camera FOV (the game's default is 80)
##     --lab-wall=0                              distance of a wall in front of the camera (0 = none)
##     --lab-out=DIR                             save one PNG per item and pose into DIR, then quit
##     --lab-sheet=1                             also a contact sheet DIR/sheet_<pose>.png (all items, 4 per row)
##
## Interactive (no --lab-out): ←/→ item, ↑/↓ pose, +/- FOV, W wall on/off.
## The poses are the game's own data (Player.MOVES, Player.BLOCK_POSE, each item's ViewmodelProfile), applied with the
## same formula the player uses, so what is seen here is what is seen in play.

const PlayerScript := preload("res://player/player.gd")

var args := {}
var cam: Camera3D
var view_root: Node3D
var hand_root: Node3D
var _items: Array[StringName] = []
var _poses: PackedStringArray = ["rest"]
var _built: Dictionary = {}
var _i := 0
var _p := 0
var _wall: MeshInstance3D
var _label: Label
var _out := ""
var _frame := 0
var _shots: Array = []   # [item, pose, path]
var _variants: PackedStringArray = []


func _ready() -> void:
	add_to_group("viewmodel_host")
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--") and "=" in a:
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1]
	_stage()
	var list := str(args.get("lab-items", "all"))
	if list == "all":
		for item: ItemData in ItemDB.items.values():
			if item.is_equippable():
				_items.append(item.id)
		_items.sort()
		_items.append(&"")
	else:
		for s in list.split(","):
			_items.append(StringName(s))
	_poses = str(args.get("lab-poses", "rest")).split(",")
	ArmIK.enabled = str(args.get("lab-ik", "1")) != "0"
	if args.has("lab-shoulder"):  # x,y,z: try where the IK's shoulder sits (camera space)
		var v := str(args["lab-shoulder"]).split_floats(",")
		ArmIK.SHOULDER = Vector3(v[0], v[1], v[2])
	if args.has("lab-pole"):  # x,y,z: try where the elbow points
		var v := str(args["lab-pole"]).split_floats(",")
		ArmIK.POLE = Vector3(v[0], v[1], v[2])
	# --lab-variants="a=px,py,pz,hx,hy,hz,fx,fy,fz,roll[,bend];b=..." with a single --lab-items: one shot per variant
	# of the item's hold (grip position, handle and forearm directions, roll, wrist bend), for trying holds side by side
	if args.has("lab-variants") and _items.size() == 1:
		_variants = str(args["lab-variants"]).split(";")
		_poses = PackedStringArray()
		for v in _variants:
			_poses.append(v.split("=")[0])
	if args.has("lab-handles"):  # each held item's handle: radius along it, and where and how tight the fist sits
		_handles()
		get_tree().quit.call_deferred()
		return
	if args.has("lab-measure"):
		_measure()
		get_tree().quit()
		return
	_out = str(args.get("lab-out", ""))
	if _out != "":
		DirAccess.make_dir_recursive_absolute(_out)
	await HandModels.warm_assets(get_tree())
	_show()
	if args.has("lab-editor"):  # open the Viewmodel Editor (for screenshots of it)
		get_node("/root/ViewmodelEditor").call_deferred("_toggle")


## Where each item model's handle really is (model space): its bounds, and the centre and radius of the handle's
## cross-section around the origin height, which is where the hand closes. Items whose handle is off the +Y axis or
## thicker than the fist (radius 0.021 m) need grip_offset or a model fix.
func _measure() -> void:
	for id: StringName in _items:
		if id == &"":
			continue
		var path := AssetLib.item_model_path(id)
		if path == "":
			continue
		var m := AssetLib.instance(path)
		var pts := PackedVector3Array()
		for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
			var xf := Transform3D()
			var n: Node = mi
			while n != m and n != null:
				xf = (n as Node3D).transform * xf
				n = n.get_parent()
			for s in mi.mesh.get_surface_count():
				for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					pts.append(xf * v)
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for v in pts:
			lo = lo.min(v)
			hi = hi.max(v)
		var band := PackedVector3Array()
		for v in pts:
			if absf(v.y) < 0.025:
				band.append(v)
		var c := Vector3.ZERO
		for v in band:
			c += v
		c = c / maxf(band.size(), 1)
		var r := 0.0
		for v in band:
			r = maxf(r, Vector2(v.x - c.x, v.z - c.z).length())
		print("MEASURE %-14s y %.3f..%.3f  x %.3f..%.3f  z %.3f..%.3f  | handle at y=0: centre (%.3f, %.3f) radius %.3f (%d verts)" % [
			id, lo.y, hi.y, lo.x, hi.x, lo.z, hi.z, c.x, c.z, r, band.size()])
		m.free()


func _handles() -> void:
	for id: StringName in _items:
		if id == &"" or id == &"bow" or not HandModels.shows_hand(id):
			continue
		var p := HandModels.profile(id)
		var hp := p.hand_point()
		var prof := PackedStringArray()
		for k in range(-24, 25, 2):
			var y := k * 0.01
			var r := HandModels.handle_radius(id, Vector3(hp.x, y, hp.z))
			if r > 0.0:
				prof.append("%+.2f:%.1f" % [y, r * 1000.0])
		var r0 := HandModels.handle_radius(id, hp)
		print("HANDLE %-13s grip y %+.3f r %.1f mm (hand %.1f mm, hole %.1f) curl %+.0f°  | %s" % [id, hp.y, r0 * 1000.0,
			r0 * p.item_scale / HandModels.HAND_SCALE * 1000.0, HandModels.HAND_HOLE_R * 1000.0, HandModels.grip_curl(id),
			" ".join(prof)])


func _stage() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 28, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	ground.mesh = pm
	var gm := Graybox.tex("Mud", Color(0.75, 0.72, 0.66)).duplicate() as StandardMaterial3D
	gm.uv1_scale = Vector3(60, 60, 1)
	ground.material_override = gm
	add_child(ground)
	# the player: eye at standing height, the same hierarchy and anchor as Player
	var head := Node3D.new()
	head.position = Vector3(0, PlayerScript.EYE_STAND, 0)
	add_child(head)
	cam = Camera3D.new()
	cam.near = 0.05
	cam.fov = float(args.get("lab-fov", "80"))
	head.add_child(cam)
	cam.current = true
	view_root = Node3D.new()
	view_root.name = "ViewRoot"
	cam.add_child(view_root)
	hand_root = Node3D.new()
	hand_root.position = PlayerScript.HAND_REST
	hand_root.rotation_degrees = Vector3(-8, -12, 0)
	hand_root.scale = Vector3.ONE * 0.75
	view_root.add_child(hand_root)
	_wall = Graybox.part_mat(self, Graybox.box(Vector3(3.0, 3.0, 0.2)), Graybox.tex("Log"), Vector3.ZERO)
	_wall.visible = false
	_set_wall(float(args.get("lab-wall", "0")))
	# a target at the crosshair 1.4 m out (where blows land), to judge reach
	var post := Graybox.part_mat(self, Graybox.cylinder(0.18, 0.2, 2.4, 10), Graybox.tex("Log"), Vector3(0.0, 1.2, -1.4))
	post.name = "Target"
	var ui := CanvasLayer.new()
	add_child(ui)
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	ui.add_child(_label)
	var cross := ColorRect.new()
	cross.size = Vector2(4, 4)
	cross.color = Color(1, 1, 1, 0.9)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.position -= Vector2(2, 2)
	ui.add_child(cross)


func _set_wall(d: float) -> void:
	_wall.visible = d > 0.0
	if d > 0.0:
		_wall.position = Vector3(0, PlayerScript.EYE_STAND, -d - 0.1)


func _visual(id: StringName) -> Node3D:
	if not _built.has(id):
		var v := HandModels.build_bare() if id == &"" else HandModels.build(id)
		hand_root.add_child(v)
		if id == &"bow":
			HandModels.nock_arrow(v)
		_built[id] = v
	return _built[id]


func _show() -> void:
	for id: StringName in _built:
		(_built[id] as Node3D).visible = false
	var id := _items[_i]
	var pose := _poses[_p]
	if not _variants.is_empty():
		var g := _variants[_p].split("=")[1].split_floats(",")
		var prof := HandModels.profile(id)
		prof.grip_position = Vector3(g[0], g[1], g[2])
		prof.handle_direction = Vector3(g[3], g[4], g[5])
		prof.forearm_direction = Vector3(g[6], g[7], g[8])
		prof.handle_roll = g[9]
		prof.wrist_bend = g[10] if g.size() > 10 else 0.0
		if g.size() > 13:  # ,gpx,gpy,gpz: the fist's point on the item, ,scale
			prof.grip_point = Vector3(g[11], g[12], g[13])
		if g.size() > 14:
			prof.item_scale = g[14]
		if g.size() > 18:  # ,left offset,lfx,lfy,lfz: a second (left) hand on the haft
			prof.left_hand = true
			prof.left_grip_offset = g[15]
			prof.left_forearm = Vector3(g[16], g[17], g[18])
		if g.size() > 19:
			prof.left_roll = g[19]
		if _built.has(id):
			(_built[id] as Node3D).free()
			_built.erase(id)
		pose = str(args.get("lab-variant-pose", "rest"))
	var v := _visual(id)
	v.visible = true
	if args.has("lab-skin"):  # try the hand's skin material: sss=0..1, spec=0..1, rough=+x (debug)
		var opts := {}
		for kv in str(args["lab-skin"]).split(";"):
			var pr := kv.split("=")
			opts[pr[0]] = float(pr[1])
		for mi: MeshInstance3D in v.find_children("*", "MeshInstance3D", true, false):
			for sidx in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(sidx) as BaseMaterial3D
				if mat == null or not String(mat.resource_name).ends_with("_Skin"):
					continue
				var d := mat.duplicate() as BaseMaterial3D
				if opts.has("sss"):
					d.subsurf_scatter_enabled = opts["sss"] > 0.0
					d.subsurf_scatter_strength = opts["sss"]
				if opts.has("spec"):
					d.metallic_specular = opts["spec"]
				if opts.has("metal"):
					d.metallic = opts["metal"]
				print("LABSKIN ", mi.name, " albedo ", d.albedo_color, " tex ", d.albedo_texture != null, " metallic ", d.metallic, " mtex ", d.metallic_texture != null, " rough ", d.roughness, " sss ", d.subsurf_scatter_enabled, " spec ", d.metallic_specular)
				mi.set_surface_override_material(sidx, d)
	if args.has("lab-hide-item"):  # the hand alone: every mesh of the item model hidden, the hand's kept
		var mdl := v.get_node_or_null("Model")
		if mdl:
			for mi: MeshInstance3D in mdl.find_children("*", "MeshInstance3D", true, false):
				var is_hand := false
				var n: Node = mi
				while n != null and n != mdl:
					if n.name == &"Hand":
						is_hand = true
					n = n.get_parent()
				mi.visible = is_hand
	_apply_pose(id, v, pose)
	if args.has("lab-debug") and not v.has_meta(&"dbg_att"):  # a marker on a finger bone: where it really is
		var sks := v.find_children("*", "Skeleton3D", true, false)
		if not sks.is_empty():
			var att := BoneAttachment3D.new()
			att.bone_name = "index_02_r"
			(sks[0] as Node).add_child(att)
			v.set_meta(&"dbg_att", att)
			var att2 := BoneAttachment3D.new()
			att2.bone_name = "hand_r"
			(sks[0] as Node).add_child(att2)
			v.set_meta(&"dbg_att2", att2)
	if args.has("lab-debug"):  # where the item, its model and the hand ended up (an item that cannot be seen)
		var mm := v.get_node_or_null("Model") as Node3D
		var hh := v.get_node_or_null("Model/Hand") as Node3D
		print("LAB %s %s: root %s model %s scale %s hand %s" % [id, pose, v.global_position, mm.global_position if mm else null,
			mm.scale if mm else null, hh.global_position if hh else null])
	_label.text = "%s   ·   %s   ·   FOV %d   (%d/%d)" % [String(id) if id != &"" else "empty hands", (_poses[_p] + " (" + pose + ")") if not _variants.is_empty() else pose, int(cam.fov), _i + 1, _items.size()]
	_frame = 0


## The item root turned round the elbow by a [rot, pos, twist] pose, exactly as Player._apply_swing_pose does.
func _apply_pose(id: StringName, v: Node3D, pose: String) -> void:
	var m := v.get_node_or_null("Model") as Node3D
	# blows and the guard are posed from the combat hold, as the player eases into it when a blow starts
	var fight := pose != "rest" and pose != "aim"
	HandModels.apply_hold(id, v, 1.0 if pose == "aim" else 0.0, 1.0 if fight else 0.0)
	var p: Array = PlayerScript.REST_POSE
	match pose:
		"windup", "strike":
			p = PlayerScript.MOVES[PlayerScript.move_for(id, false)][pose]
		"heavy_windup", "heavy_strike":
			p = PlayerScript.MOVES[PlayerScript.move_for(id, true)][pose.trim_prefix("heavy_")]
		"through", "heavy_through":  # the follow-through of a blow that misses
			p = PlayerScript._through(PlayerScript.MOVES[PlayerScript.move_for(id, pose == "heavy_through")])
		"block":
			p = PlayerScript.BLOCK_POSE
		_ when pose.begins_with("raw:"):  # raw:rx/ry/rz/px/py/pz/twist: try a blow pose without editing MOVES
			var r := pose.substr(4).split_floats("/")
			p = [Vector3(r[0], r[1], r[2]), Vector3(r[3], r[4], r[5]), r[6]]
	if id == &"bow" and m:
		var view := HandModels.bow_view_transform(1.0 if pose == "aim" else 0.0, 0.0)
		m.transform = (hand_root.transform * v.transform).affine_inverse() * view
	var pivot := HandModels.swing_pivot(id)
	var b := Basis.from_euler((p[0] as Vector3) * (PI / 180.0))
	if float(p[2]) != 0.0:
		b = b * Basis(HandModels.forearm_toward(id).normalized(), deg_to_rad(float(p[2])))
	v.transform = Transform3D(b, pivot - b * pivot + (p[1] as Vector3))
	if id == &"":
		HandModels.set_fingers(v.get_node("Model/Hand"), &"Fist" if pose != "rest" else &"Partial", 0.0)


func _process(_delta: float) -> void:
	if _items.is_empty() or _built.is_empty():
		return
	_frame += 1
	if args.has("lab-debug") and _frame == 7:
		for id: StringName in _built:
			var v: Node3D = _built[id]
			if v.visible and v.has_meta(&"dbg_att"):
				var sk := v.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
				var names := PackedStringArray()
				for b in sk.get_bone_count():
					names.append(sk.get_bone_name(b))
				print("LABDBG bones ", names)
				for mi: MeshInstance3D in v.find_children("*", "MeshInstance3D", true, false):
					if mi.skin:
						var binds := PackedStringArray()
						for k in mi.skin.get_bind_count():
							binds.append("%s/%d" % [mi.skin.get_bind_name(k), mi.skin.get_bind_bone(k)])
						print("LABDBG skin ", mi.name, " ", binds)
				print("LABDBG index_02 att ", (v.get_meta(&"dbg_att") as Node3D).global_position, " hand att ", (v.get_meta(&"dbg_att2") as Node3D).global_position,
					" skel ", sk.global_position, " via pose ", sk.global_transform * sk.get_bone_global_pose(sk.find_bone("index_02_r")).origin)
	if _out == "" or _frame != 8:
		return
	var id := _items[_i]
	var path := "%s/%s_%s.png" % [_out, String(id) if id != &"" else "empty", _poses[_p].replace(":", "_").replace("/", "_")]
	get_viewport().get_texture().get_image().save_png(path)
	_shots.append([id, _poses[_p], path])
	_p += 1
	if _p >= _poses.size():
		_p = 0
		_i += 1
	if _i >= _items.size():
		if str(args.get("lab-sheet", "0")) == "1":
			_sheets()
		print("LAB done: %d shots in %s" % [_shots.size(), _out])
		get_tree().quit()
		return
	_show()


## One contact sheet per pose: every item side by side (4 per row, each a quarter-size frame).
func _sheets() -> void:
	var groups: Array = ["variants"] if not _variants.is_empty() else Array(_poses)
	for pose in groups:
		var imgs: Array[Image] = []
		for s: Array in _shots:
			if s[1] == pose or pose == "variants":
				imgs.append(Image.load_from_file(s[2]))
		if imgs.is_empty():
			continue
		var w := imgs[0].get_width() / 2
		var h := imgs[0].get_height() / 2
		var cols := 4
		var rows := ceili(imgs.size() / float(cols))
		var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
		for k in imgs.size():
			var im := imgs[k]
			im.resize(w, h, Image.INTERPOLATE_BILINEAR)
			im.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((k % cols) * w, (k / cols) * h))
		sheet.save_png("%s/sheet_%s.png" % [_out, pose])


# ---------------------------------------------------------------- Viewmodel Editor hooks (debug/viewmodel_editor.gd)

func current_item_id() -> StringName:
	return _items[_i] if not _items.is_empty() else &""


func current_visual() -> Node3D:
	return _built.get(current_item_id())


func rebuild_viewmodel(id: StringName) -> void:
	if _built.has(id):
		(_built[id] as Node3D).free()
		_built.erase(id)
	_show()


func preview_equip(id: StringName) -> void:
	var k := _items.find(id)
	if k >= 0:
		_i = k
		_show()


## Shows a pose by name (rest, windup, strike, heavy_windup, heavy_strike, block, aim).
func preview(pose: String) -> void:
	var k := Array(_poses).find(pose)
	if k < 0:
		_poses.append(pose)
		k = _poses.size() - 1
	_p = k
	_show()


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed) or _out != "":
		return
	match (e as InputEventKey).keycode:
		KEY_RIGHT:
			_i = (_i + 1) % _items.size()
		KEY_LEFT:
			_i = (_i - 1 + _items.size()) % _items.size()
		KEY_DOWN:
			_p = (_p + 1) % _poses.size()
		KEY_UP:
			_p = (_p - 1 + _poses.size()) % _poses.size()
		KEY_EQUAL, KEY_KP_ADD:
			cam.fov = minf(cam.fov + 5.0, 110.0)
		KEY_MINUS, KEY_KP_SUBTRACT:
			cam.fov = maxf(cam.fov - 5.0, 50.0)
		KEY_W:
			_set_wall(0.0 if _wall.visible else 0.6)
	_show()
