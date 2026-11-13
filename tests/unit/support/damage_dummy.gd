extends StaticBody3D
## Test double: a wall that records every apply_damage call it receives.

var received: Array[float] = []


func apply_damage(amount: float) -> void:
	received.append(amount)
