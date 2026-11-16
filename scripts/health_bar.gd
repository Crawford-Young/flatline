class_name HealthBar
extends Node3D
## A bacterium's health bar, always shown: a bright fill over a dark, slightly larger back, unshaded
## so it reads against the greybox in any light. It turns to the camera's orientation every frame
## (screen-aligned), and the fill shrinks toward its left end as the health falls.

const WIDTH := 1.0  ## m; the Fill quad's width at full health
const MIN_SCALE := 0.001  ## the fill never scales to exactly zero (a singular basis)

var fraction := 1.0

@onready var _fill: MeshInstance3D = $Fill


func set_fraction(value: float) -> void:
	fraction = clampf(value, 0.0, 1.0)
	_fill.scale.x = maxf(fraction, MIN_SCALE)
	_fill.position.x = -WIDTH * (1.0 - fraction) / 2.0


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		global_basis = camera.global_basis
