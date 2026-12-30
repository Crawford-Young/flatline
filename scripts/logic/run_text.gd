class_name RunText
extends RefCounted
## The words and numbers the run HUD, the first run's opening and the end screen show, kept node-free so the wording is
## pinned in tests.

const OPENING_SKIP := "H: hide these tips"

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
			return "You ran out of oxygen"
	return ""


## What killed the run. `eaten` is the share of the tissue units that are dead.
static func end_cause(reason: RunState.EndReason, eaten: float) -> String:
	if reason == RunState.EndReason.HYPOXIA:
		return "Bacteria ate %d%% of the lung tissue, and the tissue makes your oxygen." % floori(eaten * 100.0)
	if reason == RunState.EndReason.PLAYER_DEAD:
		if eaten >= 1.0:
			return "Bacteria ate all of the lung tissue, then came for you."
		return "Bacteria bit you until your health was gone."
	return ""


## One thing to try next time: the first of these that the run, or its player, went without.
static func end_tip(reason: RunState.EndReason, eaten: float, has_fired: bool, has_dashed: bool) -> String:
	if reason == RunState.EndReason.NONE:
		return ""
	if not has_fired:
		return "Next time: hold the left mouse button to shoot the bacteria."
	if reason == RunState.EndReason.PLAYER_DEAD and eaten < 1.0:
		return "Next time: when a bacterium near you turns amber, dash away (Left Shift). It is about to bite."
	if not has_dashed:
		return "Next time: dash (Left Shift) to reach the tissue being eaten sooner."
	return "Next time: go to the tissue being eaten first, even when other bacteria are closer."


static func opening(step: Opening.Step) -> String:
	match step:
		Opening.Step.GOAL:
			return "You are a white blood cell. Keep the bacteria off the lung tissue."
		Opening.Step.SWIM:
			return "Swim with W A S D, toward where you look.\nSpace goes up, Ctrl goes down."
		Opening.Step.SHOOT:
			return "Shoot bacteria with the left mouse button. Hold it to keep firing."
		Opening.Step.DASH:
			return "Dash with Left Shift: away from a bite, or to far tissue faster."
		Opening.Step.RELOAD:
			return "Reload with R. An empty gun reloads by itself."
		Opening.Step.TISSUE:
			return "Bacteria are eating lung tissue, at the yellow mark.\n" + \
				"Tissue makes your oxygen. When that is gone, the run is over."
		Opening.Step.OXYGEN:
			return "Your oxygen is falling: too much tissue has been eaten.\nSave what is left: the more is eaten, the faster it falls."
	return ""
