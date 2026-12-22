extends StaticBody3D
## Test double: a wall that records every apply_damage call it receives.

var received: Array[float] = []
var directions: Array[Vector3] = []
var on_damage := Callable()  ## optional: runs inside apply_damage, as a death handler would


func apply_damage(amount: float, direction := Vector3.ZERO) -> void:
	received.append(amount)
	directions.append(direction)
	if on_damage.is_valid():
		on_damage.call()
