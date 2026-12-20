extends SceneTree
## godot --headless -s tools/bake_wolf_motion.gd
## Bake once against the actual imported (asymmetric) skeleton. Coordinates below
## are metres in the sagittal plane, forward = -Z, up = Y.
const BASE := "res://assets/models/animals/"
const GAITS := {
	# duration, stance fraction, paw clearance, touch-down phases (HL HR FL FR)
	"walk": [0.48, 0.61, 0.085, [0.0, 0.5, 0.25, 0.75]],
	"trot": [0.38, 0.39, 0.13, [0.0, 0.5, 0.5, 0.0]],
	"run": [0.32, 0.205, 0.19, [0.0, 0.085, 0.53, 0.435]],
}
var sk: Skeleton3D
var anim: AnimationPlayer
var clip: Animation
var time: float
var tracks := {}
var path: String


func _initialize() -> void:
	bake.call_deferred()


func bake() -> void:
	var model := (load(BASE + "SK_Wolf_Textured.glb") as PackedScene).instantiate()
	root.add_child(model)
	sk = model.find_children("*", "Skeleton3D", true, false)[0]
	anim = model.find_children("*", "AnimationPlayer", true, false)[0]
	path = str(anim.get_node(anim.root_node).get_path_to(sk)) + ":"
	var profile := load("res://data/species/wolf.tres") as AnimalSpeciesProfile
	var library := AnimationLibrary.new()
	for gait: String in GAITS:
		var speed := float(profile.walk) if gait == "walk" else (float(profile.run) if gait == "run" else 3.6)
		build(gait, GAITS[gait][0], speed)
		library.add_animation(gait, clip)
	build("death", 1.12, 0.0)
	library.add_animation("death", clip)
	for attack in profile.attacks:
		bite(attack.clip, attack.windup)
		library.add_animation(attack.clip, clip)
	var err := ResourceSaver.save(library, BASE + "AN_Wolf_motion.res", ResourceSaver.FLAG_COMPRESS)
	quit(err)


func point(bone: String) -> Vector2:
	var p := sk.get_bone_global_rest(sk.find_bone(bone)).origin
	return Vector2(-p.z, p.y)


# Apply a model-axis rotation in the bone's rest frame. Only the root translates.
func turn(bone: String, angle: float, axis := Vector3.RIGHT, inward := 0.0) -> void:
	var i := sk.find_bone(bone)
	var rest := sk.get_bone_global_rest(i).basis
	var rotation := Basis(Vector3.BACK, inward) * Basis(axis, angle)
	var local := sk.get_bone_rest(i).basis * rest.inverse() * rotation * rest
	clip.rotation_track_insert_key(tracks[bone], time, local.orthonormalized().get_rotation_quaternion())


func build(gait: String, duration: float, speed: float) -> void:
	clip = Animation.new()
	clip.length = duration
	if speed > 0:
		clip.loop_mode = Animation.LOOP_LINEAR
	tracks.clear()
	for i in sk.get_bone_count():
		var bone := sk.get_bone_name(i)
		var track := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(track, NodePath(path + bone))
		tracks[bone] = track
		clip.rotation_track_insert_key(track, 0.0, sk.get_bone_rest(i).basis.get_rotation_quaternion())
	var root_track := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(root_track, NodePath(path + "hips"))
	var count := ceili(duration * 100)
	for frame in count + 1:
		var t := float(frame) / count
		time = t * duration
		var hips := sk.get_bone_global_rest(sk.find_bone("hips")).origin
		if speed > 0:
			hips.y += stride(gait, t, speed)
		else:
			hips += collapse()
		clip.position_track_insert_key(root_track, time, hips)


func stride(gait: String, t: float, speed: float) -> float:
	var g: Array = GAITS[gait]
	var duty: float = g[1]
	var sweep := speed * clip.length * duty
	var run := gait == "run"
	var w := TAU * t
	var drop := 0.023 + 0.012 * cos(2 * w - 1.0)
	if run:
		drop = 0.042 + 0.034 * cos(w - 0.92)
	var flex := (0.105 if run else 0.024) * sin(w - 0.55)
	turn("spine", flex * 0.55)
	turn("spine2", flex * 0.45)
	turn("chest", -flex * 0.7)
	turn("neck", -flex * 0.55 + 0.025 * sin(2 * w))
	turn("head", flex * 0.25 - 0.018 * sin(2 * w - 0.35))
	turn("jaw", -0.12 - 0.04 * sin(w) if run else 0.08)
	turn("tail", -0.52 + 0.1 * sin(w - 0.3) if run else -0.16 + 0.045 * sin(w))
	var delay := 0.0
	for bone in ["tail2", "tail3", "tail_tip"]:
		turn(bone, 0.075 * sin(w - delay), Vector3.UP)
		delay += 0.55
	for i in 4:
		var front := i >= 2
		var side := ".L" if i % 2 == 0 else ".R"
		var phase := fposmod(t - float(g[3][i]), 1.0)
		var swing := clampf((phase - duty) / (1.0 - duty), 0, 1)
		var lift := sin(PI * swing)
		var travel := sweep * (0.5 - minf(phase / duty, 1.0) + smoothstep(0, 1, swing))
		# Sweep back just after push-off and before landing, matching ground speed.
		var edge := minf(swing, 1.0 - swing)
		var follow := speed * clip.length * (1.0 - duty) * edge * exp(-edge * 13.0)
		travel += -follow if swing < 0.5 else follow
		var top := point(("upperarm" if front else "thigh") + side)
		var parent := 0.0
		if front:
			var reach := travel / sweep * (0.62 if run else 0.43)
			turn("scapula" + side, reach)
			top = pivot(top, "scapula" + side, reach)
			top = pivot(top, "chest", -flex * 0.7)
			top = pivot(top, "spine2", flex * 0.45)
			top = pivot(top, "spine", flex * 0.55)
			parent = flex * 0.3 + reach
		top.y -= drop
		var paw := point(("hoof_f_toe" if front else "hoof_h_toe") + side)
		paw += Vector2(travel if front else travel - 0.115, lift * float(g[2]))
		leg(side, front, top, parent, paw, lift)
	return -drop


func pivot(p: Vector2, bone: String, angle: float) -> Vector2:
	var center := point(bone)
	return center + (p - center).rotated(angle)


# Place wrist/hock first, then solve shoulder-elbow or hip-stifle in opposite
# directions. Straighten the last segment only as far as reach requires.
func leg(side: String, front: bool, top: Vector2, parent: float, paw: Vector2, fold: float, inward := 0.0) -> void:
	var upper := ("upperarm" if front else "thigh") + side
	var lower := ("forearm" if front else "shin") + side
	var ankle := ("hoof_f" if front else "hoof_h") + side
	var toe := ("hoof_f_toe" if front else "hoof_h_toe") + side
	var a := point(lower) - point(upper)
	var b := point(ankle) - point(lower)
	var c := point(toe) - point(ankle)
	var d := paw - top
	var max_span := a.length() + b.length() - 0.001
	var limit := acos(clampf((d.length_squared() + c.length_squared() - max_span ** 2) / (2 * d.length() * c.length()), -1, 1))
	var distal := c.angle() - fold * (1.18 if front else 0.36)
	distal = clampf(distal, d.angle() - limit, d.angle() + limit)
	var wrist := d - Vector2.from_angle(distal) * c.length()
	var span := clampf(wrist.length(), absf(a.length() - b.length()) + 0.001, max_span)
	var bend := acos(clampf((a.length_squared() + span ** 2 - b.length_squared()) / (2 * a.length() * span), -1, 1))
	var first := wrist.angle() + (-bend if front else bend)
	var second := (wrist - Vector2.from_angle(first) * a.length()).angle()
	turn(upper, first - a.angle() - parent, Vector3.RIGHT, inward)
	turn(lower, second - b.angle() - first + a.angle())
	turn(ankle, distal - c.angle() - second + b.angle())
	turn(toe, -0.42 * fold - distal + c.angle())


func collapse() -> Vector3:
	# Forelegs give way first, then the pelvis rolls onto the flank. The head
	# follows the chest and the tail settles last. Hold the final pose.
	var buckle := smoothstep(0.04, 0.46, time)
	var roll := PI * 0.5 * smoothstep(0.21, 0.76, time)
	var pitch := -0.14 * sin(PI * smoothstep(0, 0.65, time))
	var relax := smoothstep(0.54, 0.94, time)
	var drop := 0.25 * buckle - 0.095 * relax
	turn("hips", roll, Vector3.FORWARD)
	turn("spine", pitch)
	turn("neck", -0.24 * buckle + 0.16 * relax)
	turn("neck2", -0.21 * smoothstep(0.54, 0.84, time), Vector3.UP)
	turn("head", -0.14 * buckle)
	turn("jaw", 0.08 - 0.18 * buckle + 0.07 * relax)
	turn("tail", 0.19 * sin(PI * smoothstep(0.18, 1.02, time)))
	for side: String in [".L", ".R"]:
		for front: bool in [true, false]:
			var top := point(("upperarm" if front else "thigh") + side)
			if front:
				top = pivot(top, "spine", pitch)
			top.y -= drop
			var paw := point(("hoof_f_toe" if front else "hoof_h_toe") + side)
			paw.x += (0.19 if front else -0.13) * buckle + (0.09 if side == ".L" else -0.09) * relax
			# The upper pair relaxes across the body instead of hanging in the air.
			var inward := (0.60 if front else 0.53) * relax if side == ".R" else 0.0
			leg(side, front, top, pitch if front else 0.0, paw, buckle * 0.35, inward)
	var height := (0.65 - drop) * cos(roll) + 0.223 * sin(roll)
	return Vector3(-0.22 * sin(roll), height - 0.65, -0.07 * buckle)


func bite(name: String, contact: float) -> void:
	# Preserve the authored lunge. Start closing at the live contact window,
	# clamp, then relax after the tug, independent of the source frame rate.
	clip = anim.get_animation(name).duplicate()
	var jaw := NodePath(path + "jaw")
	clip.remove_track(clip.find_track(jaw, Animation.TYPE_ROTATION_3D))
	tracks["jaw"] = clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(tracks["jaw"], jaw)
	var peak := -0.38 if name == "attack_snap" else -0.49
	for key in [[0, 0.08], [contact * 0.38, -0.06], [contact - 0.055, peak],
			[contact, peak * 0.68], [contact + 0.058, 0.065], [contact + 0.14, 0.025], [clip.length, 0.08]]:
		time = key[0]
		turn("jaw", key[1])
