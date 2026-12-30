class_name TissueField
extends RefCounted
## N tissue units (alveoli), each with its own Health.

const DEFAULT_COUNT := 12
const DEFAULT_UNIT_HEALTH := 150.0

var _units: Array[Health] = []


func _init(count: int = DEFAULT_COUNT, unit_health: float = DEFAULT_UNIT_HEALTH) -> void:
	for i in count:
		_units.append(Health.new(unit_health))


func unit_count() -> int:
	return _units.size()


func health_of(index: int) -> Health:
	return _units[index]


## Returns true when this hit destroyed the unit. Out-of-range indices are ignored.
func damage(index: int, amount: float) -> bool:
	if index < 0 or index >= _units.size():
		return false
	return _units[index].damage(amount)


## Brings the unit with the least health left back to full: a dead one while there is one. Returns its index, or
## -1 when none is hurt.
func heal_worst() -> int:
	var worst := -1
	for i in _units.size():
		if _units[i].current < _units[i].max_health and (worst < 0 or _units[i].current < _units[worst].current):
			worst = i
	if worst >= 0:
		_units[worst].restore()
	return worst


func living_indices() -> Array[int]:
	var out: Array[int] = []
	for i in _units.size():
		if not _units[i].is_dead():
			out.append(i)
	return out


func healthy_fraction() -> float:
	if _units.is_empty():
		return 0.0
	return float(living_indices().size()) / float(_units.size())
