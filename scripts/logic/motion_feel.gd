class_name MotionFeel
extends RefCounted
## Visual weight read off the swim: a speed FOV, a strafe roll for the rendering camera and a bank
## for the body model. Each eases toward a target set by the velocity in view space (x right,
## y up, -z forward) at its own rate: value = target + (value - target) * exp(-rate * t).
## Nothing here feeds the aim; roll is about the lens axis, so the screen centre does not move.

const REST_FOV := 75.0  ## degrees, standing still
const SWIM_FOV := 79.0  ## degrees at max_speed; linear from REST_FOV on speed
const DASH_FOV := 87.0  ## degrees at dash_speed and above; linear from SWIM_FOV on speed
const MAX_SPEED := 7.0  ## m/s; SwimMotion.max_speed (the player copies its own in)
const DASH_SPEED := 18.0  ## m/s; Dash.speed (the player copies its own in)
const FOV_RATE := 6.0  ## 1/s; 90% of a FOV change lands in ln(10) / 6 = 0.384 s
const MAX_ROLL := deg_to_rad(2.0)  ## rad of camera roll at max_speed sideways; a dash holds at it
const ROLL_RATE := 8.0  ## 1/s; 90% of a roll change lands in ln(10) / 8 = 0.288 s
const MAX_BANK := deg_to_rad(12.0)  ## rad of body tilt toward the velocity at max_speed, any direction
const BANK_RATE := 8.0  ## 1/s; 90% of a bank change lands in ln(10) / 8 = 0.288 s
const MIN_SPAN := 0.001  ## m/s; floor under max_speed and the dash span, so a bad retune cannot divide by zero
const SETTLE := 0.00001  ## within this of its target (degrees or rad) a value snaps onto it: level at rest

var rest_fov := REST_FOV
var swim_fov := SWIM_FOV
var dash_fov := DASH_FOV
var max_speed := MAX_SPEED
var dash_speed := DASH_SPEED
var fov_rate := FOV_RATE
var max_roll := MAX_ROLL
var roll_rate := ROLL_RATE
var max_bank := MAX_BANK
var bank_rate := BANK_RATE
var fov := REST_FOV  ## degrees, eased
var roll := 0.0  ## rad, eased; positive leans the camera's top to the right
var bank := Vector2.ZERO  ## rad, eased; x leans the body right, y leans it forward


## Eases fov, roll and bank toward their targets for view_velocity; a non-positive delta changes nothing.
func tick(view_velocity: Vector3, delta: float) -> void:
	if delta <= 0.0:
		return
	fov = _ease(fov, fov_for(view_velocity.length()), fov_rate, delta)
	roll = _ease(roll, roll_for(view_velocity), roll_rate, delta)
	var lean := bank_for(view_velocity)
	bank = Vector2(_ease(bank.x, lean.x, bank_rate, delta), _ease(bank.y, lean.y, bank_rate, delta))


## Target FOV: rest_fov at rest, swim_fov at max_speed, dash_fov at dash_speed and above.
func fov_for(speed: float) -> float:
	var top := maxf(max_speed, MIN_SPAN)
	if speed <= top:
		return lerpf(rest_fov, swim_fov, speed / top)
	return lerpf(swim_fov, dash_fov, minf((speed - top) / maxf(dash_speed - top, MIN_SPAN), 1.0))


## Target roll: max_roll scaled by the rightward speed over max_speed, clamped to one each way.
func roll_for(view_velocity: Vector3) -> float:
	return max_roll * clampf(view_velocity.x / maxf(max_speed, MIN_SPAN), -1.0, 1.0)


## Target bank: toward the view-plane velocity (right, forward), at most max_bank in total.
func bank_for(view_velocity: Vector3) -> Vector2:
	var lean := Vector2(view_velocity.x, -view_velocity.z) / maxf(max_speed, MIN_SPAN)
	return lean.limit_length(1.0) * max_bank


static func _ease(value: float, target: float, rate: float, delta: float) -> float:
	var eased := target + (value - target) * exp(-rate * delta)
	return target if absf(eased - target) < SETTLE else eased
