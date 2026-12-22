class_name Recoil
extends RefCounted
## Visual recoil: each kick adds a step, up to a cap, and it decays exponentially back to rest.

const RECOVERY_RATE := 10.0  ## 1/s; 90% recovered in ln(10) / rate = 0.23 s
const REST := 0.00001  ## below this it snaps to exactly zero

var offset := 0.0
var _step: float
var _cap: float


func _init(step: float, cap: float) -> void:
	_step = step
	_cap = cap


func kick() -> void:
	offset = minf(offset + _step, _cap)


func tick(delta: float) -> void:
	offset *= exp(-RECOVERY_RATE * maxf(delta, 0.0))
	if offset < REST:
		offset = 0.0
