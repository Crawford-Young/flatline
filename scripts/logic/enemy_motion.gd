class_name EnemyMotion
extends RefCounted
## Inertia and hit reaction for a free-swimming enemy. Each step moves the velocity toward the
## steering velocity by at most acceleration * delta, so it gathers speed, arcs into turns and
## coasts to a stop. knock_back() adds an impulse along a hit and staggers it: for stagger_time the
## steering is held at zero, so only the same inertia brakes the impulse away.

## Absorbs float drift so a stagger that is over is not held one more tick.
const DONE_EPSILON := 0.00001

## Greatest change of velocity (m/s^2), speeding up, braking and turning alike.
var acceleration: float
## Speed added along the hit direction by a knockback (m/s).
var knockback_speed: float
## Time a knockback holds the steering at zero (s).
var stagger_time: float

var _stagger_left := 0.0


func _init(accel: float, knockback: float, stagger: float) -> void:
	acceleration = accel
	knockback_speed = knockback
	stagger_time = stagger


func is_staggered() -> bool:
	return _stagger_left > DONE_EPSILON


## The velocity after `delta` s, from `current` toward `steer` (or toward rest while staggered).
func step(current: Vector3, steer: Vector3, delta: float) -> Vector3:
	var wish := steer
	if is_staggered():
		wish = Vector3.ZERO
		_stagger_left -= delta
	return current.move_toward(wish, acceleration * delta)


## `current` plus knockback_speed along `direction` (none for a zero direction); restarts the stagger.
func knock_back(current: Vector3, direction: Vector3) -> Vector3:
	_stagger_left = stagger_time
	return current + direction.normalized() * knockback_speed
