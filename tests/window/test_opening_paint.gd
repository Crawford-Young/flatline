extends GutTest
## What only shows once pixels are drawn: `just test-paint` runs this in a window, since headless nothing is painted.

const MAIN := preload("res://scenes/main.tscn")
const FILE := "user://test_opening_paint"

var window: SubViewport  ## the real one has GUT's own panel in it
var main: Node
var guide: OpeningGuide


func before_each() -> void:
	FirstRun.file = FILE
	FirstRun.over = false
	window = SubViewport.new()
	window.size = Vector2i(1280, 720)
	window.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(window)
	main = MAIN.instantiate()
	window.add_child(main)
	main.wave_director.initial_delay = 100000.0
	main.wave_director.reset()
	guide = main.get_node("OpeningGuide")
	guide.set_physics_process(false)
	guide._on_bitten(main.get_node("Tissue").get_child(0))
	guide.opening.step = Opening.Step.TISSUE


func after_each() -> void:
	if FileAccess.file_exists(FILE):
		DirAccess.remove_absolute(FILE)


## The window's picture once the mark for something at `place` (as the camera sees it) is drawn.
func _picture(place: Vector3) -> Image:
	guide.place = window.get_camera_3d().global_transform * place
	await wait_process_frames(3)
	await RenderingServer.frame_post_draw
	return window.get_texture().get_image()


func _is_marked(picture: Image, at: Vector2) -> bool:
	var color := picture.get_pixelv(Vector2i(at))
	return Vector3(color.r, color.g, color.b).distance_to(
		Vector3(OpeningGuide.COLOR.r, OpeningGuide.COLOR.g, OpeningGuide.COLOR.b)) < 0.15


func _is_dark(picture: Image, at: Vector2) -> bool:
	return picture.get_pixelv(Vector2i(at)).get_luminance() < 0.12


func test_the_ring_is_painted() -> void:
	var picture := await _picture(Vector3(4.0, 1.0, -15.0))
	var mark: Dictionary = guide.drawn
	for i in 8:
		assert_true(_is_marked(picture, mark.at + Vector2.from_angle(TAU * i / 8.0) * mark.ring), "point %d" % i)
		assert_true(_is_dark(picture, mark.at + Vector2.from_angle(TAU * i / 8.0) * (mark.ring + 3.0)), "edge %d" % i)
	assert_false(_is_marked(picture, mark.at), "it is open")


func test_nothing_is_painted_without_a_mark() -> void:
	guide.opening.step = Opening.Step.SWIM
	await _picture(Vector3(0.0, 0.0, -15.0))
	assert_eq(guide.drawn, {})
	assert_eq(get_errors().size(), 0, "nor tried")


func test_the_arrow_is_painted_and_its_tip_is_the_way() -> void:
	for side: float in [-1.0, 1.0]:
		var picture := await _picture(Vector3(20.0 * side, 3.0, 5.0))
		var mark: Dictionary = guide.drawn
		var along: Vector2 = mark.turn * OpeningGuide.ARROW_SIZE
		assert_gt(along.x * side, 0.0)
		assert_true(_is_marked(picture, mark.at))
		assert_true(_is_dark(picture, mark.at - along - mark.turn * 2.0), "a dark edge")
		for across: Vector2 in [along.orthogonal(), -along.orthogonal()]:
			assert_true(_is_marked(picture, mark.at - along * 0.6 + across * 0.45), "wide at the back")
			assert_false(_is_marked(picture, mark.at + along * 0.6 + across * 0.45), "narrow at the front")
