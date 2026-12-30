extends GutTest
## OpeningGuide in the real game: what brings each line up and takes it away, where it draws, and that a
## second run has none. Which line goes before which is in test_opening.

const MAIN := preload("res://scenes/main.tscn")
const BACTERIUM := preload("res://scenes/bacterium.tscn")
const WINDOW := Vector2i(1280, 720)
const FILE := "user://test_opening_guide"
const NEVER := 100000.0  ## s

var window: SubViewport
var main: Node3D
var tick := 1.0 / 60.0

var _file := FirstRun.file
var _over := FirstRun.over


func before_each() -> void:
	tick = 1.0 / Engine.physics_ticks_per_second
	FirstRun.file = FILE
	FirstRun.over = false
	window = SubViewport.new()
	window.size = WINDOW
	add_child_autofree(window)
	_launch()


func after_each() -> void:
	if FileAccess.file_exists(FILE):
		DirAccess.remove_absolute(FILE)
	FirstRun.file = _file
	FirstRun.over = _over


## Holds the waves and the game's own ticks: these tests place what they need.
func _launch() -> void:
	if is_instance_valid(main):
		main.free()
	main = MAIN.instantiate()
	window.add_child(main)
	main.wave_director.initial_delay = NEVER
	main.wave_director.reset()
	main.set_physics_process(false)
	_player().set_physics_process(false)
	if _guide() != null:
		_guide().set_physics_process(false)


func _guide() -> OpeningGuide:
	return main.get_node_or_null("OpeningGuide")


func _player() -> Player:
	return main.get_node("Player")


func _tissue(index: int) -> Tissue:
	return main.get_node("Tissue").get_child(index)


func _wait(seconds: float) -> void:
	for i in ceili(seconds / tick):
		_guide()._physics_process(tick)


## Past the goal and the swim line.
func _get_going() -> void:
	_wait(Opening.SHOWN[Opening.Step.GOAL] + Opening.SHOWN[Opening.Step.SWIM] + 3.0 * Opening.GAP)
	assert_eq(_step(), Opening.Step.NONE)


func _step() -> Opening.Step:
	return _guide().opening.step


## `along` m ahead of the camera.
func _bacterium_ahead(along: float) -> Bacterium:
	var bacterium: Bacterium = BACTERIUM.instantiate()
	main.get_node("Bacteria").add_child(bacterium)
	bacterium.set_physics_process(false)
	var camera := window.get_camera_3d()
	bacterium.global_position = camera.global_position - camera.global_basis.z * along
	return bacterium


func _press_h() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_H
	key.pressed = true
	window.push_input(key)


func test_the_first_run_opens_with_the_goal() -> void:
	assert_not_null(_guide())
	_wait(tick)
	assert_true(_guide().panel.visible)
	assert_eq(_guide().line.text, RunText.opening(Opening.Step.GOAL))
	assert_eq(_guide().skip_line.text, RunText.OPENING_SKIP)


func test_swimming_takes_the_swim_line_away() -> void:
	_wait(Opening.SHOWN[Opening.Step.GOAL] + 2.0 * Opening.GAP)
	assert_eq(_step(), Opening.Step.SWIM)
	_wait(1.0)
	assert_false(_guide().opening.is_done(), "nobody is swimming")
	_player().wish_dir = Vector3.FORWARD
	_wait(Opening.SWIM_TIME + Opening.DONE_TIME + 2.0 * tick)
	assert_eq(_step(), Opening.Step.NONE)
	assert_false(_guide().panel.visible)


func test_a_bacterium_in_view_brings_up_shooting_and_a_shot_takes_it_away() -> void:
	_get_going()
	_bacterium_ahead(-20.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.NONE, "behind the player")
	_bacterium_ahead(20.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.SHOOT)
	_player().fired.emit(Vector3.ZERO, Vector3.FORWARD)
	assert_true(_guide().opening.is_done())


func test_a_bacterium_that_comes_for_the_player_brings_up_dashing_and_a_dash_takes_it_away() -> void:
	_guide().opening.did(Opening.Step.SHOOT)
	_get_going()
	var bacterium := _bacterium_ahead(20.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.NONE, "too far to bite")
	bacterium.global_position = _player().global_position + Vector3(main.AGGRO_RADIUS - 1.0, 0.0, 0.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.DASH)
	_player().dashed.emit(Vector3.ZERO, Vector3.FORWARD)
	assert_true(_guide().opening.is_done())


func test_a_magazine_running_low_brings_up_reloading_and_only_the_key_takes_it_away() -> void:
	_get_going()
	var weapon := _player().weapon
	while weapon.rounds_left() > OpeningGuide.LOW_ROUNDS:
		assert_eq(_step(), Opening.Step.NONE)
		weapon.try_fire()
		weapon.tick(1.0)
		_wait(tick)
	assert_eq(_step(), Opening.Step.RELOAD)
	_player().reload_started.emit(false)
	assert_false(_guide().opening.is_done(), "an empty magazine reloaded by itself")
	_player().reload_started.emit(true)
	assert_true(_guide().opening.is_done())


func test_the_first_bite_on_tissue_is_explained_and_pointed_at() -> void:
	_get_going()
	assert_true(_guide().pointer().is_empty())
	_tissue(3).apply_damage(1.0)
	_tissue(5).apply_damage(1.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.TISSUE)
	assert_eq(_guide().place, _tissue(3).global_position, "the first one bitten")
	assert_false(_guide().pointer().is_empty())
	_wait(Opening.SHOWN[Opening.Step.TISSUE] + tick)
	assert_true(_guide().pointer().is_empty(), "gone with the line")
	_tissue(3).apply_damage(1.0)
	_wait(30.0)
	assert_true(_guide().pointer().is_empty(), "for good")


func test_the_pointer_is_a_ring_in_view_and_an_arrow_toward_it_otherwise() -> void:
	_get_going()
	_tissue(0).apply_damage(1.0)
	_wait(tick)
	var camera := window.get_camera_3d()
	var middle := Vector2(WINDOW) / 2.0
	_guide().place = camera.global_position - camera.global_basis.z * 20.0
	var mark := _guide().pointer()
	assert_true(mark.has("ring"))
	assert_almost_eq(mark.at, middle, Vector2.ONE)
	for side: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]:
		_guide().place = camera.global_position + camera.global_basis * (side * 20.0 + Vector3.FORWARD * 5.0)
		mark = _guide().pointer()
		assert_true(mark.has("turn"), "an arrow")
		assert_almost_eq(mark.turn, Vector2(side.x, -side.y), Vector2.ONE * 0.01)
		assert_gt(mark.at.distance_to(middle), 100.0, "clear of the crosshair")
		assert_true(Rect2(Vector2.ZERO, WINDOW).has_point(mark.at))


func test_the_arrow_to_a_place_behind_says_which_way_to_turn_round() -> void:
	_get_going()
	_tissue(0).apply_damage(1.0)
	_wait(tick)
	var camera := window.get_camera_3d()
	for side: float in [-1.0, 1.0]:
		_guide().place = camera.global_position + camera.global_basis * Vector3(side, 6.0, 15.0)
		var turn: Vector2 = _guide().pointer().turn
		assert_gt(turn.x * side, 0.9, "looking up would never bring it into view")


func test_a_place_behind_the_line_gets_an_arrow_that_shows() -> void:
	_get_going()
	_tissue(0).apply_damage(1.0)
	_wait(tick)
	await wait_process_frames(2)
	var camera := window.get_camera_3d()
	var panel := _guide().panel.get_global_rect()
	_guide().place = camera.project_position(panel.get_center(), 20.0)
	var mark := _guide().pointer()
	assert_true(mark.has("turn"), "a ring there would be hidden")
	assert_almost_eq(mark.turn, Vector2.DOWN, Vector2.ONE * 0.05)
	assert_false(panel.grow(OpeningGuide.ARROW_SIZE).has_point(mark.at))


func test_the_mark_is_drawn() -> void:
	_get_going()
	await wait_process_frames(2)
	assert_eq(_guide().drawn, {}, "nothing to point at")
	_tissue(0).apply_damage(1.0)
	_wait(tick)
	await wait_process_frames(2)
	assert_eq(_guide().drawn, _guide().pointer())
	assert_false(_guide().drawn.is_empty())
	_press_h()
	await wait_process_frames(2)
	assert_eq(_guide().drawn, {})


func test_falling_oxygen_is_explained_and_its_bar_pointed_at() -> void:
	_get_going()
	main.oxygen.level = OpeningGuide.FALLING - 0.1
	_wait(tick)
	assert_eq(_step(), Opening.Step.OXYGEN)
	await wait_process_frames(2)
	var hud: Control = main.get_node("RunHud/Panel")
	var bar: Control = main.get_node("RunHud/Panel/Rows/OxygenBar")
	var mark := _guide().pointer()
	assert_eq(mark.turn, Vector2.LEFT)
	assert_gt(mark.at.x, hud.get_global_rect().end.x, "beside the panel, not under it")
	assert_almost_eq(mark.at.y, bar.get_global_rect().get_center().y, 12.0)


func test_no_line_reaches_the_crosshair_the_hud_or_the_edge() -> void:
	for size: Vector2i in [WINDOW, Vector2i(1920, 1080), Vector2i(900, 700), Vector2i(1024, 576), Vector2i(640, 400)]:
		window.size = size
		for step: Opening.Step in Opening.SHOWN:
			_guide().opening.step = step
			_guide().show_step()
			await wait_process_frames(2)
			var panel := _guide().panel.get_global_rect()
			var what := "%s at %s" % [Opening.Step.find_key(step), size]
			assert_true(Rect2(Vector2.ZERO, size).encloses(panel), what + " is on the screen")
			assert_gt(panel.position.y, size.y / 2.0 + 40.0, what + " is under the crosshair")
			var hud: Control = main.get_node("RunHud/Panel")
			assert_false(panel.intersects(hud.get_global_rect()), what + " is clear of the HUD")


func test_the_text_is_big_enough_and_ignores_the_mouse() -> void:
	assert_gte(_guide().line.get_theme_font_size("font_size"), 20)
	for control: Control in _guide().find_children("*", "Control", true, false):
		assert_eq(control.mouse_filter, Control.MOUSE_FILTER_IGNORE, control.name)


func test_the_crosshair_and_the_hud_draw_over_it_and_it_over_the_failing_sight() -> void:
	assert_lt(_guide().layer, (main.get_node("Player/Hud") as CanvasLayer).layer)
	assert_lt(_guide().layer, (main.get_node("RunHud") as CanvasLayer).layer)
	var view: CanvasLayer = main.get_node("HypoxiaView")
	assert_eq(_guide().layer, view.layer)
	assert_gt(_guide().get_index(), view.get_index())


func test_h_hides_it_for_good() -> void:
	_wait(1.0)
	_press_h()
	assert_false(_guide().panel.visible)
	_tissue(0).apply_damage(1.0)
	_wait(20.0)
	assert_false(_guide().panel.visible)
	_launch()
	assert_null(_guide(), "nor in the next run")


func test_a_second_run_does_not_have_it() -> void:
	_get_going()
	_tissue(0).apply_damage(1.0)
	_wait(Opening.SHOWN[Opening.Step.TISSUE] + 2.0 * tick)
	_launch()
	assert_null(_guide())


func test_the_end_of_the_run_hides_it_and_counts_as_the_first_run() -> void:
	_wait(1.0)
	_player().apply_damage(Player.MAX_HEALTH)
	assert_false(_guide().panel.visible)
	_wait(1.0)
	assert_false(_guide().panel.visible)
	_launch()
	assert_null(_guide())


func test_a_run_left_before_anything_was_taught_does_not_count() -> void:
	_wait(1.0)
	_launch()
	assert_not_null(_guide())


func test_it_changes_nothing_in_the_game() -> void:
	_wait(1.0)
	assert_false(get_tree().paused)
	assert_eq(Engine.time_scale, 1.0)
	assert_eq(_player().process_mode, Node.PROCESS_MODE_INHERIT)


func test_rules_that_mark_every_bite_need_no_second_mark() -> void:
	RuleSet.chosen = "mark"
	_launch()
	RuleSet.chosen = RuleSet.TODAY
	_tissue(0).apply_damage(1.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.TISSUE)
	assert_eq(_guide().pointer(), {})
	var marks: BiteMarks = main.get_node("BiteMarks")
	assert_almost_eq(marks.arrow_reach, OpeningGuide.ARROW_REACH, 0.001, "its arrows stay clear of the line")
	FirstRun.over = true
	RuleSet.chosen = "mark"
	_launch()
	RuleSet.chosen = RuleSet.TODAY
	assert_almost_eq((main.get_node("BiteMarks") as BiteMarks).arrow_reach, BiteMarks.ARROW_REACH, 0.001)
