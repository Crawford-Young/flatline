class_name BiteMarks
extends CanvasLayer
## Shows which tissue is being bitten: a yellow ring round each such unit in view, through whatever is in front of
## it, and for one out of view an arrow round the middle of the screen, on the side to turn to.

const COLOR := Color(1.0, 0.88, 0.1)
const OUTLINE := Color(0.0, 0.0, 0.0, 0.85)
const RING_RADIUS := 1.9  ## m round the unit's middle: its dome is 1.3
const RING_MIN := 20.0  ## px, for one far away
const ARROW_REACH := 0.36  ## of the window's height, from its middle: clear of the crosshair, and at 16:9 of the HUD's corner
const ARROW_SIZE := 16.0  ## px
const EDGE := 24.0  ## px; a unit nearer the window's edge than this gets an arrow

var watch := BiteWatch.new()
var arrow_reach := ARROW_REACH  ## the OpeningGuide draws them in, clear of its line

var _tissues: Array[Tissue] = []
var _canvas := Control.new()


## `tissues` by unit index.
func setup(tissues: Array[Tissue]) -> void:
	_tissues = tissues
	for tissue in tissues:
		tissue.bitten.connect(_on_bitten.bind(tissue))


func _ready() -> void:
	layer = 1
	process_priority = 10  # after the camera has moved
	_canvas.name = "Canvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_marks)
	add_child(_canvas)


func _physics_process(delta: float) -> void:
	watch.tick(delta)


func _process(_delta: float) -> void:
	_canvas.queue_redraw()


func _on_bitten(tissue: Tissue) -> void:
	if tissue.health_fraction() > 0.0:
		watch.bitten(tissue.index)
	else:
		watch.forget(tissue.index)


## Where each mark goes, in window pixels: {unit, at, and either ring (its radius) or turn (the arrow's way)}.
func marks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return out
	var window := _canvas.get_rect()
	for unit in watch.units():
		var place := _tissues[unit].global_position
		var local := camera.global_transform.affine_inverse() * place
		var at := camera.unproject_position(place) if local.z < 0.0 else Vector2.INF
		if window.grow(-EDGE).has_point(at):
			var scale_at := window.size.y / 2.0 / tan(deg_to_rad(camera.fov) / 2.0) / -local.z
			out.append({"unit": unit, "at": at, "ring": maxf(RING_RADIUS * scale_at, RING_MIN)})
			continue
		var turn := Vector2(local.x, -local.y).normalized()
		if turn == Vector2.ZERO:
			turn = Vector2.RIGHT  # straight behind: either way round
		out.append({"unit": unit, "at": window.get_center() + turn * arrow_reach * window.size.y, "turn": turn})
	return out


func _draw_marks() -> void:
	for mark in marks():
		if mark.has("ring"):
			_canvas.draw_arc(mark.at, mark.ring, 0.0, TAU, 48, OUTLINE, 6.0, true)
			_canvas.draw_arc(mark.at, mark.ring, 0.0, TAU, 48, COLOR, 3.0, true)
		else:
			_canvas.draw_colored_polygon(_arrow(mark, ARROW_SIZE + 4.0), OUTLINE)
			_canvas.draw_colored_polygon(_arrow(mark, ARROW_SIZE), COLOR)


func _arrow(mark: Dictionary, size: float) -> PackedVector2Array:
	var along: Vector2 = mark.turn * size
	var across := along.orthogonal() * 0.65
	return [mark.at + along * 1.3, mark.at - along + across, mark.at - along - across]
