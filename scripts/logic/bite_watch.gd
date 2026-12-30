class_name BiteWatch
extends RefCounted
## Which tissue units are being bitten: a unit counts from its first bite until HOLD after its last one.

const HOLD := 2.0  ## s; a bacterium at its tissue bites every 1.35 s, so its unit stays marked between bites

var _since := {}  ## unit -> s it has been bitten for
var _left := {}  ## unit -> s until it no longer counts


func bitten(unit: int) -> void:
	if not _left.has(unit):
		_since[unit] = 0.0
	_left[unit] = HOLD


## A dead unit has nothing left to defend.
func forget(unit: int) -> void:
	_since.erase(unit)
	_left.erase(unit)


func tick(delta: float) -> void:
	for unit: int in _left.keys():
		_since[unit] += delta
		_left[unit] -= delta
		if _left[unit] <= 0.0:
			forget(unit)


## Those bitten for at least `seconds`, in the order they were first bitten.
func units(seconds := 0.0) -> Array[int]:
	var out: Array[int] = []
	for unit: int in _left:
		if _since[unit] >= seconds:
			out.append(unit)
	return out
