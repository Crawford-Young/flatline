class_name Tissue
extends Node3D
## One alveolus on the chamber wall: a greybox dome standing for one unit of the TissueField its
## owner passes to setup. Bacteria bite it through apply_damage, aiming at its bite point, which sits
## BITE_OFFSET in front of the dome (along local -Z) in open chamber space. Living tissue glows red
## and turns pale as it is eaten; dead tissue is pale grey, unlit and collapsed into the wall. It has
## no collision: shots, the camera arm and bacteria pass through to the wall behind.

signal bitten  ## after the bite has counted

const BITE_OFFSET := 1.2  ## m in front of the dome centre (local -Z) a bacterium is sent to
const ALIVE_COLOR := Color(0.95, 0.12, 0.2)  ## full health: bright arterial red
const DEAD_COLOR := Color(0.8, 0.76, 0.7)  ## dead: pale grey, apart from the wall in a healthy or dying lung
const ALIVE_GLOW := 0.8  ## emission energy at full health
const ALIVE_DEPTH := 0.5  ## visual scale along the wall normal while alive (a dome)
const DEAD_DEPTH := 0.15  ## and once dead (sunk flat into the wall)

var field: TissueField
var index := -1

var _material: StandardMaterial3D

@onready var _visual: MeshInstance3D = $Visual


## Binds this node to unit `unit_index` of `tissue_field`. Call before adding it to the tree.
func setup(tissue_field: TissueField, unit_index: int) -> void:
	field = tissue_field
	index = unit_index


func _ready() -> void:
	wear_skin()


## Takes its surface from the drawn shape's material: its own copy, so one unit's state does not repaint
## every instance sharing that material. Call it again after giving the shape another.
func wear_skin() -> void:
	_visual.material_override = null
	_material = _visual.get_active_material(0).duplicate()
	_visual.material_override = _material
	show_health()


func apply_damage(amount: float, _direction := Vector3.ZERO) -> void:
	if field == null:
		return
	field.damage(index, amount)
	show_health()
	bitten.emit()


## Health left in its unit, 0..1 (0 when not bound to a field).
func health_fraction() -> float:
	if field == null:
		return 0.0
	var unit := field.health_of(index)
	return unit.current / unit.max_health


func bite_point() -> Vector3:
	return global_transform * (Vector3.FORWARD * BITE_OFFSET)


func show_health() -> void:
	var fraction := health_fraction()
	_material.albedo_color = DEAD_COLOR.lerp(ALIVE_COLOR, fraction)
	_material.emission = ALIVE_COLOR
	_material.emission_energy_multiplier = ALIVE_GLOW * fraction
	var scale_z := DEAD_DEPTH if fraction <= 0.0 else ALIVE_DEPTH
	_visual.scale = Vector3(1.0, 1.0, scale_z)
