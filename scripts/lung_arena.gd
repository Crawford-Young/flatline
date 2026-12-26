class_name LungArena
extends Node3D
## Greybox alveolar sac. Scatters the static reference motes through the chamber at load so
## speed and direction read while swimming. Swimmers collide with the drawn triangle mesh, which they
## slide along cleanly, but a ray can slip through its seams. So the walls are built a second time as
## solid convex pieces (WallShell) on the ray_shell layer, for rays only: a body can jam between
## that many pieces.
## As the lung dies, show_loss() darkens and greys the walls, the backdrop and the haze. The lights stay
## up, so whatever lives in the chamber stands out all the more, and the pillars and blobs get a faint
## bright outline, so a swimmer still sees them against the dark wall.

const MOTE_COUNT := 900
const MOTE_RADIUS := 28.0  ## m; inside the 30 m chamber wall
const MOTE_SEED := 1

const SHELL_THICKNESS := 0.05  ## m; thicker pieces stick out through the thin lips of the pockets

## The healthy colours. The materials and the environment are this instance's own, so a restart starts
## from these again.
var _wall_colours := {}  # ShaderMaterial -> { shader parameter: Color }
var _backdrop: Color
var _haze: Color

@onready var _sac: CSGCombiner3D = $Sac
@onready var _shell: StaticBody3D = $Shell
@onready var _motes: MultiMeshInstance3D = $Motes
@onready var _environment: Environment = ($WorldEnvironment as WorldEnvironment).environment


func _ready() -> void:
	remember_healthy()
	_build_shell.call_deferred()  # the CSG builds its mesh deferred, queued ahead of this
	var points := MoteField.scatter(MOTE_COUNT, MOTE_RADIUS, MOTE_SEED)
	var field := _motes.multimesh
	field.instance_count = points.size()
	for i in points.size():
		field.set_instance_transform(i, Transform3D(Basis.IDENTITY, points[i]))


## Takes the colours the chamber has now for the healthy ones. Call it after giving it others.
func remember_healthy() -> void:
	_backdrop = _environment.background_color
	_haze = _environment.fog_light_color
	_wall_colours.clear()
	for shape in _sac.get_children():
		var material := shape.get("material") as ShaderMaterial
		if not _wall_colours.has(material):
			_wall_colours[material] = {
				"base_color": material.get_shader_parameter("base_color"),
				"line_color": material.get_shader_parameter("line_color")}


## Shows the chamber at `loss` (see Hypoxia): 0 healthy, 1 dying.
func show_loss(loss: float) -> void:
	_environment.background_color = Hypoxia.drained(_backdrop, loss)
	_environment.fog_light_color = Hypoxia.drained(_haze, loss)
	for material: ShaderMaterial in _wall_colours:
		material.set_shader_parameter("loss", loss)
		for parameter: String in _wall_colours[material]:
			material.set_shader_parameter(parameter, Hypoxia.drained(_wall_colours[material][parameter], loss))


func _build_shell() -> void:
	for piece in WallShell.pieces(_sac.bake_static_mesh().get_faces(), SHELL_THICKNESS):
		var shape := ConvexPolygonShape3D.new()
		shape.points = piece
		var owner_id := _shell.create_shape_owner(_shell)
		_shell.shape_owner_add_shape(owner_id, shape)
