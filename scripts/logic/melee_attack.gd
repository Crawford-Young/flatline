class_name MeleeAttack
extends RefCounted
## Telegraphed bite for a melee enemy. A ready attack with the victim in reach starts a wind-up; as
## the wind-up ends the bite lands only if the victim is still in reach, else it whiffs. A bite, a
## whiff or a cancelled wind-up (cancel(), e.g. on a hit) is followed by a recovery, after which it
## may wind up again: in reach throughout, one bite per cycle() = wind_up + recovery.

enum Result { NONE, BITE, WHIFF }
enum Phase { READY, WINDING_UP, RECOVERING }

## Absorbs float drift so a phase that is due is not held one more tick.
const READY_EPSILON := 0.00001

## Damage per bite (hit points).
var damage: float
## Time from entering reach to the jaws closing (s): the window to dodge or interrupt.
var wind_up: float
## Time after a bite, whiff or cancel before the next wind-up may start (s).
var recovery: float
## Greatest distance a bite lands at (m), centre to the victim's position.
var reach: float

var _phase := Phase.READY
var _left := 0.0


func _init(bite_damage: float, wind_up_s: float, recovery_s: float, reach_m: float) -> void:
	damage = bite_damage
	wind_up = wind_up_s
	recovery = recovery_s
	reach = reach_m


## Seconds per bite while the victim stays in reach.
func cycle() -> float:
	return wind_up + recovery


func in_reach(distance: float) -> bool:
	return distance <= reach


func is_winding_up() -> bool:
	return _phase == Phase.WINDING_UP


func is_recovering() -> bool:
	return _phase == Phase.RECOVERING


## 0 at the wind-up's start (and whenever it is not winding up), rising to 1 as the jaws close.
func wind_up_progress() -> float:
	if _phase != Phase.WINDING_UP or wind_up <= 0.0:
		return 0.0
	return clampf(1.0 - _left / wind_up, 0.0, 1.0)


## Advances the attack by `delta` with the victim `distance` away (INF for no victim). A wind-up
## that ends on this tick resolves to BITE or WHIFF; the tick that crosses zero carries its overshoot
## into the recovery, and a ready attack waiting out of reach banks no time.
func step(delta: float, distance: float) -> Result:
	if _phase == Phase.WINDING_UP:
		_left -= delta
		if _left > READY_EPSILON:
			return Result.NONE
		_phase = Phase.RECOVERING
		_left += recovery
		return Result.BITE if in_reach(distance) else Result.WHIFF
	if _phase == Phase.RECOVERING:
		_left -= delta
		if _left > READY_EPSILON:
			return Result.NONE
		_phase = Phase.READY
	if in_reach(distance):
		_phase = Phase.WINDING_UP
		_left = wind_up
	return Result.NONE


## Breaks a wind-up in progress into a full recovery. False (and no change) when not winding up.
func cancel() -> bool:
	if _phase != Phase.WINDING_UP:
		return false
	_phase = Phase.RECOVERING
	_left = recovery
	return true
