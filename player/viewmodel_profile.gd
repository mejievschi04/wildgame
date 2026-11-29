@tool
class_name ViewmodelProfile
extends Resource
## How one item sits in the player's hands and moves (data/viewmodel/<item_id>.tres, editable in the Inspector and
## with tools/set_viewmodel_profile.js; tried side by side in the ViewmodelTestLab, scenes/viewmodel_test_lab.tscn).
##
## The hold is built from the hand, not the item: where the fist is, where the handle runs from it (toward the
## head or tip, thumb side) and where the forearm goes (toward the elbow). From those the item's orientation follows,
## with the forearm square to the handle and the wrist straight unless `wrist_bend` asks otherwise, so a hold can
## never twist the wrist or turn the palm to the eye by accident. `handle_roll` turns the item round its handle
## (where the blade or head faces); the fist stays put.
##
## All directions and positions are in the hand anchor's space (Player.hand_root: right of and below the eye,
## x right, y up, z toward the eye). Item models follow the convention handle = +Y through the grip at the origin.

@export var item_id: StringName

@export_group("Hold")
## Centre of the fist on the handle.
@export var grip_position := Vector3.ZERO
## Direction the handle runs from the fist toward the head / blade / point.
@export var handle_direction := Vector3.UP
## Direction from the fist toward the elbow (made square to the handle).
@export var forearm_direction := Vector3(0.0, -0.2, 1.0)
## Turn of the item about its handle, degrees (the fist does not move).
@export_range(-180.0, 180.0, 0.5) var handle_roll := 0.0
## Wrist cocked toward the butt, degrees (a spear carried point-forward).
@export_range(-80.0, 80.0, 0.5) var wrist_bend := 0.0
## Where on the handle the fist closes, along the handle from the model's origin (model units; + toward the head).
@export var grip_offset := 0.0
## Where the fist closes on the item off its handle axis (model units): for items with no handle, a stone held in the
## palm. Added to grip_offset.
@export var grip_point := Vector3.ZERO
## Model scale on top of HandModels.VIEW_SCALE.
@export_range(0.3, 2.0, 0.01) var item_scale := 1.0
## Draw the right hand round the grip.
@export var show_hand := true
## Finger pose at rest: Grip (round a handle), Partial (half closed, ready), Open, Fist.
@export var finger_pose: StringName = &"Grip"
## Extra curl per finger on top of finger_pose (degrees, + closes, - opens): thumb, index, middle, ring, pinky.
@export var finger_curl := PackedFloat32Array([0, 0, 0, 0, 0])

@export_group("Left hand (two-handed hold)")
## A second hand on the haft, the left (the right hand stays the main one, at the grip): a spear carried in both
## hands as in Far Cry Primal. It lets go while aiming (a throw is one-handed).
@export var left_hand := false
## Where the left fist closes, along the handle from the model's origin (model units; + toward the head / point).
@export var left_grip_offset := 0.3
## Where the left forearm goes from its fist (hand anchor space): toward the lower left.
@export var left_forearm := Vector3(-0.35, -0.6, 1.0)
## Turn of the left hand round the haft on top of pointing its forearm (degrees): which side its knuckles face.
@export_range(-180.0, 180.0, 0.5) var left_roll := 0.0

@export_group("Aim (right mouse button)")
@export var has_aim := false
@export var aim_grip_position := Vector3.ZERO
@export var aim_handle_direction := Vector3.UP
@export var aim_forearm_direction := Vector3(0.0, -0.2, 1.0)
@export_range(-180.0, 180.0, 0.5) var aim_handle_roll := 0.0
@export_range(-80.0, 80.0, 0.5) var aim_wrist_bend := 0.0
## Seconds to raise into the aim and lower out of it.
@export_range(0.05, 1.0, 0.01) var aim_time := 0.18

@export_group("Combat hold (blows and guard)")
## The hold the blows (Player.MOVES) and the guard are tuned from: the item blends into it as a blow or the guard
## starts and back out after, so the rest hold can show the hand as it really grips (fingers round the handle,
## wrist straight) while every blow still lands on the crosshair.
@export var has_combat := false
@export var combat_grip_position := Vector3.ZERO
@export var combat_handle_direction := Vector3.UP
@export var combat_forearm_direction := Vector3(0.0, -0.2, 1.0)
@export_range(-180.0, 180.0, 0.5) var combat_handle_roll := 0.0
@export_range(-80.0, 80.0, 0.5) var combat_wrist_bend := 0.0
@export var combat_grip_point := Vector3.ZERO
## Seconds to go into the combat hold and back.
@export_range(0.03, 0.6, 0.01) var combat_time := 0.1

@export_group("Moves")
## Player.MOVES used by a click and by a held (heavy) blow; "slash" alternates slash_r / slash_l.
@export var light_move: StringName = &"punch"
@export var heavy_move: StringName = &"punch"
## Direction from the fist to the elbow the blows turn round (hand anchor space); zero = the hold's own forearm.
## A hold that shows the curled fingers has its forearm across the view; its blows still swing from an elbow low
## behind the fist, as they were tuned.
@export var swing_forearm := Vector3.ZERO

@export_group("Feel")
## 0.3 (a pebble) .. 1.3 (a club): how far a turn throws the item and how slowly it settles.
@export_range(0.2, 1.6, 0.01) var mass := 0.8
@export_range(0.0, 2.0, 0.01) var sway := 1.0
@export_range(0.0, 2.0, 0.01) var bob := 1.0
## How far the item drops and turns aside while sprinting.
@export_range(0.0, 2.0, 0.01) var sprint := 1.0
@export_range(0.0, 2.0, 0.01) var breath := 1.0
## How far the tip reaches in front of the eye (m): a wall closer than this tucks the item back.
@export_range(0.1, 2.0, 0.01) var length := 0.6

@export_group("Equip")
## Pose the item comes up from when taken in hand ([rotation round the elbow, shift], as Player.MOVES).
@export var equip_rotation := Vector3(-28, 0, 6)
@export var equip_shift := Vector3(0.02, -0.24, 0.06)
@export_range(0.05, 1.0, 0.01) var equip_time := 0.28


## Orthonormal frame of the fist: x = handle × forearm, y = handle, z = forearm (square to the handle).
static func frame(handle: Vector3, forearm: Vector3) -> Basis:
	var h := handle.normalized() if handle.length() > 0.001 else Vector3.UP
	var f := forearm - h * forearm.dot(h)
	if f.length() < 0.001:
		f = h.cross(Vector3.RIGHT)
	f = f.normalized()
	return Basis(h.cross(f), h, f)


## Rotation of the item model (unscaled) in the hand anchor's space.
func item_basis(aim := false, combat := false) -> Basis:
	if combat and has_combat:
		return frame(combat_handle_direction, combat_forearm_direction) * Basis(Vector3.UP, deg_to_rad(-combat_handle_roll))
	if aim and has_aim:
		return frame(aim_handle_direction, aim_forearm_direction) * Basis(Vector3.UP, deg_to_rad(-aim_handle_roll))
	return frame(handle_direction, forearm_direction) * Basis(Vector3.UP, deg_to_rad(-handle_roll))


## Rotation of the hand model in the item model's space (round the handle, then the wrist bend).
func hand_basis(aim := false, combat := false) -> Basis:
	var roll := handle_roll
	var bend := wrist_bend
	if combat and has_combat:
		roll = combat_handle_roll
		bend = combat_wrist_bend
	elif aim and has_aim:
		roll = aim_handle_roll
		bend = aim_wrist_bend
	return Basis(Vector3.UP, deg_to_rad(roll)) * Basis(Vector3.RIGHT, deg_to_rad(bend))


## Where the forearm really goes (hand anchor space), after squaring and the wrist bend.
func forearm(aim := false) -> Vector3:
	return (item_basis(aim) * hand_basis(aim) * Vector3.BACK).normalized()


## The point of the item model the fist closes on (model space).
func hand_point(combat := false) -> Vector3:
	return Vector3(0.0, grip_offset, 0.0) + (combat_grip_point if combat and has_combat else grip_point)


func position(aim := false, combat := false) -> Vector3:
	if combat and has_combat:
		return combat_grip_position
	return aim_grip_position if aim and has_aim else grip_position


## The move a blow uses (Player.MOVES key).
func move(heavy: bool, combo := 0) -> StringName:
	var m := heavy_move if heavy else light_move
	if m == &"slash":
		return &"slash_l" if combo % 2 == 1 else &"slash_r"
	return m
