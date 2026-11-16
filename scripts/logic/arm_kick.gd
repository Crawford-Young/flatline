class_name ArmKick
extends RefCounted
## Visual-only kickback for the weapon arm's model: each shot snaps it back KICK_DISTANCE along the
## arm's axis and it settles forward with CameraKick's kind of exponential decay. The muzzle (the
## shot origin) and the arm's aim never read it.

const KICK_DISTANCE := 0.12  ## m the model snaps back per shot (it does not stack)
const RECOVERY_RATE := 10.0  ## 1/s; offset *= exp(-rate * t), 90% settled in ln(10)/rate = 0.23 s
const REST_OFFSET := 0.00001  ## m; below this the offset snaps to exactly zero

var kick_distance := KICK_DISTANCE
var recovery_rate := RECOVERY_RATE
var offset := 0.0  ## current kickback along the arm's +Z (back toward the shoulder), m


func kick() -> void:
	offset = kick_distance


## Frame-rate independent decay toward rest; a non-positive delta changes nothing.
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	offset *= exp(-recovery_rate * delta)
	if offset < REST_OFFSET:
		offset = 0.0


func is_at_rest() -> bool:
	return offset == 0.0
