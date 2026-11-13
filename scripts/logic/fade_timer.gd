class_name FadeTimer
extends RefCounted
## One-shot fade for brief effects: trigger() starts it at full strength, which falls linearly to
## zero over `duration` seconds. Retriggering restarts it.

const MIN_DURATION := 0.0001  ## s; keeps strength() finite for a zero duration

var duration: float
var _remaining := 0.0


func _init(seconds: float) -> void:
	duration = maxf(seconds, MIN_DURATION)


func trigger() -> void:
	_remaining = duration


func tick(delta: float) -> void:
	_remaining = maxf(_remaining - maxf(delta, 0.0), 0.0)


func is_active() -> bool:
	return _remaining > 0.0


## 1 at the trigger, 0 once the duration has elapsed (and before any trigger).
func strength() -> float:
	return _remaining / duration
