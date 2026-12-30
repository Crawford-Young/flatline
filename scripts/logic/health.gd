class_name Health
extends RefCounted
## Hit points clamped to [0, max_health]. Only restore() brings them back, from death too.

const DEFAULT_MAX := 100.0

var max_health: float
var current: float


func _init(max_hp: float = DEFAULT_MAX) -> void:
	max_health = max_hp
	current = max_hp


func is_dead() -> bool:
	return current <= 0.0


## Returns true only when this call was the killing blow.
func damage(amount: float) -> bool:
	if amount <= 0.0 or is_dead():
		return false
	current = maxf(current - amount, 0.0)
	return is_dead()


func restore() -> void:
	current = max_health
