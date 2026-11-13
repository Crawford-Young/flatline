class_name SwimMotion
extends RefCounted
## 3D swimming velocity step. Accelerates toward wish_dir * max_speed; brakes linearly to a stop with no input.

const MIN_WISH_LENGTH_SQUARED := 0.000001

## Top speed (m/s).
var max_speed := 8.0
## Acceleration toward the wish velocity (m/s^2). At 60 Hz: 0.072 s to 90% of
## max_speed analytically, 5 ticks (0.083 s) in practice.
var acceleration := 100.0
## Linear braking with no input (m/s^2). From max_speed: stops in 0.067 s
## (4 ticks at 60 Hz) over 0.267 m (v^2 / 2a); the 60 Hz scripted ride measures 0.200 m.
var braking := 120.0


func step(velocity: Vector3, wish_dir: Vector3, delta: float) -> Vector3:
	var result: Vector3
	if wish_dir.length_squared() < MIN_WISH_LENGTH_SQUARED:
		result = velocity.move_toward(Vector3.ZERO, braking * delta)
	else:
		result = velocity.move_toward(wish_dir.normalized() * max_speed, acceleration * delta)
	return result.limit_length(max_speed)
