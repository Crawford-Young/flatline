class_name SwimMotion
extends RefCounted
## 3D swimming velocity step. Accelerates toward wish_dir * max_speed; drags to a stop with no input.

const MIN_WISH_LENGTH_SQUARED := 0.000001

var max_speed := 8.0
var acceleration := 30.0
## Exponential drag rate (1/s) applied when there is no input.
var drag := 4.0


func step(velocity: Vector3, wish_dir: Vector3, delta: float) -> Vector3:
	var result: Vector3
	if wish_dir.length_squared() < MIN_WISH_LENGTH_SQUARED:
		result = velocity * exp(-drag * delta)
	else:
		result = velocity.move_toward(wish_dir.normalized() * max_speed, acceleration * delta)
	return result.limit_length(max_speed)
