class_name Stamina
extends RefCounted
## Dash charges. Each dash spends one; spent charges come back one at a time, refill_time apart.
## The refill timer runs only while a charge is missing, keeps its progress when another charge
## is spent mid-refill, and drops any leftover once the stamina is full again.

## Absorbs float drift so a refill that is due is not held one more tick.
const DUE_EPSILON := 0.00001

## Charges when full; read live, so a retune applies to the charges already spent.
var max_charges := 3
## Seconds per charge (150 ticks at 60 Hz): all three back 7.5 s after an empty stamina.
var refill_time := 2.5

var _spent := 0
var _refill_elapsed := 0.0


func tick(delta: float) -> void:
	if _spent <= 0:
		_refill_elapsed = 0.0
		return
	_refill_elapsed += delta
	while _spent > 0 and _refill_elapsed >= refill_time - DUE_EPSILON:
		_spent -= 1
		_refill_elapsed = maxf(_refill_elapsed - refill_time, 0.0)
	if _spent <= 0:
		_refill_elapsed = 0.0


func charges() -> int:
	return maxi(max_charges - _spent, 0)


func try_spend() -> bool:
	if charges() <= 0:
		return false
	_spent += 1
	return true
