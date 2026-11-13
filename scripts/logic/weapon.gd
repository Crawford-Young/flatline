class_name Weapon
extends RefCounted
## Fire cooldown driven by a rate of fire (shots per second).

const MIN_FIRE_RATE := 0.01
## Absorbs float drift so a cooldown that is due is not held one more tick.
const READY_EPSILON := 0.00001

var fire_rate := 6.0
var damage := 10.0
var projectile_speed := 40.0

var _cooldown := 0.0


func fire_interval() -> float:
	return 1.0 / maxf(fire_rate, MIN_FIRE_RATE)


## The tick that crosses zero keeps its overshoot (negative) so a shot fired on
## it carries the remainder; an idle weapon drops it on the next tick, so idle
## time never shortens the following gap.
func tick(delta: float) -> void:
	if _cooldown > READY_EPSILON:
		_cooldown -= delta
	else:
		_cooldown = 0.0


func can_fire() -> bool:
	return _cooldown <= READY_EPSILON


func try_fire() -> bool:
	if not can_fire():
		return false
	_cooldown += fire_interval()
	return true
