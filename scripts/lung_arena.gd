extends Node3D
## Greybox alveolar sac. Scatters the static reference motes through the chamber at load so
## speed and direction read while swimming.

const MOTE_COUNT := 900
const MOTE_RADIUS := 28.0  ## m; inside the 30 m chamber wall
const MOTE_SEED := 1

@onready var _motes: MultiMeshInstance3D = $Motes


func _ready() -> void:
	var points := MoteField.scatter(MOTE_COUNT, MOTE_RADIUS, MOTE_SEED)
	var field := _motes.multimesh
	field.instance_count = points.size()
	for i in points.size():
		field.set_instance_transform(i, Transform3D(Basis.IDENTITY, points[i]))
