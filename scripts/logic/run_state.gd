class_name RunState
extends RefCounted
## One run: survival time, kills, and why it ended. The first end reason wins.

enum EndReason { NONE, PLAYER_DEAD, HYPOXIA }

var elapsed := 0.0
var kills := 0
var end_reason := EndReason.NONE


func is_ended() -> bool:
	return end_reason != EndReason.NONE


func tick(delta: float) -> void:
	if not is_ended():
		elapsed += delta


func add_kill() -> void:
	if not is_ended():
		kills += 1


## Returns true only for the call that ended the run.
func end(reason: EndReason) -> bool:
	if is_ended() or reason == EndReason.NONE:
		return false
	end_reason = reason
	return true


## Final score: survival time in seconds.
func score() -> float:
	return elapsed
