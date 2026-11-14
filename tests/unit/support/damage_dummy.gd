extends StaticBody3D
## Test double: a wall that records every apply_damage call it receives.

var received: Array[float] = []
var on_damage := Callable()  ## optional: runs inside apply_damage, as a death handler would


func apply_damage(amount: float) -> void:
	received.append(amount)
	if on_damage.is_valid():
		on_damage.call()
