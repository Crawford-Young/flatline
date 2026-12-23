class_name Hypoxia
extends RefCounted
## How far gone the lung looks: `loss` runs from 0 (healthy) to 1 (all but dead). It falls in clear
## steps as the oxygen crosses each of STEP_LEVELS, with a short ease so a step reads as a change and
## not as a flicker. Looks only: no rule of the run reads it.

const STEP_LEVELS: Array[float] = [75.0, 50.0, 25.0, 10.0]  ## oxygen at or below each takes one more step
const STEP_TIME := 0.8  ## s one step takes to show
const WALL_DRAIN := 0.9  ## part of its colour the chamber has lost at full loss
const WALL_DARKEN := 0.5  ## and part of its light

var loss := 0.0


## Eases one tick towards the look of `level`.
func tick(delta: float, level: float) -> void:
	loss = move_toward(loss, loss_at(level), maxf(delta, 0.0) / (STEP_TIME * STEP_LEVELS.size()))


## 0 above the first step, 1 from the last one down.
static func loss_at(level: float) -> float:
	var steps := STEP_LEVELS.filter(func(at: float) -> bool: return level <= at).size()
	return float(steps) / STEP_LEVELS.size()


## A colour of the chamber at `amount` loss: greyer and darker.
static func drained(healthy: Color, amount: float) -> Color:
	var grey := healthy.get_luminance()
	var colour := healthy.lerp(Color(grey, grey, grey, healthy.a), WALL_DRAIN * amount)
	var light := 1.0 - WALL_DARKEN * amount
	return Color(colour.r * light, colour.g * light, colour.b * light, healthy.a)
