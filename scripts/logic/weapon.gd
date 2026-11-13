class_name Weapon
extends RefCounted
## Fire cooldown driven by a rate of fire (shots per second).

const MIN_FIRE_RATE := 0.01

var fire_rate := 6.0
var damage := 10.0
var projectile_speed := 40.0

var _cooldown := 0.0


func fire_interval() -> float:
	return 1.0 / maxf(fire_rate, MIN_FIRE_RATE)


func tick(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)


func can_fire() -> bool:
	return _cooldown <= 0.0


func try_fire() -> bool:
	if not can_fire():
		return false
	_cooldown = fire_interval()
	return true
