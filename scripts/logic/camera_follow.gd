class_name CameraFollow
extends RefCounted
## Follow lag for the camera pivot: a world point that chases its target with frame-rate
## independent exponential smoothing and is clamped to trail it by at most max_trail.
## Only the position lags; whoever owns the pivot keeps the look rotation instant.

const TIME_CONSTANT := 0.09  ## s; 63% of a gap closes in 0.09 s, 90% in 0.09 * ln(10) = 0.207 s
## m; at a steady speed v the trail is about v * TIME_CONSTANT (0.57 m at 7 m/s and 60 Hz), so a
## swim stays under the cap and an 18 m/s dash (1.5 m unclamped) is held at 0.7 m
const MAX_TRAIL := 0.7

var time_constant := TIME_CONSTANT
var max_trail := MAX_TRAIL
var position := Vector3.ZERO  ## where the pivot is, world space
var _placed := false  ## the first step lands on the target instead of lagging in from the origin


## Moves toward target by delta seconds and returns the new position. A non-positive delta
## leaves the smoothing alone; the max_trail clamp holds at any delta.
func step(target: Vector3, delta: float) -> Vector3:
	if not _placed:
		snap(target)
	var keep := 0.0 if time_constant <= 0.0 else exp(-maxf(delta, 0.0) / time_constant)
	var trail := ((position - target) * keep).limit_length(maxf(max_trail, 0.0))
	position = target + trail
	return position


## Puts the pivot at point; the next step smooths on from there.
func snap(point: Vector3) -> void:
	position = point
	_placed = true
