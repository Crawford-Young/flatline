class_name MeleeAttack
extends RefCounted
## Bite timing for a melee enemy: the first bite lands as soon as the victim is in reach, then
## no faster than one per interval while it stays there. Leaving reach does not reset the interval.

## Absorbs float drift so a bite that is due is not held one more tick.
const READY_EPSILON := 0.00001

## Damage per bite (hit points).
var damage: float
## Gap between bites (s).
var interval: float
## Greatest distance a bite lands at (m), centre to the victim's position.
var reach: float

var _cooldown := 0.0


func _init(bite_damage: float, seconds: float, reach_m: float) -> void:
	damage = bite_damage
	interval = seconds
	reach = reach_m


## Like Weapon: the tick that crosses zero keeps its overshoot (negative) so a bite on it carries
## the remainder; an idle attack drops it on the next tick, so idle time never shortens a gap.
func tick(delta: float) -> void:
	if _cooldown > READY_EPSILON:
		_cooldown -= delta
	else:
		_cooldown = 0.0


func in_reach(distance: float) -> bool:
	return distance <= reach


## True when a bite lands now: the victim is in reach and the interval has passed.
func try_attack(distance: float) -> bool:
	if not in_reach(distance) or _cooldown > READY_EPSILON:
		return false
	_cooldown += interval
	return true
