class_name CaveRope
extends Node3D
## A rope the Aruun tied over a step in the rock: hold forward to climb it, back to let yourself down, jump to let
## go (Player._tick_ladder treats it like a ladder). Its transform stands at the foot of the step, +z pointing away
## from the rock face, so a climber hangs a little out from the wall.

var top_y := 0.0     # floor of the upper level
var foot_y := 0.0    # floor at the foot of the step
var exit_point := Vector3.ZERO  # where a climber is set down on top
var supported_by: Array = []  # (the ladder code's interface: no building to exempt)
const REACH := 0.75


func setup(edge: Vector3, away: Vector3, p_top_y: float, p_foot_y: float, exit_at: Vector3) -> void:
	name = "CaveRope"
	add_to_group("climbable")
	top_y = p_top_y
	foot_y = p_foot_y
	exit_point = exit_at
	var z := Vector3(away.x, 0.0, away.z).normalized()
	var x := Vector3.UP.cross(z).normalized()
	transform = Transform3D(Basis(x, Vector3.UP, z), Vector3(edge.x, foot_y, edge.z))


## The climber's feet at pos can hold the rope: in front of the step, between its foot and just under its lip.
func contains_climber(pos: Vector3) -> bool:
	var local := global_transform.affine_inverse() * pos
	return absf(local.x) < REACH and local.z > -0.2 and local.z < 1.1 and pos.y > foot_y - 0.1 and pos.y < top_y - 0.25


## The ladder code clamps the climber here (in front of the rock, a hand's breadth from it).
func hold_offset() -> float:
	return 0.55


func deck_top_y() -> float:
	return top_y
