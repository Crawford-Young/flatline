class_name DamagePopup
extends RefCounted
## A floating damage number's motion: it rises RISE metres, easing out, and fades linearly to
## nothing over DURATION seconds from the hit (a FadeTimer).

const DURATION := 0.6  ## s from the hit until it has faded out
const RISE := 1.0  ## m it climbs over that time

var _fade := FadeTimer.new(DURATION)


func _init() -> void:
	_fade.trigger()


func tick(delta: float) -> void:
	_fade.tick(delta)


## m above where it was spawned: 1 - s^2 of the rise, fast at first and settling at the top.
func height() -> float:
	var strength := _fade.strength()
	return RISE * (1.0 - strength * strength)


func alpha() -> float:
	return _fade.strength()


func is_done() -> bool:
	return not _fade.is_active()
