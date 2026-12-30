class_name OpeningGuide
extends CanvasLayer
## Shows a new player's first run what it is about, while it goes on: one line at a time at the bottom of the
## screen (Opening picks it, RunText has the words), with a yellow mark at the tissue first bitten and at the oxygen bar when
## it first falls. main.gd adds it to a first run only; H hides it for good. It draws under the crosshair and the
## run HUD, takes no mouse, and changes nothing in the game.

const COLOR := Color(1.0, 0.88, 0.1)
const OUTLINE := Color(0.0, 0.0, 0.0, 0.85)
const DONE_COLOR := Color(0.55, 1.0, 0.65)
const TEXT_SIZE := 22
const SKIP_SIZE := 15
const WIDTH := 700.0  ## px, of the text
const FULL_HEIGHT := 720.0  ## px; a lower window gets a smaller panel, or it would reach the crosshair
const MARGIN := 40.0  ## px under the panel, where the ride probe says at first where it saves
const RING_RADIUS := 1.9  ## m round a tissue unit's middle: its dome is 1.3
const RING_MIN := 26.0  ## px
const RING_CLEAR := 60.0  ## px of a ring that must be clear of the text and the HUD, or an arrow takes its place
const ARROW_REACH := 0.23  ## of the window's height, from its middle: clear of the crosshair and of the panel
const ARROW_SIZE := 18.0  ## px
const EDGE := 24.0  ## px; a place nearer the window's edge than this gets an arrow
const SIGHT := 45.0  ## m in which a bacterium in view counts as seen
const LOW_ROUNDS := 8  ## of the 20
const FALLING := 99.0  ## oxygen; it starts at 100 and only falls when too much tissue is gone

var opening := Opening.new()
var place := Vector3.ZERO  ## where tissue was first bitten
var drawn := {}  ## the pointer on the screen now
var panel := PanelContainer.new()
var line := Label.new()
var skip_line := Label.new()

var _game: Node
var _player: Player
var _canvas := Control.new()
var _bitten: Tissue  ## the first one


## `game` is the main.tscn it is a child of.
func watch(game: Node) -> void:
	_game = game
	_player = game.get_node("Player")
	_player.fired.connect(func(_origin: Vector3, _direction: Vector3) -> void: opening.did(Opening.Step.SHOOT))
	_player.dashed.connect(func(_origin: Vector3, _direction: Vector3) -> void: opening.did(Opening.Step.DASH))
	_player.reload_started.connect(_on_reload_started)
	for tissue: Tissue in game.get_node("Tissue").get_children():
		tissue.bitten.connect(_on_bitten.bind(tissue))
	game.run_ended.connect(func(_reason: RunState.EndReason, _time: float) -> void: _skip())


func _ready() -> void:
	layer = 0
	process_priority = 10  # after the camera has moved
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_pointer)
	add_child(_canvas)
	_build_panel()
	get_viewport().size_changed.connect(_fit)
	_fit()
	show_step()


func _physics_process(delta: float) -> void:
	if _player.wish_dir != Vector3.ZERO:
		opening.swam(delta)
	opening.tick(delta, _due())
	if opening.is_taught():
		FirstRun.finish()
	show_step()


func _process(_delta: float) -> void:
	_canvas.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"skip_opening") and not opening.is_over():
		get_viewport().set_input_as_handled()
		_skip()


func show_step() -> void:
	panel.visible = opening.step != Opening.Step.NONE
	line.text = RunText.opening(opening.step)
	line.modulate = DONE_COLOR if opening.is_done() else Color.WHITE


## The mark on the screen, in window pixels: {at, and either ring (its radius) or turn (the arrow's way)}, or empty.
func pointer() -> Dictionary:
	if opening.step == Opening.Step.OXYGEN:
		return _beside_the_oxygen()
	var camera := get_viewport().get_camera_3d()
	var is_eaten := _bitten == null or _bitten.health_fraction() <= 0.0
	if opening.step != Opening.Step.TISSUE or is_eaten or camera == null:
		return {}
	var window := _canvas.get_rect()
	var local := camera.global_transform.affine_inverse() * place
	if local.z < 0.0:
		var at := camera.unproject_position(place)
		var pixels_per_metre := window.size.y / 2.0 / tan(deg_to_rad(camera.fov) / 2.0) / -local.z
		var ring := maxf(RING_RADIUS * pixels_per_metre, RING_MIN)
		if window.grow(-EDGE).has_point(at) and not _is_covered(at, minf(ring, RING_CLEAR)):
			return {"at": at, "ring": ring}
	var turn := Vector2(local.x, -local.y).normalized()
	if local.z >= 0.0:
		# Behind: the way is round, by as much as it is to the side and back. Straight behind goes either way.
		var round_by := Vector2(local.x, local.z).length()
		turn = Vector2(-round_by if local.x < 0.0 else round_by, -local.y).normalized()
	return {"at": window.get_center() + turn * ARROW_REACH * window.size.y, "turn": turn}


func _due() -> Array[Opening.Step]:
	var due: Array[Opening.Step] = []
	if _bitten != null:
		due.append(Opening.Step.TISSUE)
	if _game.oxygen_level() < FALLING:
		due.append(Opening.Step.OXYGEN)
	if _player.weapon.rounds_left() <= LOW_ROUNDS and not _player.weapon.is_reloading():
		due.append(Opening.Step.RELOAD)
	for bacterium: Node3D in _game.get_node("Bacteria").get_children():
		if _is_seen(bacterium.global_position):
			due.append(Opening.Step.SHOOT)
		if bacterium.global_position.distance_to(_player.global_position) < _game.AGGRO_RADIUS:
			due.append(Opening.Step.DASH)
	return due


func _is_seen(at: Vector3) -> bool:
	var camera := get_viewport().get_camera_3d()
	return camera != null and camera.global_position.distance_to(at) < SIGHT and camera.is_position_in_frustum(at)


## Whether the text or the HUD lies over the screen within `reach` px of `at`.
func _is_covered(at: Vector2, reach: float) -> bool:
	for over: Control in [panel, _game.get_node("RunHud/Panel")]:
		if over.get_global_rect().grow(reach).has_point(at):
			return true
	return false


func _beside_the_oxygen() -> Dictionary:
	var hud: Control = _game.get_node("RunHud/Panel")
	var bar: Control = _game.get_node("RunHud/Panel/Rows/OxygenBar")
	return {
		"at": Vector2(hud.get_global_rect().end.x + ARROW_SIZE * 2.0, bar.get_global_rect().get_center().y),
		"turn": Vector2.LEFT}


func _skip() -> void:
	opening.skip()
	FirstRun.finish()
	show_step()


func _on_bitten(tissue: Tissue) -> void:
	if _bitten == null:
		_bitten = tissue
		place = tissue.global_position


func _on_reload_started(manual: bool) -> void:
	if manual:
		opening.did(Opening.Step.RELOAD)
	else:
		opening.drop(Opening.Step.RELOAD)  # R does nothing now


func _draw_pointer() -> void:
	var mark := pointer()
	drawn = mark
	if mark.has("ring"):
		_canvas.draw_arc(mark.at, mark.ring, 0.0, TAU, 48, OUTLINE, 7.0, true)
		_canvas.draw_arc(mark.at, mark.ring, 0.0, TAU, 48, COLOR, 4.0, true)
	elif mark.has("turn"):
		_canvas.draw_colored_polygon(_arrow(mark, ARROW_SIZE + 4.0), OUTLINE)
		_canvas.draw_colored_polygon(_arrow(mark, ARROW_SIZE), COLOR)


func _arrow(mark: Dictionary, size: float) -> PackedVector2Array:
	var along: Vector2 = mark.turn * size
	var across := along.orthogonal() * 0.65
	return [mark.at + along * 1.3, mark.at - along + across, mark.at - along - across]


func _build_panel() -> void:
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.02, 0.02, 0.04, 0.75)
	back.set_corner_radius_all(6)
	back.set_content_margin_all(10.0)
	panel.add_theme_stylebox_override("panel", back)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	panel.offset_top = -MARGIN
	panel.offset_bottom = -MARGIN
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(panel)
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(rows)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	skip_line.text = RunText.OPENING_SKIP
	skip_line.modulate.a = 0.75
	for label: Label in [line, skip_line]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 4)
		rows.add_child(label)


func _fit() -> void:
	var window := get_viewport().get_visible_rect().size
	var size := minf(window.y / FULL_HEIGHT, 1.0)
	line.custom_minimum_size.x = minf(WIDTH * size, window.x - 40.0)
	line.add_theme_font_size_override("font_size", roundi(TEXT_SIZE * size))
	skip_line.add_theme_font_size_override("font_size", roundi(SKIP_SIZE * size))
