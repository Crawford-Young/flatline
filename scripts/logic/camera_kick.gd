class_name CameraKick
extends RefCounted
## Visual-only recoil for the view: each shot adds an upward pitch offset (capped) that decays
## exponentially back to zero. The aim never reads it; only the rendering camera does.

const KICK_ANGLE := deg_to_rad(1.0)  ## rad of upward pitch added per shot
const MAX_ANGLE := deg_to_rad(3.0)  ## rad; stacked kicks stop here
const RECOVERY_RATE := 18.0  ## 1/s; angle *= exp(-rate * t), 90% recovered in ln(10)/rate = 0.128 s
const REST_ANGLE := 0.00001  ## rad; below this the kick snaps to exactly zero

var kick_angle := KICK_ANGLE
var max_angle := MAX_ANGLE
var recovery_rate := RECOVERY_RATE
var angle := 0.0  ## current upward offset, rad


func kick() -> void:
	angle = minf(angle + kick_angle, max_angle)


## Frame-rate independent decay toward rest; a non-positive delta changes nothing.
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	angle *= exp(-recovery_rate * delta)
	if angle < REST_ANGLE:
		angle = 0.0


func is_at_rest() -> bool:
	return angle == 0.0
