class_name Dash
extends RefCounted
## Burst of speed in a fixed direction. Each dash spends one Stamina charge (no charge, no dash),
## and the next may start no sooner than min_gap after this one started. When the burst ends Dash
## stops pushing and the owner keeps the velocity it had, so SwimMotion bleeds the exit speed into
## a glide instead of snapping to max_speed.

const MIN_DIRECTION_LENGTH_SQUARED := 0.000001
## Absorbs float drift so a dash or gap that is due is not held one more tick.
const DUE_EPSILON := 0.00001

## Dash speed (m/s). With duration: 18 * 0.22 = 3.96 m; 14 ticks at 60 Hz move 4.2 m.
var speed := 18.0
## Dash length (s): 13.2 ticks at 60 Hz, so 14 ticks (0.233 s) of burst.
var duration := 0.22
## Shortest time from one dash start to the next (s): 18 ticks at 60 Hz. A dash is also refused
## while one is active, so the effective gap is never under duration.
var min_gap := 0.3
## Charges: 3, one back every 2.5 s (Stamina's defaults).
var stamina := Stamina.new()

var _active_left := 0.0
var _gap_left := 0.0
var _direction := Vector3.ZERO


## Like Weapon: the tick that crosses zero keeps its overshoot (negative), so a
## dash started on it carries the remainder; an idle dash drops it, so idle time
## never shortens the following gap. Ticks the stamina refill too.
func tick(delta: float) -> void:
	if _active_left > DUE_EPSILON:
		_active_left -= delta
	else:
		_active_left = 0.0
	if _gap_left > DUE_EPSILON:
		_gap_left -= delta
	else:
		_gap_left = 0.0
	stamina.tick(delta)


func is_active() -> bool:
	return _active_left > DUE_EPSILON


func velocity() -> Vector3:
	return _direction * speed if is_active() else Vector3.ZERO


func try_start(direction: Vector3) -> bool:
	if is_active() or _gap_left > DUE_EPSILON:
		return false
	if direction.length_squared() < MIN_DIRECTION_LENGTH_SQUARED:
		return false
	if not stamina.try_spend():
		return false
	_direction = direction.normalized()
	_active_left = duration
	_gap_left += min_gap
	return true
