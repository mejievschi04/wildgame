class_name HandModels
extends RefCounted
## First-person viewmodels for held items: the item model in a per-item hold pose.


## How each item is held and moves: a ViewmodelProfile per item in PROFILE_DIR (data/viewmodel/<id>.tres), edited in
## the Inspector or with tools/set_viewmodel_profile.js, checked in scenes/viewmodel_test_lab.tscn. The bow (placed in view space by
## bow_view_transform) and the empty hands (build_bare) have their own poses below.
const PROFILE_DIR := "res://data/viewmodel"
## [position, rotation_degrees, scale] of the bow model before _place_bow takes over, and of the empty right hand.
const HOLD := {
	&"bow": [Vector3(-0.62, 0.42, -0.05), Vector3(6, 14, 24), 1.0],
	# empty hands (HandModels.build_bare): the right fist low on the right, knuckles up and forward
	&"": [Vector3(0.06, 0.0, 0.12), Vector3(30, 0, 70), 1.0],
}
## Copper tools are held, drawn and swung as the stone tool they copy, until they have a model or a profile of their own.
const COPPER_OF := {&"copper_axe": &"stone_axe", &"copper_knife": &"flint_knife", &"copper_spear": &"spear",
	&"copper_pick": &"stone_pick"}
## The striking part of each copper tool in its model's space: these triangles are drawn in copper, the rest stays.
const COPPER_PARTS := {
	&"copper_axe": [AABB(Vector3(-0.3, 0.2, -0.2), Vector3(0.23, 0.4, 0.4)), AABB(Vector3(0.06, 0.24, -0.2), Vector3(0.2, 0.3, 0.4))],
	&"copper_knife": [AABB(Vector3(-0.1, 0.07, -0.1), Vector3(0.2, 0.2, 0.2))],
	&"copper_spear": [AABB(Vector3(-0.2, 0.98, -0.2), Vector3(0.4, 0.5, 0.4))],
	&"copper_pick": [AABB(Vector3(-0.3, 0.35, -0.1), Vector3(0.25, 0.25, 0.2)), AABB(Vector3(0.058, 0.35, -0.1), Vector3(0.2, 0.25, 0.2))],
}
const COPPER_COLOR := Color(0.78, 0.4, 0.23)
static var _profiles: Dictionary = {}
static var _copper_meshes: Dictionary = {}


static func model_path(id: StringName) -> String:
	var path := AssetLib.item_model_path(id)
	return path if path != "" or not COPPER_OF.has(id) else AssetLib.item_model_path(COPPER_OF[id])


static func _copper_head(id: StringName, model: Node3D) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var key := "%s:%s" % [id, mi.name]
		if not _copper_meshes.has(key):
			_copper_meshes[key] = _split_copper(mi, COPPER_PARTS[id])
		mi.mesh = _copper_meshes[key]


static func _split_copper(mi: MeshInstance3D, parts: Array) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		var copper := PackedInt32Array()
		for t in range(0, indices.size() - 2, 3):
			var tri := indices.slice(t, t + 3)
			var mid := (verts[tri[0]] + verts[tri[1]] + verts[tri[2]]) / 3.0
			if parts.any(func(part: AABB) -> bool: return part.has_point(mid)):
				copper.append_array(tri)
			else:
				kept.append_array(tri)
		var base := mi.get_active_material(s)
		_add_surface(out, arrays, kept, base)
		_add_surface(out, arrays, copper, _copper_material(base))
	return out


static func _add_surface(out: ArrayMesh, arrays: Array, indices: PackedInt32Array, mat: Material) -> void:
	if indices.is_empty():
		return
	var part := arrays.duplicate()
	part[Mesh.ARRAY_INDEX] = indices
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part)
	out.surface_set_material(out.get_surface_count() - 1, mat)


static func _copper_material(base: Material) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COPPER_COLOR
	mat.metallic = 0.8
	mat.roughness = 0.42
	var worked := base as BaseMaterial3D
	if worked != null and worked.normal_enabled:
		mat.normal_enabled = true
		mat.normal_texture = worked.normal_texture
		mat.normal_scale = worked.normal_scale
		mat.uv1_scale = worked.uv1_scale
		mat.uv1_offset = worked.uv1_offset
		mat.cull_mode = worked.cull_mode
	return mat


## The item's profile (cached); an item without one gets a neutral default so nothing breaks.
static func profile(id: StringName) -> ViewmodelProfile:
	var p: ViewmodelProfile = _profiles.get(id)
	if p == null:
		var path := "%s/%s.tres" % [PROFILE_DIR, id]
		if id != &"" and ResourceLoader.exists(path):
			p = load(path) as ViewmodelProfile
		elif COPPER_OF.has(id):
			p = profile(COPPER_OF[id])
		if p == null:
			p = ViewmodelProfile.new()
			p.item_id = id
			if id == &"":
				p.mass = 0.45
				p.sway = 0.55
				p.bob = 0.45
				p.sprint = 0.4
				p.length = 0.35
			elif id == &"bow":
				p.mass = 0.65
				p.sway = 0.7
				p.bob = 0.5
				p.sprint = 0.75
				p.breath = 0.8
				p.show_hand = false
		_profiles[id] = p
	return p


## Drops cached profiles (after the Viewmodel Editor saved one, or to reload edited files).
static func reload_profiles() -> void:
	_profiles.clear()


## Held items and the hand round them are drawn this much bigger than the 0.75-scaled hand anchor gave them, scaled
## about the grip (the fist stays where it is on screen). At 0.75 a 1.9 m spear held 0.6 m from the eye read as a
## 1.3 m toy; this brings them to their real size at arm's length, as other first-person games show them.
const VIEW_SCALE := 1.4
## The hands (and forearms) are drawn this much bigger again than the items they hold, as first-person games show
## them: a hand at true size beside a tool at arm's length reads small and weak. Scaled about the grip, so the fist
## stays round the handle.
const HAND_SCALE := 1.18
## The bow is placed in view space by its own transform and already spans most of the view: kept as it was.
const BOW_SCALE_UP := 1.0
## The player's skinned forearm and hand (tools/blender/gen_fp_hand.py): rest pose closed round a handle, with
## the poses Grip / Open / Fist as animations. The left hand is the same model mirrored (mirror_left).
const HAND_PATH := "res://assets/models/humans/SM_FP_Hand_R.gltf"
## How fast the fingers move between poses (seconds).
const FINGER_BLEND := 0.14
## Items held without the right hand drawn (the bow is held in the left hand; small stones are thrown).
## Held in the left hand (its own hand model, its forearm coming from the lower left).
const LEFT_HAND := [&"bow"]
## Whether the right hand is drawn round the item (the bow is held in the left hand).
static func shows_left_hand(id: StringName) -> bool:
	return id == &"" or id == &"bow" or (id != &"" and profile(id).left_hand)


static func shows_hand(id: StringName) -> bool:
	return id != &"bow" and (id == &"" or profile(id).show_hand)


## Places a built item's Model (and the hand round it) at its hold, eased by `aim_w` (0..1) toward its aiming hold:
## rotations turned the shortest way so a shaft never loops round on the way.
## `combat_w` (0..1) eases it on toward the combat hold the blows and guard are tuned from (ViewmodelProfile).
## `roll` (degrees) turns the item further round its handle, the fist staying put: a blow that needs the edge facing
## another way than the combat hold has it (Player.MOVES "roll": the overhead chop leads with the edge down).
static func apply_hold(id: StringName, root: Node3D, aim_w := 0.0, combat_w := 0.0, roll := 0.0) -> void:
	var m := root.get_node_or_null("Model") as Node3D
	if m == null or id == &"bow" or id == &"":
		return
	var p := profile(id)
	var e := aim_w * aim_w * (3.0 - 2.0 * aim_w) if p.has_aim else 0.0
	var c := combat_w * combat_w * (3.0 - 2.0 * combat_w) if p.has_combat else 0.0
	var sc := p.item_scale * VIEW_SCALE
	var mq := p.item_basis().get_rotation_quaternion().slerp(p.item_basis(true).get_rotation_quaternion(), e)
	mq = mq.slerp(p.item_basis(false, true).get_rotation_quaternion(), c)
	if roll != 0.0:
		mq = mq * Quaternion(Vector3.UP, deg_to_rad(-roll))
	var mb := Basis(mq)
	var hp := p.hand_point().lerp(p.hand_point(true), c)
	m.basis = mb.scaled(Vector3.ONE * sc)
	m.position = p.grip_position.lerp(p.position(true), e).lerp(p.position(false, true), c) - mb * (hp * sc)
	var hand := m.get_node_or_null("Hand") as Node3D
	if hand:
		var hq := p.hand_basis().get_rotation_quaternion().slerp(p.hand_basis(true).get_rotation_quaternion(), e)
		hq = hq.slerp(p.hand_basis(false, true).get_rotation_quaternion(), c)
		if roll != 0.0:
			hq = Quaternion(Vector3.UP, deg_to_rad(roll)) * hq
		hand.basis = Basis(hq).scaled(hand.scale)
		hand.position = hp
	var lh := m.get_node_or_null("HandL") as Node3D
	if lh and p.left_hand:
		lh.visible = e < 0.5   # a throw is one-handed: the left hand lets go as the spear is raised
	var fire := root.get_node_or_null("TorchFire") as Node3D
	if fire:
		fire.position = m.transform * TORCH_HEAD


## Motion settings of an item (ViewmodelMotion): mass, sway, bob, sprint, breath, length.
static func feel(id: StringName) -> Dictionary:
	var p := profile(id)
	return {"mass": p.mass, "sway": p.sway, "bob": p.bob, "sprint": p.sprint, "length": p.length, "breath": p.breath}


const FOREARM_TOWARD := Vector3(0.45, -0.55, 1.0)  # empty right hand: back toward the eye, low right
const FOREARM_TOWARD_L := Vector3(-0.35, -0.6, 1.0)  # the left hand's forearm: back toward the eye, low left


## Where the forearm goes from the grip (hand anchor space): the axis a blow twists the forearm about.
static func forearm_toward(id: StringName) -> Vector3:
	if id in LEFT_HAND:
		return FOREARM_TOWARD_L
	if id == &"":
		return FOREARM_TOWARD
	var p := profile(id)
	return p.swing_forearm if p.swing_forearm != Vector3.ZERO else p.forearm()


## Yaw (degrees, about the handle = the item's +Y) that points the hand's forearm (its +Z) most toward `toward`.
static func _forearm_yaw(item_basis: Basis, toward := FOREARM_TOWARD, _mirrored := false) -> float:
	var target := toward.normalized()
	var best := 0.0
	var best_dot := -INF
	for k in 36:
		var yaw := k * 10.0
		var d := item_basis * Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(0, 0, 1)
		var dot := d.normalized().dot(target)
		if dot > best_dot:
			best_dot = dot
			best = yaw
	return best


## Where the arrow's nock sits on the bow string, in the bow model's space (printed by gen_items.py b_bow: the
## string 0.195 m behind the grip; the arrow rests on the right of the stave, just above the grip).
const NOCK := Vector3(0.032, 0.03, 0.195)


## The left hand is the right one mirrored across its handle (the model's X): `s` is the scale it would have.
static func mirror_left(s: Vector3) -> Vector3:
	return Vector3(-s.x, s.y, s.z)


## Blends a hand's fingers (or every hand under `n`) into a pose: &"Grip", &"Open" or &"Fist".
static func set_fingers(n: Node, pose: StringName, blend := FINGER_BLEND) -> void:
	var players: Array = [n] if n is AnimationPlayer else n.find_children("*", "AnimationPlayer", true, false)
	for ap: AnimationPlayer in players:
		if not ap.has_animation(pose) or (ap.current_animation == pose and ap.is_playing()):
			continue
		# Each pose is a still clip a frame long: looped, so it keeps playing while the blend into it runs its
		# course (a clip that ends mid-blend freezes the fingers half way between two poses).
		var anim := ap.get_animation(pose)
		if anim.loop_mode != Animation.LOOP_LINEAR:
			anim.loop_mode = Animation.LOOP_LINEAR
		ap.play(pose, blend)


## Empty hands, as The Forest shows them: both forearms low in the corners of the view, hands half closed (Partial); the right
## one clenches into a fist to punch. Built like an item's viewmodel (a "Model" the swing turns round the elbow).
## Static vars so AutoShot can tune them (SHOT_BARE). The right hand's place is HOLD[&""] (the swing pivots on it).
static var BARE_R_ROT := Vector3(30, 0, 70)
static var BARE_L := Vector3(-0.7, 0.0, 0.12)       # the left hand's place (hand anchor space)
static var BARE_L_ROT := Vector3(30, 0, -70)


static func build_bare() -> Node3D:
	var root := Node3D.new()
	root.name = "BareHands"
	if not ResourceLoader.exists(HAND_PATH):
		return root
	var pose: Array = HOLD[&""]
	var m := Node3D.new()
	m.name = "Model"
	m.position = pose[0]
	m.rotation_degrees = BARE_R_ROT
	m.scale = Vector3.ONE * VIEW_SCALE
	root.add_child(m)
	var right := AssetLib.instance(HAND_PATH)
	right.name = "Hand"
	ArmIK.attach(right, 1.0)
	right.scale = Vector3.ONE * HAND_SCALE
	right.rotation_degrees = Vector3(0, _forearm_yaw(m.basis, FOREARM_TOWARD), 0)
	m.add_child(right)
	HumanNPC._tune_skin(right)
	var lm := Node3D.new()
	lm.name = "ModelL"
	lm.position = BARE_L
	lm.rotation_degrees = BARE_L_ROT
	root.add_child(lm)
	var left := AssetLib.instance(HAND_PATH)
	left.name = "HandL"
	ArmIK.attach(left, -1.0)
	left.rotation_degrees = Vector3(0, _forearm_yaw(lm.basis, FOREARM_TOWARD_L), 0)
	left.scale = mirror_left(Vector3.ONE * VIEW_SCALE * HAND_SCALE)
	lm.add_child(left)
	HumanNPC._tune_skin(left)
	_no_shadows(root)
	_viewmodel_materials(root)
	set_fingers(root, &"Partial", 0.0)   # ready, half closed (the guide's "Partial")
	return root


static func warm_assets(tree: SceneTree) -> void:
	var paths := PackedStringArray([HAND_PATH, AssetLib.item_model_path(&"arrow")])
	for item: ItemData in ItemDB.items.values():
		if item.is_equippable():
			paths.append(model_path(item.id))
			paths.append(AssetLib.item_icon_path(item.id))
	await AssetLib.warm_assets(paths, tree)


static func build(id: StringName) -> Node3D:
	var root := Node3D.new()
	var path := model_path(id)
	if path != "":
		var m := AssetLib.instance(path)
		m.name = "Model"
		if COPPER_OF.has(id) and AssetLib.item_model_path(id) == "":
			_copper_head(id, m)
		var prof := profile(id)
		if id in LEFT_HAND:
			var pose: Array = HOLD[id]
			m.position = pose[0]
			m.rotation_degrees = pose[1]
			m.scale = Vector3.ONE * float(pose[2])
		else:
			# the fist at grip_position, the item turned so its handle runs through it (ViewmodelProfile)
			var mb := prof.item_basis()
			var sc := prof.item_scale * VIEW_SCALE
			m.basis = mb.scaled(Vector3.ONE * sc)
			m.position = prof.grip_position - mb * (prof.hand_point() * sc)
		root.add_child(m)
		if prof.show_hand and id not in LEFT_HAND and ResourceLoader.exists(HAND_PATH):
			# The player's own hand around the grip: a child of the item, so it follows its hold pose and swings.
			var hand := AssetLib.instance(HAND_PATH)
			hand.name = "Hand"
			ArmIK.attach(hand, 1.0)
			hand.basis = prof.hand_basis()
			hand.position = prof.hand_point()
			hand.set_meta(&"hold_rotation", prof.hand_basis().get_rotation_quaternion())
			if prof.has_aim:
				hand.set_meta(&"aim_rotation", prof.hand_basis(true).get_rotation_quaternion())
			hand.scale = Vector3.ONE * HAND_SCALE / maxf(prof.item_scale, 0.01)
			m.add_child(hand)
			HumanNPC._tune_skin(hand)
			if prof.finger_pose != &"Grip":
				set_fingers(hand, prof.finger_pose, 0.0)
			# held tight: every finger closed onto this handle's own thickness, on top of the profile's own curls
			var curls := prof.finger_curl.duplicate()
			curls.resize(5)
			var auto := grip_curl(id)
			for f in range(1, 5):
				curls[f] += auto
			curls[0] += auto * 0.5
			FingerAdjust.attach(hand, curls)
		if prof.left_hand and id not in LEFT_HAND and ResourceLoader.exists(HAND_PATH):
			# the second hand of a two-handed hold: the right hand mirrored, closed on the haft further forward
			var lh := AssetLib.instance(HAND_PATH)
			lh.name = "HandL"
			lh.position = Vector3(0.0, prof.left_grip_offset, 0.0)
			var yaw := _forearm_yaw(prof.item_basis(), prof.left_forearm, true) + prof.left_roll
			lh.basis = Basis(Vector3.UP, deg_to_rad(yaw)).scaled(mirror_left(Vector3.ONE * HAND_SCALE / maxf(prof.item_scale, 0.01)))
			m.add_child(lh)
			HumanNPC._tune_skin(lh)
			ArmIK.attach(lh, -1.0)
			var lc := grip_curl_at(id, Vector3(0.0, prof.left_grip_offset, 0.0))
			FingerAdjust.attach(lh, PackedFloat32Array([lc * 0.5, lc, lc, lc, lc]))
		if id in LEFT_HAND and ResourceLoader.exists(HAND_PATH):
			# the bow hand: round the grip at the model's origin, forearm toward the lower left
			var left := AssetLib.instance(HAND_PATH)
			left.name = "HandL"
			ArmIK.attach(left, -1.0)
			left.rotation_degrees = Vector3(0, _forearm_yaw(m.basis, FOREARM_TOWARD_L), 0)
			left.scale = mirror_left(Vector3.ONE * HAND_SCALE * BOW_HAND_SCALE / BOW_VIEW_SCALE)
			m.add_child(left)
			HumanNPC._tune_skin(left)
		if id == &"torch":
			# the top of the burning head (model space), wherever the hold puts it
			var head := m.transform * TORCH_HEAD
			# the shared fire system (torch preset): tongues of flame, sparks and a thread of smoke; the player's own
			# torch light stays on the player (Player._torch_light)
			var flame := FireFX.new()
			flame.name = "TorchFire"
			flame.preset = &"torch"
			flame.light_enabled = false
			flame.forced_lod = 0
			flame.target_intensity = 0.9
			flame.position = head
			root.add_child(flame)
	else:
		Graybox.part(root, Graybox.box(Vector3(0.1, 0.1, 0.1)), Color.GRAY)
	_no_shadows(root)
	_viewmodel_materials(root)
	if id in [&"stone_axe", &"copper_axe"]:
		# Only this axe should lose its depth bias when its edge enters wood.
		var materials: Array[BaseMaterial3D] = []
		var hand := root.get_node_or_null("Model/Hand")
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			if hand and hand.is_ancestor_of(mi):
				continue
			for s in mi.mesh.get_surface_count():
				var source := mi.get_active_material(s) as BaseMaterial3D
				if source:
					var local := source.duplicate() as BaseMaterial3D
					mi.set_surface_override_material(s, local)
					materials.append(local)
		root.set_meta(&"axe_materials", materials)
	if id == &"bow":
		var limbs := {}
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			var index := mi.find_blend_shape_by_name(&"Drawn")
			if index >= 0:
				limbs[mi] = index
		root.set_meta(&"drawn_limbs", limbs)
	return root


## The top of the torch's burning head (model space): where its flame sits, whatever the hold.
const TORCH_HEAD := Vector3(0, 0.44, 0)


## Tools are always held tight: the fist the hand model closes is made for a haft HAND_HOLE_R thick (hand units:
## tools/blender/gen_fp_hand.py closes the fingers until their inner skin lies on a HANDLE_R haft, "finger hole"); a
## thinner or thicker handle where the fist sits gets every finger closed further or opened (FingerAdjust) until
## they lie on it. Measured on the generated hand (the curl bisection it prints): the hole narrows by 0.85 mm per
## degree of FingerAdjust curl.
const HAND_HOLE_R := 0.0175
const CURL_PER_M := -1.0 / 0.00085
## The fist presses into the handle a little (the skin gives): the hole is aimed this much under the handle.
const GRIP_SQUEEZE := 0.0008
static var _radii: Dictionary = {}


## Radius of the item's handle round the fist's axis at the point the fist closes on (model units): the mesh is cut
## by the plane across the handle at that height and the median distance of the cut outline from the axis (the
## item's +Y through the grip point) is taken. Cached per item and point.
static func handle_radius(id: StringName, at: Vector3) -> float:
	var key := "%s@%.3f,%.3f,%.3f" % [id, at.x, at.y, at.z]
	if _radii.has(key):
		return _radii[key]
	var d := PackedFloat32Array()
	var path := model_path(id)
	if path != "":
		var m := AssetLib.instance(path)
		for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
			var xf := Transform3D()
			var n: Node = mi
			while n != m and n != null:
				xf = (n as Node3D).transform * xf
				n = n.get_parent()
			for sidx in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(sidx)
				var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
				if ix.is_empty():
					ix.resize(vs.size())
					for k in vs.size():
						ix[k] = k
				for t in range(0, ix.size() - 2, 3):
					var tri := [xf * vs[ix[t]], xf * vs[ix[t + 1]], xf * vs[ix[t + 2]]]
					for e in 3:
						var a: Vector3 = tri[e]
						var b: Vector3 = tri[(e + 1) % 3]
						if (a.y - at.y) * (b.y - at.y) < 0.0:
							var q := a.lerp(b, (at.y - a.y) / (b.y - a.y))
							d.append(Vector2(q.x - at.x, q.z - at.z).length())
		m.free()
	var r := 0.0
	if not d.is_empty():
		d.sort()
		r = d[int(d.size() * 0.5)]
	_radii[key] = r
	return r


## Extra curl (degrees, every finger) that closes the fist onto the item's handle where it is held.
static func grip_curl(id: StringName) -> float:
	return grip_curl_at(id, profile(id).hand_point())


## The same at any point of the item (model space): the left hand of a two-handed hold.
static func grip_curl_at(id: StringName, at: Vector3) -> float:
	var p := profile(id)
	var r_model := handle_radius(id, at)
	if r_model <= 0.0:
		return 0.0
	var r_hand := r_model * p.item_scale / HAND_SCALE   # the hand is scaled HAND_SCALE / item_scale inside the model
	return clampf((r_hand - GRIP_SQUEEZE - HAND_HOLE_R) * CURL_PER_M, -25.0, 35.0)


## Forearm length from the grip to the elbow (hand_root units).
const FOREARM := 0.3
## Viewmodel depth squeezed toward the eye: the held item and hand draw over a trunk or wall right in front of
## the player instead of sinking into it (the axe used to vanish into the tree at the blow, head left floating).
const VIEW_Z_CLIP := 0.2


## Where a swing turns the held item round (hand_root space): the elbow, one forearm back from the grip along
## the forearm's direction, so the forearm stays rooted in the corner of the view as the blow comes down.
static func swing_pivot(id: StringName) -> Vector3:
	var grip: Vector3 = HOLD[id][0] if HOLD.has(id) else profile(id).position(false, true)
	return grip + forearm_toward(id).normalized() * FOREARM * VIEW_SCALE * HAND_SCALE


static var _view_mats: Dictionary = {}


## Viewmodel copies of the item's and hand's materials (z clip scale), shared by every build of the same item.
static func _viewmodel_materials(root: Node) -> void:
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if not m is BaseMaterial3D:
				continue
			if not _view_mats.has(m):
				var d := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
				d.use_z_clip_scale = true
				d.z_clip_scale = VIEW_Z_CLIP
				_view_mats[m] = d
			mi.set_surface_override_material(s, _view_mats[m])


## The bow is placed in the camera's space, not by a hold pose, as Far Cry Primal shows it: low in the right half of
## the view, the left fist on the grip near the bottom edge, the stave canted with its upper limb reaching up and
## away to the right, an arrow on the string, and the arrow always pointing at the crosshair (the shot really
## leaves along the view axis). Drawing pulls the arrow back and lifts the bow a little; the pose stays the same.
## Static vars so AutoShot can tune them.
const BOW_VIEW_SCALE := 0.8 * BOW_SCALE_UP
const BOW_HAND_SCALE := 1.2 * BOW_SCALE_UP
static var BOW_GRIP := Vector3(0.1, -0.22, -0.42)      # the grip (model origin) in the view, carried
static var BOW_GRIP_DRAWN := Vector3(0.07, -0.17, -0.46)
static var BOW_CANT := 30.0                             # degrees, the top to the right
const BOW_AIM_DIST := 25.0                              # where along the view axis the arrow points


## Transform of the bow model in the view (camera) space; w = 0 carried … 1 drawn; pull = how far the arrow is drawn
## (0..1), so the arrow at its nock is the one aimed at the crosshair.
static func bow_view_transform(w: float, pull := 0.0) -> Transform3D:
	var e := w * w * (3.0 - 2.0 * w)
	var grip := BOW_GRIP.lerp(BOW_GRIP_DRAWN, e)
	var nock := NOCK + Vector3(0.0, 0.0, Player.BOW_PULL * pull)
	var target := Vector3(0.0, 0.0, -BOW_AIM_DIST)
	var b := Basis.IDENTITY
	for i in 3:  # the arrow's line depends on the basis, the basis on the arrow's direction: settles in a few steps
		var at := grip + b * (nock * BOW_VIEW_SCALE)
		var f := (target - at).normalized()
		var up := (Vector3.UP - f * Vector3.UP.dot(f)).normalized()
		up = up.rotated(f, deg_to_rad(BOW_CANT))
		var z := -f
		b = Basis(up.cross(z), up, z)
	return Transform3D(b.scaled_local(Vector3.ONE * BOW_VIEW_SCALE), grip)


## Yaw about a hand's grip axis (its +Y) that brings its forearm (+Z) closest to `toward`, both in view space;
## `basis` is the hand parent's basis in view space.
static func forearm_yaw_in(basis: Basis, toward: Vector3) -> float:
	# Callers supply an orthonormal basis. Its local XZ projection gives the
	# best yaw directly, with the same five-degree poses as the sampled search.
	var local := basis.transposed() * toward
	return fposmod(snappedf(rad_to_deg(atan2(local.x, local.z)), 5.0), 360.0)


## Puts an arrow on the string of a bow viewmodel built by build(&"bow"), with the right hand pinching it on the
## string; returns the nock (arrow + hand) so the caller can pull it back along +Z while drawing
## (position.z = NOCK.z + pull).
static func nock_arrow(bow_root: Node3D) -> Node3D:
	var model := bow_root.get_node_or_null("Model") as Node3D
	if model == null:
		return null
	var existing := model.get_node_or_null("Nock") as Node3D
	if existing:
		existing.position = NOCK
		existing.show()
		return existing
	var path := AssetLib.item_model_path(&"arrow")
	if path == "":
		return null
	var nock := Node3D.new()
	nock.name = "Nock"
	nock.position = NOCK
	model.add_child(nock)
	var a := AssetLib.instance(path)
	a.rotation_degrees = Vector3(-90, 0, 0)  # arrow model points +Y; on the bow it points forward (-Z)
	nock.add_child(a)
	if ResourceLoader.exists(HAND_PATH):
		# the draw hand: its fist round the string (the string runs up the bow like a handle), forearm straight
		# back toward the eye, a little behind the nock so the fingers hook the string
		var hand := AssetLib.instance(HAND_PATH)
		hand.name = "DrawHand"
		ArmIK.attach(hand, 1.0)
		hand.position = Vector3(0.012, 0.0, 0.035)
		hand.rotation_degrees = Vector3(0, DRAW_HAND_YAW, 0)
		hand.scale = Vector3.ONE * HAND_SCALE * BOW_HAND_SCALE / BOW_VIEW_SCALE
		nock.add_child(hand)
		HumanNPC._tune_skin(hand)
	_no_shadows(nock)
	_viewmodel_materials(nock)
	return nock


const DRAW_HAND_HIDE := 0.33
const DRAW_HAND_YAW := 37.0  # forearm back and out to the right, past the cheek


## Bends a bow viewmodel: 0 = rest, 1 = full draw (limbs flexed, string in a V at NOCK + Player.BOW_PULL).
## The draw hand shows only on the first part of the draw: past it the hand is at the cheek, out of sight.
static func set_bow_draw(bow_root: Node3D, w: float) -> void:
	var hand := bow_root.get_node_or_null("Model/Nock/DrawHand") as Node3D
	if hand:
		hand.visible = w < DRAW_HAND_HIDE
	var limbs: Dictionary = bow_root.get_meta(&"drawn_limbs", {})
	for mi: MeshInstance3D in limbs:
		mi.set_blend_shape_value(limbs[mi], w)


static func _no_shadows(n: Node) -> void:
	for gi: GeometryInstance3D in n.find_children("*", "GeometryInstance3D", true, false):
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
