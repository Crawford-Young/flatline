class_name SphereSpread
extends RefCounted
## Directions spread evenly over a whole sphere (a Fibonacci sphere): every side of it near one,
## no two crowded together. Placing things along them covers the chamber wall top, bottom and round.

const GOLDEN_ANGLE := PI * (3.0 - sqrt(5.0))  ## rad turned between consecutive directions


## `count` unit directions, all rotated by `turn` (a turn moves the whole spread off seams or cover).
static func directions(count: int, turn: Basis = Basis.IDENTITY) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in maxi(count, 0):
		var y := 1.0 - 2.0 * (i + 0.5) / count
		var ring := sqrt(1.0 - y * y)
		var angle := GOLDEN_ANGLE * i
		out.append(turn * Vector3(cos(angle) * ring, y, sin(angle) * ring))
	return out
