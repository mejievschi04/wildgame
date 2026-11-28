class_name ViewmodelMotion
extends RefCounted
## Camera-space motion of whatever is in the hands. Rest poses are in each item's ViewmodelProfile.
##
## Look lag is a critically damped spring: a heavy tool stays behind a turn and settles
## without bouncing, a light one catches up quickly. Step bob follows the real speed.
## A wall in front of the tip pulls the item back toward the shoulder; it is not scaled.


const LAG_LIMIT := 0.11
const POS_GAIN := 0.12
const ROT_YAW := 22.0
const ROT_PITCH := 18.0
const ROT_ROLL := 10.0

var lag := Vector2.ZERO
var lag_v := Vector2.ZERO
var sprint_w := 0.0
var land := 0.0
var land_v := 0.0
var tuck := 0.0
var breath_t := 0.0
var pos := Vector3.ZERO
var rot := Vector3.ZERO  # degrees


## `rel` is the look delta in radians (x yaw, y pitch), the same vector the camera just applied.
func add_look(rel: Vector2, mass: float) -> void:
	lag += rel * lerpf(0.72, 1.18, _heft(mass))
	lag = lag.clamp(Vector2(-LAG_LIMIT, -LAG_LIMIT), Vector2(LAG_LIMIT, LAG_LIMIT))


## A landing dip. `fall_speed` is the downward speed (m/s) at the moment the feet meet the ground.
func add_land(fall_speed: float, mass: float) -> void:
	if fall_speed < 2.2:
		return
	var dip := clampf((fall_speed - 2.2) * 0.0045, 0.0, 0.045) * lerpf(0.75, 1.25, _heft(mass))
	land_v -= dip * 14.0


## Writes `pos` and `rot` for this frame. `hit_ratio` is 1 when the space in front of the tip is clear,
## and 0 when something solid is at the camera.
func step(delta: float, mass: float, sway: float, bob: float, sprint_mul: float, breath: float,
		calm: float, aiming: bool, swinging: bool, speed: float, sprinting: bool,
		crouching: bool, in_water: bool, airborne: bool, vertical: float,
		bob_phase: float, hit_ratio: float) -> void:
	var dt := minf(delta, 0.05)
	var heft := _heft(mass)
	var omega := lerpf(17.5, 8.0, heft)
	if in_water:
		omega *= 0.72
	if calm < 0.5:
		lag = Vector2.ZERO
		lag_v = Vector2.ZERO
		land = 0.0
		land_v = 0.0
		breath_t = 0.0
	else:
		var sx := _crit(lag.x, lag_v.x, omega, dt)
		var sy := _crit(lag.y, lag_v.y, omega, dt)
		lag = Vector2(sx.x, sy.x).clamp(Vector2(-LAG_LIMIT, -LAG_LIMIT), Vector2(LAG_LIMIT, LAG_LIMIT))
		lag_v = Vector2(sx.y, sy.y)
		var ly := _crit(land, land_v, 11.0, dt)
		land = ly.x
		land_v = ly.y
	var steady := 0.32 if aiming else (0.45 if swinging else 1.0)
	var shown := lag * steady * calm * sway
	var bob_pos := Vector3.ZERO
	if not airborne and speed > 0.25 and calm > 0.5:
		var g := clampf(speed / 3.6, 0.0, 1.45)
		if crouching:
			g *= 0.42
		if in_water:
			g *= 0.58
		var amp := g * bob * steady
		bob_pos = Vector3(sin(bob_phase * 0.5) * 0.014, -absf(cos(bob_phase * 0.5)) * 0.011, 0.0) * amp
	elif calm > 0.5 and not airborne:
		breath_t += dt
		bob_pos.y = sin(breath_t * 1.15) * 0.0035 * breath * (0.4 if aiming else 1.0)
	var sprint_target := 1.0 if sprinting and not aiming and not swinging else 0.0
	sprint_w = lerpf(sprint_w, sprint_target, 1.0 - exp(-5.5 * dt))
	var sp := sprint_w * sprint_mul * calm
	var air := 0.0
	if airborne and calm > 0.5:
		air = clampf(-vertical * 0.004, -0.02, 0.015)
	var want := _tuck_amount(hit_ratio)
	if swinging:
		want *= 0.12
	tuck = lerpf(tuck, want, 1.0 - exp(-10.0 * dt))
	pos = Vector3(shown.x * POS_GAIN, -shown.y * POS_GAIN, 0.0) + bob_pos \
		+ Vector3(0.028, -0.062, 0.035) * sp + Vector3(0.0, 0.04, 0.18) * tuck
	pos.y += land + air
	rot = Vector3(-shown.y * ROT_PITCH, -shown.x * ROT_YAW, shown.x * ROT_ROLL) \
		+ Vector3(-12.0, 24.0, -7.0) * sp


static func _heft(mass: float) -> float:
	return clampf((mass - 0.3) / 1.0, 0.0, 1.0)


## Critically damped step toward 0. Returns (position, velocity). No overshoot from a resting offset.
static func _crit(x: float, v: float, omega: float, dt: float) -> Vector2:
	var decay := exp(-omega * dt)
	var c := v + omega * x
	return Vector2((x + c * dt) * decay, (v - omega * c * dt) * decay)


## 0 when the tip has room, 1 when it would be inside the surface.
static func _tuck_amount(hit_ratio: float) -> float:
	if hit_ratio >= 0.92:
		return 0.0
	if hit_ratio <= 0.38:
		return 1.0
	var t := (0.92 - hit_ratio) / (0.92 - 0.38)
	return t * t * (3.0 - 2.0 * t)
