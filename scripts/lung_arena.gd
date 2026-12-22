extends Node3D
## Greybox alveolar sac. Scatters the static reference motes through the chamber at load so
## speed and direction read while swimming. Swimmers collide with the drawn triangle mesh, which they
## slide along cleanly, but a ray can slip through its seams. So the walls are built a second time as
## solid convex pieces (WallShell) on the ray_shell layer, for rays only: a body can jam between
## that many pieces.

const MOTE_COUNT := 900
const MOTE_RADIUS := 28.0  ## m; inside the 30 m chamber wall
const MOTE_SEED := 1

const SHELL_THICKNESS := 0.05  ## m; thicker pieces stick out through the thin lips of the pockets

@onready var _sac: CSGCombiner3D = $Sac
@onready var _shell: StaticBody3D = $Shell
@onready var _motes: MultiMeshInstance3D = $Motes


func _ready() -> void:
	_build_shell.call_deferred()  # the CSG builds its mesh deferred, queued ahead of this
	var points := MoteField.scatter(MOTE_COUNT, MOTE_RADIUS, MOTE_SEED)
	var field := _motes.multimesh
	field.instance_count = points.size()
	for i in points.size():
		field.set_instance_transform(i, Transform3D(Basis.IDENTITY, points[i]))


func _build_shell() -> void:
	for piece in WallShell.pieces(_sac.bake_static_mesh().get_faces(), SHELL_THICKNESS):
		var shape := ConvexPolygonShape3D.new()
		shape.points = piece
		var owner_id := _shell.create_shape_owner(_shell)
		_shell.shape_owner_add_shape(owner_id, shape)
