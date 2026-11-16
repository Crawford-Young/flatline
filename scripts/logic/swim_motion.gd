class_name SwimMotion
extends RefCounted
## 3D swimming velocity step with momentum. At or under max_speed it ramps toward
## wish_dir * max_speed and brakes linearly to a stop with no input. Above max_speed (a dash's
## exit) it carries the speed and bleeds it back toward max_speed at overspeed_drag; steering
## still turns the velocity, and nothing in the carry adds speed.

const MIN_WISH_LENGTH_SQUARED := 0.000001

## Top swimming speed (m/s).
var max_speed := 7.0
## Acceleration toward the wish velocity (m/s^2). 0.9 * 7 / 26 = 0.242 s to 90% of max_speed;
## 15 ticks (0.25 s) at 60 Hz.
var acceleration := 26.0
## Linear braking with no input (m/s^2). From max_speed: stops in 7 / 12 = 0.583 s (35 ticks at
## 60 Hz) over v^2 / 2a = 2.04 m of glide (1.98 m summed per 60 Hz tick).
var braking := 12.0
## Bleed of speed above max_speed (m/s^2), input or not. A dash exit at 18 m/s is back to 7 m/s
## in (18 - 7) / 20 = 0.55 s (33 ticks at 60 Hz) after (18 + 7) / 2 * 0.55 = 6.9 m; the drag
## alone never takes the speed below max_speed.
var overspeed_drag := 20.0


func step(velocity: Vector3, wish_dir: Vector3, delta: float) -> Vector3:
	var wishing := wish_dir.length_squared() >= MIN_WISH_LENGTH_SQUARED
	var speed := velocity.length()
	if speed > max_speed:
		return _carry(velocity, wish_dir, wishing, speed, delta)
	var result: Vector3
	if wishing:
		result = velocity.move_toward(wish_dir.normalized() * max_speed, acceleration * delta)
	else:
		result = velocity.move_toward(Vector3.ZERO, braking * delta)
	return result.limit_length(max_speed)


## Over max_speed: steering moves the velocity toward the wish at the current speed (so it only
## turns, or slows when reversing), then the result is capped at the dragged speed.
func _carry(velocity: Vector3, wish_dir: Vector3, wishing: bool, speed: float, delta: float) -> Vector3:
	var turned := velocity
	if wishing:
		turned = velocity.move_toward(wish_dir.normalized() * speed, acceleration * delta)
	return turned.limit_length(maxf(speed - overspeed_drag * delta, max_speed))
