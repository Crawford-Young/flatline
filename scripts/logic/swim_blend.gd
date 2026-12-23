class_name SwimBlend
extends RefCounted
## Which of the body's clips play, and how much of each, read off the swim: the velocity as the
## upright body sees it (x right, y up, -z the way it faces) and whether it is a dash.
## The velocity is eased, not the weights. So a flip runs through the idle: a kick mixed with its
## opposite would hold the legs still instead.

## The clips in assets/player/leukocyte_knight.glb. weights() is in this order.
const CLIPS: Array[StringName] = [
	&"idle", &"swim_forward", &"swim_back", &"swim_left", &"swim_right", &"swim_up", &"swim_down", &"dash"]
const MAX_SPEED := 7.0  ## m/s; SwimMotion.max_speed (the player copies its own in)
const MIN_SPEED := 0.001  ## m/s; floor under max_speed, so a bad retune cannot divide by zero
const FULL_SWIM := 0.6  ## part of max_speed from which nothing of the idle is left
const TOP_TEMPO := 1.5  ## clip speed at max_speed; 1 at rest, linear between. A swim clip is one 1 s kick
const SWIM_RATE := 8.0  ## 1/s; 90% of a change lands in ln(10) / 8 = 0.288 s, as the bank does
const DASH_IN_RATE := 20.0  ## 1/s; 90% in 0.115 s, half of a 0.22 s burst
const DASH_OUT_RATE := 8.0  ## 1/s; into the glide
const SETTLE := 0.00001  ## this close to its target a value snaps onto it: exactly idle at rest

var max_speed := MAX_SPEED

var _swim := Vector3.ZERO  ## eased velocity over max_speed, 1 long at most
var _dash := 0.0  ## eased share of the dash clip


## A non-positive delta changes nothing.
func tick(body_velocity: Vector3, dashing: bool, delta: float) -> void:
	if delta <= 0.0:
		return
	var swim := (body_velocity / maxf(max_speed, MIN_SPEED)).limit_length(1.0)
	_swim = swim + (_swim - swim) * exp(-SWIM_RATE * delta)
	if _swim.distance_to(swim) < SETTLE:
		_swim = swim
	var dash := 1.0 if dashing else 0.0
	_dash = dash + (_dash - dash) * exp(-(DASH_IN_RATE if dashing else DASH_OUT_RATE) * delta)
	if absf(_dash - dash) < SETTLE:
		_dash = dash


## One share per clip, in the order of CLIPS; they sum to 1.
func weights() -> PackedFloat32Array:
	var full := minf(_swim.length() / FULL_SWIM, 1.0)
	var swimming := full * (1.0 - _dash)
	var way := _swim.normalized()
	way *= way  # squares, so the shares of the three axes sum to 1
	return PackedFloat32Array([
		(1.0 - full) * (1.0 - _dash),
		way.z * swimming if _swim.z < 0.0 else 0.0,
		way.z * swimming if _swim.z > 0.0 else 0.0,
		way.x * swimming if _swim.x < 0.0 else 0.0,
		way.x * swimming if _swim.x > 0.0 else 0.0,
		way.y * swimming if _swim.y > 0.0 else 0.0,
		way.y * swimming if _swim.y < 0.0 else 0.0,
		_dash,
	])


## How fast the clips run.
func tempo() -> float:
	return lerpf(1.0, TOP_TEMPO, _swim.length())
