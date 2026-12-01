extends RefCounted
## The cave lion's own clips, authored as key poses (tools/gen_animal_attacks.gd builds them onto the lion's rig as
## library "x"). These are hand-set key poses and poses laid over the rig's own walk / idle / run cycles: they carry the
## phases each move needs (weight shifted onto the supporting legs, the paw raised and drawn back, the shoulder and
## trunk turned, the strike, the follow-through, the recovery), but they are not motion capture or an animator's work.
## docs/LION_COMBAT.md lists each clip, how it was made and what an animator should replace.
##
## A pose turns parts in the animal's own frame, degrees [pitch, yaw, roll]: pitch + lifts the front of a part (a leg
## swings forward, an ear tips back, the tail droops); yaw + turns it toward the lion's left; roll + tips its top
## toward the lion's right. "lift" (m up), "push" (m forward), "shift" (m to its right) move the whole body.
## Clips: {length, keys: [[t, pose]], start / end (first / last pose; default: the idle's first frame), loop,
## from (a rig clip whose frames the keyed poses are laid over), rate (speed through `from`)}.


## Every lion clip by name (without the "x/" library prefix).
static func all() -> Dictionary:
	var c := {}
	var S := stance()
	var low := crouch()
	# ---------------------------------------------------------------- stance and movement
	c["combat_idle"] = {"length": 4.0, "from": "idle", "loop": true, "start": add(S, {"tail1": [0, 18, 0], "tail2": [0, 22, 0]}), "keys": [
		[1.0, add(S, {"shift": 0.02, "body": [0, 0, 2], "tail1": [0, -14, 0], "tail2": [0, -26, 0], "head": [0, -4, 0]})],
		[2.0, add(S, {"tail1": [0, 16, 0], "tail2": [0, 24, 0], "neck": [-3, 0, 0]})],
		[3.0, add(S, {"shift": -0.02, "body": [0, 0, -2], "tail1": [0, -18, 0], "tail2": [0, -20, 0], "head": [0, 4, 0]})],
	]}
	c["exhausted_idle"] = {"length": 2.4, "from": "idle", "loop": true, "start": tired(0.0), "keys": [
		[0.4, tired(1.0)], [0.8, tired(0.0)], [1.2, tired(1.0)], [1.6, tired(0.0)], [2.0, tired(1.0)]]}
	var walk_s := {"lift": -0.04, "chest": [-3, 0, 0], "neck": [-9, 0, 0], "head": [9, 0, 0], "ear_l": [30, 0, 0],
		"ear_r": [30, 0, 0], "tail0": [6, 0, 0], "hl_thigh": [6, 0, 0], "hl_shin": [-8, 0, 0], "hr_thigh": [6, 0, 0],
		"hr_shin": [-8, 0, 0], "fl_lower": [6, 0, 0], "fr_lower": [6, 0, 0]}
	c["combat_walk"] = {"length": 1.088, "from": "walk", "loop": true, "start": walk_s}
	c["crouch_approach"] = {"length": 1.088, "from": "walk", "loop": true, "start": low}
	# circling: the body goes the way it walks while the back bends round so the chest, neck and head stay on the foe
	# (a cat circling does not step sideways: it crabs, the front of it turned in)
	c["strafe_left"] = {"length": 1.088, "from": "walk", "loop": true, "start": add(walk_s, turned_in(-1.0))}
	c["strafe_right"] = {"length": 1.088, "from": "walk", "loop": true, "start": add(walk_s, turned_in(1.0))}
	c["roar"] = {"length": 1.633, "from": "alert", "start": {"ear_l": [35, 0, 0], "ear_r": [35, 0, 0], "tail0": [-6, 0, 0]}}
	# ---------------------------------------------------------------- paws
	var swipe_r := swipe_right(S)
	c["swipe_right"] = swipe_r
	c["swipe_left"] = mirror_clip(swipe_r)
	c["double_swipe"] = double_swipe(S)
	# ---------------------------------------------------------------- jaws
	var bite_r := bite(S, 1.0)
	c["bite_front"] = bite(S, 0.0)
	c["bite_right"] = bite_r
	c["bite_left"] = mirror_clip(bite_r)
	c["running_attack"] = running_attack()
	# ---------------------------------------------------------------- the leap
	var gathered := pounce_crouch()
	var flight := pounce_flight()
	c["pounce_start"] = {"length": 0.5, "start": S, "end": gathered, "keys": [
		[0.2, add(S, {"lift": -0.05, "body": [-3, 0, 0], "neck": [-4, 0, 0], "ear_l": [10, 0, 0], "ear_r": [10, 0, 0]})]]}
	c["pounce_air"] = {"length": 0.6, "start": flight[0], "end": flight[2], "keys": [[0.28, flight[1]]]}
	c["pounce_land"] = {"length": 0.7, "start": flight[2], "end": S, "keys": [
		[0.12, landing(1.0)], [0.3, landing(0.55)]]}
	c["pounce_miss"] = {"length": 1.1, "start": flight[2], "end": S, "keys": [
		[0.12, landing(1.15)],
		[0.3, add(landing(0.8), {"push": 0.25, "body": [-6, 10, -8], "fl_upper": [-20, 0, 18], "neck": [-10, -14, 0], "head": [6, -10, 0]})],
		[0.52, add(S, {"push": 0.1, "body": [0, 18, 4], "chest": [0, 12, 0], "neck": [4, 20, 0], "head": [2, 16, 0],
			"hl_thigh": [10, 0, 0], "hr_thigh": [-8, 0, 6], "tail0": [-18, -30, 0], "tail1": [0, -20, 0]})],
		[0.78, add(S, {"body": [0, 6, 0], "neck": [-2, 8, 0], "head": [0, 6, 0], "tail0": [-8, 12, 0]})],
	]}
	# ---------------------------------------------------------------- up on the hind legs
	var R := reared()
	c["rear_up"] = {"length": 0.55, "start": S, "end": R, "keys": [
		[0.16, add(S, {"lift": -0.06, "body": [-4, 0, 0], "hl_thigh": [12, 0, 0], "hl_shin": [-14, 0, 0], "hr_thigh": [12, 0, 0],
			"hr_shin": [-14, 0, 0], "tail0": [-10, 0, 0]})],
		[0.36, blend(S, R, 0.8)]]}
	var rsr := rear_swipe_right(R)
	c["rear_swipe_right"] = rsr
	c["rear_swipe_left"] = mirror_clip(rsr)
	c["rear_shove"] = rear_shove(R)
	c["rear_land"] = {"length": 0.6, "start": R, "end": S, "keys": [
		[0.18, blend(R, S, 0.55)],
		[0.28, add(S, {"lift": -0.1, "body": [-5, 0, 0], "fl_upper": [6, 0, 0], "fl_lower": [22, 0, 0], "fl_paw": [-14, 0, 0],
			"fr_upper": [6, 0, 0], "fr_lower": [22, 0, 0], "fr_paw": [-14, 0, 0], "fl_scap": [-6, 0, 0], "fr_scap": [-6, 0, 0],
			"neck": [-6, 0, 0], "tail0": [-14, 0, 0]})],
		[0.42, add(S, {"lift": -0.03})]]}
	# ---------------------------------------------------------------- holds and takedowns
	var hug := grapple_hold_pose(0.0)
	c["grapple_start"] = {"length": 0.55, "start": S, "end": hug, "keys": [
		[0.18, add(S, {"lift": 0.04, "body": [10, 0, 0], "fl_upper": [45, 0, 0], "fr_upper": [45, 0, 0], "fl_lower": [-40, 0, 0],
			"fr_lower": [-40, 0, 0], "jaw": [-28, 0, 0], "neck": [-4, 0, 0], "ear_l": [50, 0, 0], "ear_r": [50, 0, 0]})],
		[0.36, blend(S, hug, 0.85)]]}
	c["grapple_hold"] = {"length": 1.0, "loop": true, "start": hug, "keys": [
		[0.25, grapple_hold_pose(1.0)], [0.5, grapple_hold_pose(0.0)], [0.75, grapple_hold_pose(-1.0)]]}
	c["grapple_release"] = {"length": 0.6, "start": hug, "end": S, "keys": [
		[0.15, add(hug, {"push": -0.12, "jaw": [20, 0, 0], "fl_upper": [-20, 0, 0], "fr_upper": [-20, 0, 0]})],
		[0.32, add(S, {"push": -0.15, "lift": 0.03, "body": [6, 0, 0], "fl_upper": [12, 0, 0], "fr_upper": [12, 0, 0]})]]}
	var pin := pinning(0.0)
	c["takedown"] = {"length": 1.0, "start": hug, "end": pin, "keys": [
		[0.25, add(hug, {"body": [4, -10, 14], "chest": [0, -12, 8], "neck": [-14, -16, 0], "head": [-10, -10, 10],
			"hl_thigh": [-14, 0, 0], "hr_thigh": [-14, 0, 0], "tail0": [-20, 20, 0]})],
		[0.5, add(S, {"lift": -0.08, "body": [-10, -14, 10], "chest": [-8, -10, 6], "neck": [-24, -10, 0], "head": [-18, -8, 8],
			"fl_upper": [10, 0, -10], "fl_lower": [20, 0, 0], "fr_upper": [24, 0, 14], "fr_lower": [-10, 0, 0], "jaw": [-14, 0, 0],
			"tail0": [-10, 10, 0]})],
		[0.75, blend(pin, S, 0.2)]]}
	c["ground_pin"] = {"length": 1.2, "loop": true, "start": pin, "keys": [
		[0.3, pinning(1.0)], [0.6, pinning(0.0)], [0.9, pinning(-1.0)]]}
	# ---------------------------------------------------------------- getting out of the way
	var dodge_r := dodge(S, 1.0)
	c["dodge_right"] = dodge_r
	c["dodge_left"] = mirror_clip(dodge_r)
	c["jump_back"] = {"length": 0.6, "start": S, "end": S, "keys": [
		[0.1, add(S, {"lift": -0.07, "body": [-4, 0, 0], "hl_thigh": [16, 0, 0], "hl_shin": [-18, 0, 0], "hr_thigh": [16, 0, 0],
			"hr_shin": [-18, 0, 0], "ear_l": [55, 0, 0], "ear_r": [55, 0, 0]})],
		[0.24, add(S, {"lift": 0.16, "body": [14, 0, 0], "spine2": [-6, 0, 0], "chest": [-4, 0, 0], "neck": [-18, 0, 0], "head": [-6, 0, 0],
			"fl_upper": [28, 0, 0], "fl_lower": [-46, 0, 0], "fr_upper": [28, 0, 0], "fr_lower": [-46, 0, 0], "jaw": [-24, 0, 0],
			"hl_thigh": [-20, 0, 0], "hl_shin": [18, 0, 0], "hr_thigh": [-20, 0, 0], "hr_shin": [18, 0, 0], "tail0": [-26, 0, 0]})],
		[0.4, add(S, {"lift": -0.06, "body": [2, 0, 0], "hl_thigh": [18, 0, 0], "hl_shin": [-22, 0, 0], "hr_thigh": [18, 0, 0],
			"hr_shin": [-22, 0, 0], "fl_lower": [18, 0, 0], "fr_lower": [18, 0, 0], "jaw": [-12, 0, 0]})]]}
	# ---------------------------------------------------------------- taking blows
	c["hit_front"] = {"length": 0.45, "start": S, "end": S, "keys": [
		[0.07, add(S, {"push": -0.06, "body": [6, 0, 0], "chest": [5, 0, 0], "neck": [22, 0, 0], "head": [16, 0, 0], "jaw": [-14, 0, 0],
			"ear_l": [60, 0, 0], "ear_r": [60, 0, 0], "fl_upper": [-10, 0, 0], "fr_upper": [-10, 0, 0], "tail0": [-12, 0, 0]})],
		[0.2, add(S, {"push": -0.04, "body": [2, 0, 0], "neck": [6, 0, 0], "head": [4, 0, 0]})]]}
	var hit_l := hit_side(S, -1.0)   # struck on its left: the blow drives it to its right
	c["hit_left"] = hit_l
	c["hit_right"] = mirror_clip(hit_l)
	c["heavy_stagger"] = heavy_stagger(S)
	var lying_l := lying(-1.0)
	c["fall_left"] = falling(S, -1.0)
	c["fall_right"] = mirror_clip(c["fall_left"])
	c["get_up"] = getting_up(lying_l, S)
	c["get_up_right"] = mirror_clip(c["get_up"])
	return c


# ---------------------------------------------------------------- poses

## Fighting stance: shoulders and head low, legs a little gathered under it, ears turned back, tail low.
static func stance() -> Dictionary:
	return {"lift": -0.06, "body": [-2, 0, 0], "spine0": [2, 0, 0], "spine2": [2, 0, 0], "chest": [-4, 0, 0],
		"neck": [-5, 0, 0], "head": [6, 0, 0], "jaw": [-4, 0, 0],
		"fl_upper": [-8, 0, 0], "fl_lower": [16, 0, 0], "fl_paw": [-8, 0, 0], "fr_upper": [-8, 0, 0], "fr_lower": [16, 0, 0], "fr_paw": [-8, 0, 0],
		"hl_thigh": [12, 0, 0], "hl_shin": [-18, 0, 0], "hl_foot": [6, 0, 0], "hr_thigh": [12, 0, 0], "hr_shin": [-18, 0, 0], "hr_foot": [6, 0, 0],
		"ear_l": [42, 0, 0], "ear_r": [42, 0, 0], "tail0": [6, 0, 0], "tail1": [-8, 0, 0], "tail2": [-12, 0, 0]}


## The stalk: belly near the ground, shoulder blades standing up above the back, head level and forward.
static func crouch() -> Dictionary:
	return {"lift": -0.15, "body": [-3, 0, 0], "spine2": [3, 0, 0], "chest": [-6, 0, 0], "neck": [-14, 0, 0], "head": [16, 0, 0],
		"fl_scap": [8, 0, 0], "fr_scap": [8, 0, 0],
		"fl_upper": [-18, 0, 0], "fl_lower": [34, 0, 0], "fl_paw": [-16, 0, 0], "fr_upper": [-18, 0, 0], "fr_lower": [34, 0, 0], "fr_paw": [-16, 0, 0],
		"hl_thigh": [24, 0, 0], "hl_shin": [-34, 0, 0], "hl_foot": [10, 0, 0], "hr_thigh": [24, 0, 0], "hr_shin": [-34, 0, 0], "hr_foot": [10, 0, 0],
		"ear_l": [30, 0, 0], "ear_r": [30, 0, 0], "tail0": [16, 0, 0], "tail1": [-6, 0, 0], "tail2": [-14, 0, 0]}


## Winded, `heave` 0..1 through a breath: head hanging, jaw open, flanks heaving.
static func tired(heave: float) -> Dictionary:
	return {"lift": -0.04 - 0.01 * heave, "neck": [-22, 0, 0], "head": [-4 + 4 * heave, 0, 0], "jaw": [-20 - 8 * heave, 0, 0],
		"chest": [-3 + 3 * heave, 0, 0], "spine2": [1.5 * heave, 0, 0], "fl_scap": [2 * heave, 0, 0], "fr_scap": [2 * heave, 0, 0],
		"ear_l": [20, 0, -10], "ear_r": [20, 0, 10], "tail0": [18, 0, 0], "tail1": [8, 0, 0]}


## The back bent round so the front faces in toward the foe on `side` (+1 its right, -1 its left).
static func turned_in(side: float) -> Dictionary:
	var y := -side
	return {"spine0": [0, 6 * y, 0], "spine2": [0, 10 * y, 0], "spine3": [0, 10 * y, 0], "chest": [0, 12 * y, 0],
		"neck": [0, 16 * y, 0], "head": [0, 12 * y, 0], "tail0": [0, -10 * y, 0], "tail1": [0, -8 * y, 0]}


## Gathered for the leap: belly down, hind feet drawn under it, haunches set, tail tip twitching.
static func pounce_crouch() -> Dictionary:
	return {"lift": -0.18, "body": [-6, 0, 0], "spine0": [-4, 0, 0], "spine2": [6, 0, 0], "chest": [-6, 0, 0],
		"neck": [-10, 0, 0], "head": [14, 0, 0], "fl_scap": [10, 0, 0], "fr_scap": [10, 0, 0],
		"fl_upper": [-18, 0, 0], "fl_lower": [36, 0, 0], "fl_paw": [-18, 0, 0], "fr_upper": [-18, 0, 0], "fr_lower": [36, 0, 0], "fr_paw": [-18, 0, 0],
		"hl_thigh": [38, 0, 0], "hl_shin": [-48, 0, 0], "hl_foot": [14, 0, 0], "hr_thigh": [38, 0, 0], "hr_shin": [-48, 0, 0], "hr_foot": [14, 0, 0],
		"ear_l": [48, 0, 0], "ear_r": [48, 0, 0], "tail0": [10, 0, 0], "tail1": [-10, 0, 0], "tail2": [-20, 0, 0]}


## In the air: [just off the ground — hind legs still driving back, spine stretched; mid-flight — forelegs reaching,
## claws out, jaws open; coming down — forelegs reaching down to take the weight].
static func pounce_flight() -> Array:
	var push_off := {"lift": 0.12, "body": [14, 0, 0], "spine0": [-4, 0, 0], "spine2": [-4, 0, 0], "chest": [-4, 0, 0],
		"neck": [-14, 0, 0], "head": [-6, 0, 0], "jaw": [-20, 0, 0], "fl_scap": [10, 0, 0], "fr_scap": [10, 0, 0],
		"fl_upper": [60, 0, 0], "fl_lower": [-30, 0, 0], "fr_upper": [60, 0, 0], "fr_lower": [-30, 0, 0],
		"hl_thigh": [-50, 0, 0], "hl_shin": [24, 0, 0], "hl_foot": [-20, 0, 0], "hr_thigh": [-50, 0, 0], "hr_shin": [24, 0, 0], "hr_foot": [-20, 0, 0],
		"ear_l": [55, 0, 0], "ear_r": [55, 0, 0], "tail0": [-20, 0, 0], "tail1": [6, 0, 0]}
	var reach := {"lift": 0.08, "body": [4, 0, 0], "spine2": [-3, 0, 0], "neck": [-10, 0, 0], "head": [-10, 0, 0], "jaw": [-36, 0, 0],
		"fl_scap": [14, 0, 0], "fr_scap": [14, 0, 0],
		"fl_upper": [78, 0, -8], "fl_lower": [-24, 0, 0], "fl_paw": [-20, 0, 0], "fl_toes": [24, 0, 0],
		"fr_upper": [78, 0, 8], "fr_lower": [-24, 0, 0], "fr_paw": [-20, 0, 0], "fr_toes": [24, 0, 0],
		"hl_thigh": [-36, 0, 0], "hl_shin": [10, 0, 0], "hr_thigh": [-36, 0, 0], "hr_shin": [10, 0, 0],
		"ear_l": [55, 0, 0], "ear_r": [55, 0, 0], "tail0": [-14, 0, 0], "tail1": [10, 0, 0]}
	var down := {"lift": 0.02, "body": [-8, 0, 0], "spine2": [4, 0, 0], "neck": [-8, 0, 0], "head": [-2, 0, 0], "jaw": [-30, 0, 0],
		"fl_scap": [6, 0, 0], "fr_scap": [6, 0, 0],
		"fl_upper": [48, 0, -6], "fl_lower": [-12, 0, 0], "fl_paw": [-8, 0, 0], "fl_toes": [20, 0, 0],
		"fr_upper": [48, 0, 6], "fr_lower": [-12, 0, 0], "fr_paw": [-8, 0, 0], "fr_toes": [20, 0, 0],
		"hl_thigh": [10, 0, 0], "hl_shin": [-14, 0, 0], "hr_thigh": [10, 0, 0], "hr_shin": [-14, 0, 0],
		"ear_l": [50, 0, 0], "ear_r": [50, 0, 0], "tail0": [-26, 0, 0], "tail1": [8, 0, 0]}
	return [push_off, reach, down]


## Coming down onto the forelegs: `k` how deep the shoulders sink taking the weight (1 the full landing).
static func landing(k: float) -> Dictionary:
	return {"lift": -0.14 * k, "body": [-9 * k, 0, 0], "spine2": [8 * k, 0, 0], "chest": [-6 * k, 0, 0], "neck": [-10 * k, 0, 0],
		"head": [8 * k, 0, 0], "jaw": [-14 * k, 0, 0], "fl_scap": [14 * k, 0, 0], "fr_scap": [14 * k, 0, 0],
		"fl_upper": [-10 * k, 0, 0], "fl_lower": [38 * k, 0, 0], "fl_paw": [-26 * k, 0, 0],
		"fr_upper": [-10 * k, 0, 0], "fr_lower": [38 * k, 0, 0], "fr_paw": [-26 * k, 0, 0],
		"hl_thigh": [26 * k, 0, 0], "hl_shin": [-30 * k, 0, 0], "hr_thigh": [26 * k, 0, 0], "hr_shin": [-30 * k, 0, 0],
		"ear_l": [45, 0, 0], "ear_r": [45, 0, 0], "tail0": [-24 * k, 0, 0], "tail1": [10 * k, 0, 0]}


## Up on its hind legs: the back near upright over the hips, hind legs braced, forepaws up and ready, the head
## brought down level onto the foe, the tail down along the ground as the third leg of its balance.
static func reared() -> Dictionary:
	return {"lift": 0.0, "rear": 52.0, "spine0": [6, 0, 0], "spine2": [4, 0, 0], "chest": [2, 0, 0],
		"neck": [-30, 0, 0], "head": [-26, 0, 0], "jaw": [-16, 0, 0], "fl_scap": [12, 0, 0], "fr_scap": [12, 0, 0],
		"fl_upper": [30, 0, -10], "fl_lower": [-56, 0, 0], "fl_paw": [-24, 0, 0], "fl_toes": [16, 0, 0],
		"fr_upper": [30, 0, 10], "fr_lower": [-56, 0, 0], "fr_paw": [-24, 0, 0], "fr_toes": [16, 0, 0],
		"hl_thigh": [-54, 0, 0], "hl_shin": [8, 0, 0], "hl_foot": [-8, 0, 0], "hr_thigh": [-54, 0, 0], "hr_shin": [8, 0, 0], "hr_foot": [-8, 0, 0],
		"ear_l": [55, 0, 0], "ear_r": [55, 0, 0], "tail0": [-48, 0, 0], "tail1": [14, 0, 0], "tail2": [10, 0, 0]}


## Jaws on the neck, both forelegs wrapped over its foe's shoulders, hind legs braced; `shake` -1..1 the worry.
static func grapple_hold_pose(shake: float) -> Dictionary:
	return {"lift": 0.06, "push": 0.1, "body": [14, 4 * shake, 2 * shake], "spine2": [-4, 0, 0], "chest": [0, 6 * shake, 0],
		"neck": [-14, 10 * shake, 0], "head": [-16, 8 * shake, 6 * shake], "jaw": [-12, 0, 0], "fl_scap": [10, 0, 0], "fr_scap": [10, 0, 0],
		"fl_upper": [62, -14, -8], "fl_lower": [-48, 0, 0], "fl_paw": [-30, 0, 0], "fl_toes": [20, 0, 0],
		"fr_upper": [62, 14, 8], "fr_lower": [-48, 0, 0], "fr_paw": [-30, 0, 0], "fr_toes": [20, 0, 0],
		"hl_thigh": [-18, 0, 0], "hl_shin": [8, 0, 0], "hr_thigh": [-18, 0, 0], "hr_shin": [8, 0, 0],
		"ear_l": [55, 0, 0], "ear_r": [55, 0, 0], "tail0": [-14, 20 * shake, 0], "tail1": [6, 24 * shake, 0]}


## Over the animal it bore down: low, the forelegs pressing it to the ground, jaws clamped on the throat below;
## `squeeze` -1..1 the grinding of the hold.
static func pinning(squeeze: float) -> Dictionary:
	return {"lift": -0.12, "body": [-12, 0, 2 * squeeze], "spine2": [8, 0, 0], "chest": [-10, 0, 0],
		"neck": [-28, 6 * squeeze, 0], "head": [-20, 4 * squeeze, 4 * squeeze], "jaw": [-10 - 3 * absf(squeeze), 0, 0],
		"fl_scap": [14, 0, 0], "fr_scap": [14, 0, 0],
		"fl_upper": [26, -6, -12], "fl_lower": [10, 0, 0], "fl_paw": [-30, 0, 0], "fl_toes": [18, 0, 0],
		"fr_upper": [26, 6, 12], "fr_lower": [10, 0, 0], "fr_paw": [-30, 0, 0], "fr_toes": [18, 0, 0],
		"hl_thigh": [24, 0, 0], "hl_shin": [-30, 0, 0], "hr_thigh": [24, 0, 0], "hr_shin": [-30, 0, 0],
		"ear_l": [58, 0, 0], "ear_r": [58, 0, 0], "tail0": [4, 18 * squeeze, 0], "tail1": [-6, 26 * squeeze, 0]}


## Lying on its side (`side` -1 its left, +1 its right), legs loose.
static func lying(side: float) -> Dictionary:
	return {"lift": -0.32, "body": [0, 0, 84 * side], "spine2": [0, 6 * side, 0], "neck": [-6, 0, 10 * side], "head": [0, 0, 8 * side],
		"jaw": [-10, 0, 0], "fl_upper": [14, 0, 8 * side], "fl_lower": [-18, 0, 0], "fr_upper": [24, 0, 4 * side], "fr_lower": [-26, 0, 0],
		"hl_thigh": [16, 0, 6 * side], "hl_shin": [-10, 0, 0], "hr_thigh": [26, 0, 4 * side], "hr_shin": [-20, 0, 0],
		"ear_l": [50, 0, 0], "ear_r": [50, 0, 0], "tail0": [0, 0, 0], "tail1": [0, 14, 0]}


# ---------------------------------------------------------------- clips

## The right forepaw raked across: (1) the weight goes onto the left foreleg and the hind legs, (2) the right foreleg
## lifts, shoulder blade riding up, (3) drawn back and out, the chest turned away to load it, (4) shoulder and trunk
## turn into it, (5) the paw driven across the front, claws spread — the blow lands at 0.5 s — (6) follow-through,
## (7) the paw drawn back to the chest, (8) back square on all four.
static func swipe_right(S: Dictionary) -> Dictionary:
	return {"length": 0.95, "start": S, "end": S, "keys": [
		[0.12, add(S, {"shift": -0.05, "body": [3, 3, -4], "fl_upper": [-4, 0, 6], "fl_lower": [6, 0, 0], "hl_thigh": [4, 0, 0],
			"hr_thigh": [4, 0, 0], "fr_upper": [12, 0, 0], "fr_lower": [-10, 0, 0], "head": [0, -6, 0], "tail0": [0, 10, 0]})],
		[0.24, add(S, {"shift": -0.06, "lift": 0.02, "body": [6, 4, -5], "fr_scap": [12, 0, 0], "fr_upper": [66, -10, -18],
			"fr_lower": [-70, 0, 0], "fr_paw": [-30, 0, 0], "chest": [2, -6, 0], "neck": [2, -6, 0], "head": [-4, -10, 0],
			"jaw": [-14, 0, 0], "fl_upper": [-6, 0, 8], "tail0": [0, 16, 0], "tail1": [0, 10, 0]})],
		[0.38, add(S, {"shift": -0.05, "lift": 0.04, "body": [8, -2, -5], "spine2": [0, -6, 0], "chest": [4, -14, 0],
			"fr_scap": [16, 0, 0], "fr_upper": [80, -26, -24], "fr_lower": [-86, 0, 0], "fr_paw": [-34, 0, 0], "fr_toes": [10, 0, 0],
			"neck": [2, 2, 0], "head": [-6, -8, 0], "jaw": [-20, 0, 0], "fl_upper": [-6, 0, 8], "tail0": [0, 20, 0], "tail1": [0, 14, 0]})],
		[0.46, add(S, {"shift": -0.02, "lift": 0.03, "body": [6, 4, -2], "spine2": [0, 4, 0], "chest": [2, 8, 0],
			"fr_scap": [10, 0, 0], "fr_upper": [56, 8, -6], "fr_lower": [-40, 0, 0], "fr_paw": [-10, 0, 0], "fr_toes": [26, 0, 0],
			"neck": [-2, 8, 0], "head": [-8, 6, 0], "jaw": [-28, 0, 0], "tail0": [0, 4, 0]})],
		[0.5, add(S, {"lift": 0.02, "body": [4, 7, 1], "spine2": [0, 6, 0], "chest": [0, 12, 0], "fr_scap": [6, 0, 0],
			"fr_upper": [42, 22, 4], "fr_lower": [-12, 0, 0], "fr_paw": [6, 0, 0], "fr_toes": [28, 0, 0],
			"neck": [-6, 10, 0], "head": [-8, 6, 0], "jaw": [-24, 0, 0], "tail0": [0, -6, 0]})],
		[0.6, add(S, {"body": [1, 9, 3], "spine2": [0, 7, 0], "chest": [-2, 14, 0], "fr_upper": [16, 32, 10], "fr_lower": [4, 0, 0],
			"fr_paw": [10, 0, 0], "fr_toes": [14, 0, 0], "neck": [-6, 8, 0], "head": [-6, 4, 0], "jaw": [-12, 0, 0], "tail0": [0, -16, 0], "tail1": [0, -10, 0]})],
		[0.75, add(S, {"body": [0, 4, 1], "chest": [0, 6, 0], "fr_upper": [24, 14, 2], "fr_lower": [-42, 0, 0], "fr_paw": [-22, 0, 0],
			"neck": [-2, 3, 0], "jaw": [-6, 0, 0], "tail0": [0, -8, 0]})],
	]}


## Left paw then right: the left rakes across (lands 0.42 s), its momentum turns the trunk, the right comes through on
## the swing back (lands 0.78 s).
static func double_swipe(S: Dictionary) -> Dictionary:
	var r := swipe_right(S)
	var l := mirror_clip(r)
	var keys: Array = []
	for k: Array in l.keys:   # the left one, quicker, without its rebalance
		if float(k[0]) <= 0.6:
			keys.append([float(k[0]) * 0.84, k[1]])
	keys.append([0.6, add(S, {"lift": 0.03, "body": [6, 0, 0], "chest": [2, -4, 0], "fr_scap": [14, 0, 0], "fr_upper": [76, -24, -22],
		"fr_lower": [-82, 0, 0], "fr_paw": [-30, 0, 0], "fl_upper": [10, -30, -10], "fl_lower": [-20, 0, 0], "jaw": [-20, 0, 0]})])
	keys.append([0.7, add(S, {"lift": 0.03, "body": [5, 4, -1], "chest": [2, 8, 0], "fr_upper": [56, 8, -6], "fr_lower": [-40, 0, 0],
		"fr_paw": [-10, 0, 0], "fr_toes": [26, 0, 0], "fl_upper": [-4, 0, 0], "jaw": [-26, 0, 0], "neck": [-2, 8, 0]})])
	keys.append([0.78, add(S, {"lift": 0.02, "body": [4, 7, 1], "chest": [0, 12, 0], "fr_upper": [42, 22, 4], "fr_lower": [-12, 0, 0],
		"fr_paw": [6, 0, 0], "fr_toes": [28, 0, 0], "neck": [-6, 10, 0], "head": [-8, 6, 0], "jaw": [-24, 0, 0]})])
	keys.append([0.92, add(S, {"body": [1, 8, 3], "chest": [-2, 12, 0], "fr_upper": [16, 32, 10], "fr_lower": [4, 0, 0], "neck": [-6, 8, 0]})])
	keys.append([1.1, add(S, {"body": [0, 3, 0], "fr_upper": [20, 12, 2], "fr_lower": [-36, 0, 0], "fr_paw": [-20, 0, 0]})])
	return {"length": 1.35, "start": S, "end": S, "keys": keys}


## A bite: the haunches drive the body forward, the neck reaches, jaws gape then close (at 0.42 s), the head jerks
## back with what it took. `side` +1 to its right, -1 left, 0 straight ahead.
static func bite(S: Dictionary, side: float) -> Dictionary:
	var y := -side   # yaw toward the foe's side
	return {"length": 0.85, "start": S, "end": S, "keys": [
		[0.14, add(S, {"lift": -0.04, "push": -0.05, "body": [-3, 4 * y, 0], "chest": [-2, 6 * y, 0], "neck": [-6, 10 * y, 0],
			"head": [10, 8 * y, 0], "jaw": [-8, 0, 0], "hl_thigh": [10, 0, 0], "hr_thigh": [10, 0, 0], "hl_shin": [-10, 0, 0],
			"hr_shin": [-10, 0, 0], "ear_l": [56, 0, 0], "ear_r": [56, 0, 0], "tail0": [0, -10 * y, 0]})],
		[0.32, add(S, {"push": 0.18, "lift": 0.02, "body": [0, 10 * y, -3 * side], "spine2": [-3, 6 * y, 0], "chest": [-4, 10 * y, 0],
			"neck": [-2, 22 * y, 0], "head": [-14, 14 * y, 0], "jaw": [-42, 0, 0], "fl_upper": [6, 0, 0], "fr_upper": [6, 0, 0],
			"hl_thigh": [-10, 0, 0], "hr_thigh": [-10, 0, 0], "ear_l": [60, 0, 0], "ear_r": [60, 0, 0], "tail0": [-6, 12 * y, 0]})],
		[0.42, add(S, {"push": 0.24, "body": [-2, 12 * y, -3 * side], "spine2": [-2, 7 * y, 0], "chest": [-4, 12 * y, 0],
			"neck": [-6, 24 * y, 0], "head": [-10, 16 * y, 0], "jaw": [-6, 0, 0], "fl_upper": [8, 0, 0], "fr_upper": [8, 0, 0],
			"hl_thigh": [-12, 0, 0], "hr_thigh": [-12, 0, 0], "tail0": [-4, 14 * y, 0]})],
		[0.56, add(S, {"push": 0.1, "body": [2, 8 * y, 0], "chest": [0, 8 * y, 0], "neck": [8, 14 * y, 0], "head": [2, 10 * y, -6 * side],
			"jaw": [-4, 0, 0], "tail0": [0, 6 * y, 0]})],
	]}


## Out of a run: the forelegs reach out together, the body thrown long, jaws open on the foe as the paws come down
## (lands 0.3 s); the hind legs carry through under it.
static func running_attack() -> Dictionary:
	return {"length": 0.75, "keys": [
		[0.1, {"lift": 0.05, "body": [8, 0, 0], "spine2": [-4, 0, 0], "neck": [-10, 0, 0], "head": [-6, 0, 0], "jaw": [-28, 0, 0],
			"fl_upper": [56, 0, -6], "fl_lower": [-26, 0, 0], "fr_upper": [56, 0, 6], "fr_lower": [-26, 0, 0],
			"hl_thigh": [-34, 0, 0], "hl_shin": [18, 0, 0], "hr_thigh": [-34, 0, 0], "hr_shin": [18, 0, 0],
			"ear_l": [55, 0, 0], "ear_r": [55, 0, 0], "tail0": [-18, 0, 0]}],
		[0.3, {"push": 0.3, "lift": 0.02, "body": [2, 0, 0], "neck": [-14, 0, 0], "head": [-12, 0, 0], "jaw": [-40, 0, 0],
			"fl_scap": [12, 0, 0], "fr_scap": [12, 0, 0], "fl_upper": [64, 0, -8], "fl_lower": [-18, 0, 0], "fl_paw": [-18, 0, 0], "fl_toes": [24, 0, 0],
			"fr_upper": [64, 0, 8], "fr_lower": [-18, 0, 0], "fr_paw": [-18, 0, 0], "fr_toes": [24, 0, 0],
			"hl_thigh": [10, 0, 0], "hl_shin": [-14, 0, 0], "hr_thigh": [10, 0, 0], "hr_shin": [-14, 0, 0],
			"ear_l": [58, 0, 0], "ear_r": [58, 0, 0], "tail0": [-22, 0, 0]}],
		[0.45, {"push": 0.2, "lift": -0.08, "body": [-8, 0, 0], "neck": [-10, 0, 0], "head": [2, 0, 0], "jaw": [-8, 0, 0],
			"fl_upper": [6, 0, 0], "fl_lower": [28, 0, 0], "fl_paw": [-20, 0, 0], "fr_upper": [6, 0, 0], "fr_lower": [28, 0, 0], "fr_paw": [-20, 0, 0],
			"hl_thigh": [24, 0, 0], "hl_shin": [-26, 0, 0], "hr_thigh": [24, 0, 0], "hr_shin": [-26, 0, 0], "tail0": [-16, 0, 0]}],
	]}


## Reared, the right paw cocked high behind the head and brought down across (lands 0.38 s).
static func rear_swipe_right(R: Dictionary) -> Dictionary:
	return {"length": 0.75, "start": R, "end": R, "keys": [
		[0.16, add(R, {"body": [4, -6, -6], "chest": [2, -10, 0], "fr_scap": [14, 0, 0], "fr_upper": [40, -20, -20], "fr_lower": [-30, 0, 0],
			"fr_paw": [-14, 0, 0], "fl_upper": [-10, 0, 6], "neck": [0, -6, 0], "head": [0, -8, 0], "jaw": [-10, 0, 0], "tail0": [0, 14, 0]})],
		[0.3, add(R, {"body": [-2, 6, 2], "chest": [-2, 10, 0], "fr_upper": [10, 24, 4], "fr_lower": [-6, 0, 0], "fr_paw": [6, 0, 0],
			"fr_toes": [26, 0, 0], "neck": [-4, 10, 0], "head": [-4, 8, 0], "jaw": [-26, 0, 0], "tail0": [0, -6, 0]})],
		[0.38, add(R, {"body": [-5, 10, 4], "chest": [-4, 14, 0], "fr_upper": [-24, 40, 14], "fr_lower": [6, 0, 0], "fr_paw": [10, 0, 0],
			"fr_toes": [22, 0, 0], "neck": [-6, 12, 0], "head": [-6, 8, 0], "jaw": [-22, 0, 0], "tail0": [0, -12, 0]})],
		[0.52, add(R, {"body": [-2, 6, 2], "chest": [-2, 8, 0], "fr_upper": [-10, 24, 8], "fr_lower": [-20, 0, 0], "neck": [-2, 6, 0], "tail0": [0, -6, 0]})],
	]}


## Reared, both forepaws driven straight out into its foe's chest (lands 0.3 s): a shove off its feet.
static func rear_shove(R: Dictionary) -> Dictionary:
	return {"length": 0.7, "start": R, "end": R, "keys": [
		[0.14, add(R, {"body": [6, 0, 0], "lift": 0.02, "fl_upper": [6, 0, 0], "fl_lower": [-70, 0, 0], "fr_upper": [6, 0, 0], "fr_lower": [-70, 0, 0],
			"fl_scap": [-8, 0, 0], "fr_scap": [-8, 0, 0], "neck": [4, 0, 0], "jaw": [-6, 0, 0]})],
		[0.3, add(R, {"body": [-12, 0, 0], "push": 0.22, "fl_scap": [16, 0, 0], "fr_scap": [16, 0, 0], "fl_upper": [44, 0, 4], "fl_lower": [-8, 0, 0],
			"fl_paw": [-10, 0, 0], "fl_toes": [20, 0, 0], "fr_upper": [44, 0, -4], "fr_lower": [-8, 0, 0], "fr_paw": [-10, 0, 0], "fr_toes": [20, 0, 0],
			"neck": [-6, 0, 0], "jaw": [-30, 0, 0], "hl_thigh": [-10, 0, 0], "hr_thigh": [-10, 0, 0], "tail0": [-6, 0, 0]})],
		[0.46, add(R, {"body": [-6, 0, 0], "push": 0.1, "fl_upper": [20, 0, 0], "fl_lower": [-30, 0, 0], "fr_upper": [20, 0, 0], "fr_lower": [-30, 0, 0],
			"jaw": [-12, 0, 0]})],
	]}


## A spring aside (`side` +1 to its right): it drops, the legs on the far side drive, the body leaves the ground
## turning away and comes down on the near legs.
static func dodge(S: Dictionary, side: float) -> Dictionary:
	var r := side
	return {"length": 0.55, "start": S, "end": S, "keys": [
		[0.08, add(S, {"lift": -0.07, "body": [0, 0, -6 * r], "fl_upper": [0, 0, 10 * r], "hl_thigh": [10, 0, 8 * r],
			"ear_l": [58, 0, 0], "ear_r": [58, 0, 0]})],
		[0.22, add(S, {"lift": 0.1, "shift": 0.06 * r, "body": [4, -14 * r, 12 * r], "spine2": [0, 8 * r, 0], "chest": [0, 10 * r, 0],
			"neck": [-4, 18 * r, 0], "head": [0, 14 * r, 0], "fl_upper": [12, 0, -14 * r], "fr_upper": [12, 0, -14 * r],
			"hl_thigh": [-14, 0, -12 * r], "hr_thigh": [-14, 0, -12 * r], "tail0": [-20, 30 * r, 0], "tail1": [0, 20 * r, 0]})],
		[0.36, add(S, {"lift": -0.06, "shift": 0.04 * r, "body": [-4, -8 * r, 6 * r], "chest": [0, 8 * r, 0], "neck": [-6, 14 * r, 0],
			"head": [0, 10 * r, 0], "fl_lower": [18, 0, 0], "fr_lower": [18, 0, 0], "tail0": [-10, 18 * r, 0]})],
	]}


## Struck on its `side` (-1 left, +1 right): the head snaps away, the neck twists, the shoulder on that side drops
## and the body is pushed over onto the far legs, which catch it.
static func hit_side(S: Dictionary, side: float) -> Dictionary:
	var away := -side   # +1: driven to its right
	return {"length": 0.5, "start": S, "end": S, "keys": [
		[0.07, add(S, {"shift": 0.05 * away, "body": [2, -6 * away, 9 * away], "chest": [0, -10 * away, 6 * away],
			"neck": [6, -20 * away, 0], "head": [10, -14 * away, -12 * away], "jaw": [-18, 0, 0],
			"ear_l": [62, 0, 0], "ear_r": [62, 0, 0], ("fl_upper" if side < 0 else "fr_upper"): [-8, 0, 10 * away],
			("fl_lower" if side < 0 else "fr_lower"): [18, 0, 0], "tail0": [-10, 20 * away, 0]})],
		[0.2, add(S, {"shift": 0.06 * away, "body": [0, -3 * away, 4 * away], "neck": [2, -8 * away, 0], "head": [2, -6 * away, -4 * away],
			("hl_thigh" if side > 0 else "hr_thigh"): [-4, 0, -6 * away], "tail0": [0, 8 * away, 0]})],
	]}


## A blow that nearly bowls it over: knocked back and round, a foreleg buckles, it staggers two steps and squares up.
static func heavy_stagger(S: Dictionary) -> Dictionary:
	return {"length": 0.95, "start": S, "end": S, "keys": [
		[0.08, add(S, {"push": -0.1, "lift": 0.02, "body": [10, 10, 10], "chest": [6, 8, 6], "neck": [20, 18, 0], "head": [14, 12, -10],
			"jaw": [-22, 0, 0], "fl_upper": [-14, 0, 12], "fr_upper": [18, 0, -6], "ear_l": [64, 0, 0], "ear_r": [64, 0, 0], "tail0": [-24, 26, 0]})],
		[0.26, add(S, {"push": -0.18, "lift": -0.09, "body": [-6, 16, 14], "chest": [-4, 10, 8], "neck": [-4, 16, 6], "head": [4, 8, 0],
			"fl_upper": [-20, 0, 18], "fl_lower": [40, 0, 0], "fl_paw": [-30, 0, 0], "hl_thigh": [-16, 0, 10], "hr_thigh": [20, 0, -4],
			"tail0": [-16, 30, 0]})],
		[0.46, add(S, {"push": -0.12, "lift": -0.02, "body": [2, 8, 4], "chest": [0, 4, 2], "neck": [-8, 6, 0], "fl_upper": [10, 0, 6],
			"fr_upper": [-12, 0, -4], "hl_thigh": [16, 0, 0], "hr_thigh": [-8, 0, 0], "tail0": [-8, 14, 0]})],
		[0.66, add(S, {"push": -0.04, "body": [0, 2, 0], "neck": [-4, 2, 0], "fr_upper": [8, 0, 0], "hl_thigh": [-6, 0, 0]})],
	]}


## Bowled over onto its `side` (-1 left): the legs on that side go from under it, the shoulder hits, then the hips,
## and it lies (the clip ends lying: get_up follows).
static func falling(S: Dictionary, side: float) -> Dictionary:
	var L := lying(side)
	return {"length": 0.8, "start": S, "end": L, "keys": [
		[0.12, add(S, {"lift": -0.04, "body": [6, -8 * side, 22 * side], "chest": [0, -6 * side, 10 * side], "neck": [10, -12 * side, 0],
			"head": [8, -10 * side, 0], "jaw": [-24, 0, 0], ("fl_upper" if side < 0 else "fr_upper"): [-10, 0, 20 * -side],
			("hl_thigh" if side < 0 else "hr_thigh"): [-6, 0, 14 * -side], "tail0": [-20, 0, 0], "ear_l": [64, 0, 0], "ear_r": [64, 0, 0]})],
		[0.36, blend(S, L, 0.72)],
		[0.5, add(L, {"lift": 0.04, "neck": [8, 0, 0], "head": [6, 0, 0]})],
		[0.64, add(L, {"lift": -0.01})],
	]}


## Up from lying on its left side: forelegs first, rolled onto the chest, then the haunches, a shake, square again.
static func getting_up(L: Dictionary, S: Dictionary) -> Dictionary:
	return {"length": 1.1, "start": L, "end": S, "keys": [
		[0.22, add(L, {"neck": [16, 0, -10], "head": [10, 0, -6], "fl_upper": [20, 0, -10], "fr_upper": [30, 0, 0], "fr_lower": [-30, 0, 0]})],
		[0.48, add(S, {"lift": -0.2, "body": [6, 0, -30], "chest": [0, 0, 12], "fl_upper": [-6, 0, 14], "fl_lower": [30, 0, 0],
			"fr_upper": [-4, 0, -6], "fr_lower": [24, 0, 0], "hl_thigh": [30, 0, -16], "hl_shin": [-40, 0, 0], "hr_thigh": [34, 0, 8],
			"hr_shin": [-44, 0, 0], "neck": [4, 0, 0]})],
		[0.72, add(S, {"lift": -0.08, "body": [8, 0, -8], "hl_thigh": [16, 0, -4], "hl_shin": [-22, 0, 0], "hr_thigh": [18, 0, 0],
			"hr_shin": [-24, 0, 0], "neck": [-4, 0, 0]})],
		[0.88, add(S, {"body": [0, 0, 6], "chest": [0, 0, 8], "neck": [0, 0, -10], "head": [0, 0, -14]})],
	]}


# ---------------------------------------------------------------- helpers

## `a` + `b`: parts in both are added component-wise, the body moves summed.
static func add(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := a.duplicate(true)
	for k: String in b:
		if not out.has(k):
			out[k] = b[k]
		elif b[k] is Array:
			out[k] = [float(out[k][0]) + float(b[k][0]), float(out[k][1]) + float(b[k][1]), float(out[k][2]) + float(b[k][2])]
		else:
			out[k] = float(out[k]) + float(b[k])
	return out


## Between poses `a` and `b` by `w` 0..1.
static func blend(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var out := {}
	for k: String in a.keys() + b.keys():
		if out.has(k):
			continue
		var arr := (a.get(k, b.get(k)) is Array)
		var va: Variant = a.get(k, [0, 0, 0] if arr else 0.0)
		var vb: Variant = b.get(k, [0, 0, 0] if arr else 0.0)
		if arr:
			out[k] = [lerpf(float(va[0]), float(vb[0]), w), lerpf(float(va[1]), float(vb[1]), w), lerpf(float(va[2]), float(vb[2]), w)]
		else:
			out[k] = lerpf(float(va), float(vb), w)
	return out


## Left for right: the paired parts swapped, turns to the side and sideways moves reversed.
static func mirror(p: Dictionary) -> Dictionary:
	var out := {}
	for k: String in p:
		var m := k
		if k.begins_with("fl_"):
			m = "fr_" + k.substr(3)
		elif k.begins_with("fr_"):
			m = "fl_" + k.substr(3)
		elif k.begins_with("hl_"):
			m = "hr_" + k.substr(3)
		elif k.begins_with("hr_"):
			m = "hl_" + k.substr(3)
		elif k == "ear_l":
			m = "ear_r"
		elif k == "ear_r":
			m = "ear_l"
		var v: Variant = p[k]
		if v is Array:
			out[m] = [float(v[0]), -float(v[1]), -float(v[2])]
		elif k == "shift":
			out[m] = -float(v)
		else:
			out[m] = v
	return out


static func mirror_clip(c: Dictionary) -> Dictionary:
	var out := c.duplicate(true)
	for k in ["start", "end"]:
		if out.has(k):
			out[k] = mirror(out[k])
	var keys: Array = []
	for k: Array in c.get("keys", []):
		keys.append([k[0], mirror(k[1])])
	out["keys"] = keys
	return out
