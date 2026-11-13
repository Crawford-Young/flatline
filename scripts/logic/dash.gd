class_name Dash
extends RefCounted
## Burst of speed in a fixed direction. The cooldown counts from the dash start.

const MIN_DIRECTION_LENGTH_SQUARED := 0.000001
## Absorbs float drift so a dash or cooldown that is due is not held one more tick.
const DUE_EPSILON := 0.00001

## Dash speed (m/s). With duration: 24 * 0.15 = 3.6 m per dash.
var speed := 24.0
## Dash length (s): 9 ticks at 60 Hz.
var duration := 0.15
## Gap from one dash start to the next allowed one (s): 90 ticks at 60 Hz.
var cooldown := 1.5

var _active_left := 0.0
var _cooldown_left := 0.0
var _direction := Vector3.ZERO


## Like Weapon: the tick that crosses zero keeps its overshoot (negative), so a
## dash started on it carries the remainder; an idle dash drops it, so idle time
## never shortens the following gap.
func tick(delta: float) -> void:
	if _active_left > DUE_EPSILON:
		_active_left -= delta
	else:
		_active_left = 0.0
	if _cooldown_left > DUE_EPSILON:
		_cooldown_left -= delta
	else:
		_cooldown_left = 0.0


func is_active() -> bool:
	return _active_left > DUE_EPSILON


func velocity() -> Vector3:
	return _direction * speed if is_active() else Vector3.ZERO


## Seconds until another dash may start; never negative.
func cooldown_remaining() -> float:
	return maxf(_cooldown_left, 0.0)


func try_start(direction: Vector3) -> bool:
	if is_active() or _cooldown_left > DUE_EPSILON:
		return false
	if direction.length_squared() < MIN_DIRECTION_LENGTH_SQUARED:
		return false
	_direction = direction.normalized()
	_active_left = duration
	_cooldown_left += cooldown
	return true
