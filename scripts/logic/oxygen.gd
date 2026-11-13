class_name Oxygen
extends RefCounted
## Blood oxygen 0..100. Supply scales with the healthy tissue fraction; consumption is constant.
## Defaults break even at two thirds healthy tissue: lose a third and the level falls.

const MAX_LEVEL := 100.0

var level := MAX_LEVEL
var supply_rate := 1.5
var consumption_rate := 1.0


func tick(delta: float, healthy_tissue_fraction: float) -> void:
	var fraction := clampf(healthy_tissue_fraction, 0.0, 1.0)
	level = clampf(level + (supply_rate * fraction - consumption_rate) * delta, 0.0, MAX_LEVEL)


func is_depleted() -> bool:
	return level <= 0.0
