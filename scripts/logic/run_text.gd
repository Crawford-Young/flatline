class_name RunText
extends RefCounted
## The words and numbers the run HUD and the end screen show, kept node-free so the wording is
## pinned in tests.

const TENTH_SLACK := 0.0001  ## tenths; absorbs float drift (2.3 s is 22.999... tenths) without rounding up


## m:ss.s, cut (not rounded) to the tenth: the clock never shows a time not yet reached.
static func clock(seconds: float) -> String:
	var tenths := floori(maxf(seconds, 0.0) * 10.0 + TENTH_SLACK)
	return "%d:%02d.%d" % [floori(tenths / 600.0), floori((tenths % 600) / 10.0), tenths % 10]


## Whole points, rounded up so a value only reads 0 once it is really gone.
static func points(value: float) -> String:
	return str(ceili(maxf(value, 0.0)))


static func health(value: float) -> String:
	return "Health %s" % points(value)


static func oxygen(value: float) -> String:
	return "Oxygen %s" % points(value)


static func wave(number: int) -> String:
	return "Wave %d" % number


static func time(seconds: float) -> String:
	return "Time %s" % clock(seconds)


## Rounds left out of the magazine; the running reload instead while there is one.
static func ammo(rounds: int, magazine: int, reloading: bool) -> String:
	return "Reloading" if reloading else "%d / %d" % [rounds, magazine]


static func end_reason(reason: RunState.EndReason) -> String:
	match reason:
		RunState.EndReason.PLAYER_DEAD:
			return "You died"
		RunState.EndReason.HYPOXIA:
			return "Respiratory failure: blood oxygen too low"
	return ""
