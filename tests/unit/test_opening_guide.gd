extends GutTest
## OpeningGuide in the real game: what brings each line up and takes it away, where it draws, and that a
## second run has none. Which line goes before which is in test_opening.

const MAIN := preload("res://scenes/main.tscn")
const BACTERIUM := preload("res://scenes/bacterium.tscn")
const WINDOW := Vector2i(1280, 720)
const FILE := "user://test_opening_guide"
const NEVER := 100000.0  ## s
const SEEDS := 200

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
	_wait(Opening.SWIM_TIME + 1.0)
	assert_eq(_step(), Opening.Step.SWIM)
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
	assert_eq(_guide().line.modulate, Color.WHITE)
	_player().fired.emit(Vector3.ZERO, Vector3.FORWARD)
	assert_true(_guide().opening.is_done())


func test_a_line_done_turns_green_before_it_goes() -> void:
	_get_going()
	_bacterium_ahead(20.0)
	_wait(tick)
	_player().fired.emit(Vector3.ZERO, Vector3.FORWARD)
	_wait(tick)
	assert_true(_guide().panel.visible)
	assert_eq(_guide().line.modulate, OpeningGuide.DONE_COLOR)


func test_a_bacterium_too_far_to_make_out_does_not_bring_up_shooting() -> void:
	_get_going()
	_bacterium_ahead(46.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.NONE)
	_bacterium_ahead(44.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.SHOOT)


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
	while weapon.rounds_left() > 8:  # of 20
		assert_eq(_step(), Opening.Step.NONE)
		weapon.try_fire()
		weapon.tick(1.0)
		_wait(tick)
	assert_eq(_step(), Opening.Step.RELOAD)
	_player().reload_started.emit(true)
	assert_true(_guide().opening.is_done())


func test_a_gun_that_reloads_by_itself_brings_up_no_reload_line_and_takes_it_away() -> void:
	_get_going()
	var weapon := _player().weapon
	while not weapon.is_reloading():
		weapon.try_fire()
		weapon.tick(1.0 if weapon.rounds_left() > 0 else 0.0)
	_wait(tick)
	assert_eq(weapon.rounds_left(), 0)
	assert_eq(_step(), Opening.Step.NONE, "R does nothing now")
	weapon.tick(weapon.reload_time)
	while weapon.rounds_left() > OpeningGuide.LOW_ROUNDS:
		weapon.try_fire()
		weapon.tick(1.0)
	_wait(tick)
	assert_eq(_step(), Opening.Step.RELOAD)
	_player().reload_started.emit(false)
	assert_eq(_step(), Opening.Step.NONE)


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


func test_the_pointer_goes_when_that_tissue_is_dead() -> void:
	_get_going()
	_tissue(3).apply_damage(1.0)
	_wait(tick)
	assert_false(_guide().pointer().is_empty())
	_tissue(3).apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	assert_eq(_step(), Opening.Step.TISSUE, "the line still counts")
	assert_true(_guide().pointer().is_empty())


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


func test_the_ring_goes_round_the_tissue_and_never_gets_too_small_to_see() -> void:
	_get_going()
	_tissue(0).apply_damage(1.0)
	_wait(tick)
	var camera := window.get_camera_3d()
	for far: float in [10.0, 20.0]:
		var at := camera.global_position - camera.global_basis.z * far
		_guide().place = at
		var side := camera.unproject_position(at + camera.global_basis.x * OpeningGuide.RING_RADIUS)
		assert_almost_eq(_guide().pointer().ring, side.distance_to(camera.unproject_position(at)), 1.0, "%d m" % far)
	_guide().place = camera.global_position - camera.global_basis.z * 200.0
	assert_eq(_guide().pointer().ring, OpeningGuide.RING_MIN)


func test_a_place_too_near_the_edge_for_a_whole_ring_gets_an_arrow_and_a_near_one_a_ring() -> void:
	_get_going()
	_tissue(0).apply_damage(1.0)
	_wait(tick)
	await wait_process_frames(2)
	var camera := window.get_camera_3d()
	_guide().place = camera.project_position(Vector2(WINDOW.x - 10, WINDOW.y / 2.0), 20.0)
	assert_true(_guide().pointer().has("turn"))
	_guide().place = camera.global_position - camera.global_basis.z * 3.0
	assert_true(_guide().pointer().has("ring"), "however big it is, right in front of the player")


func test_the_pointer_follows_the_camera_without_lag() -> void:
	assert_gt(_guide().process_priority, _player().get_node("CameraPivot").process_priority)
	assert_gt(_guide().process_priority, _player().process_priority)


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


func test_no_ring_lies_under_the_hud_or_the_line() -> void:
	_get_going()
	_tissue(0).apply_damage(1.0)
	_wait(tick)
	await wait_process_frames(2)
	var camera := window.get_camera_3d()
	var hud: Control = main.get_node("RunHud/Panel")
	var rings := 0
	for x in range(30, WINDOW.x - 29, 20):
		for y in range(30, WINDOW.y - 29, 20):
			_guide().place = camera.project_position(Vector2(x, y), 30.0)
			var mark := _guide().pointer()
			if not mark.has("ring"):
				continue
			rings += 1
			for over: Control in [hud, _guide().panel]:
				var rect := over.get_global_rect()
				var gap: float = mark.at.distance_to(mark.at.clamp(rect.position, rect.end))
				if gap < mark.ring - 1.0:
					fail_test("a ring of %d px at %s is under %s" % [mark.ring, mark.at, over.name])
					return
	assert_gt(rings, 1000, "most of the screen gets a ring")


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
	main.oxygen.level = 98.9  # it has only just begun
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
	for size: Vector2i in [WINDOW, Vector2i(1920, 1080), Vector2i(900, 700), Vector2i(1024, 576), Vector2i(640, 400),
			Vector2i(600, 900)]:
		window.size = size
		for step: Opening.Step in Opening.SHOWN:
			_guide().opening.step = step
			_guide().show_step()
			await wait_process_frames(2)
			var panel := _guide().panel.get_global_rect()
			var what := "%s at %s" % [Opening.Step.find_key(step), size]
			assert_true(Rect2(Vector2.ZERO, size).encloses(panel), what + " is on the screen")
			assert_lt(_guide().skip_line.get_theme_font_size("font_size"),
				_guide().line.get_theme_font_size("font_size"), what + " is larger than how to hide it")
			assert_gt(panel.position.y, size.y / 2.0 + 40.0, what + " is under the crosshair")
			var hud: Control = main.get_node("RunHud/Panel")
			assert_false(panel.intersects(hud.get_global_rect()), what + " is clear of the HUD")


func test_the_text_is_big_enough_and_ignores_the_mouse() -> void:
	assert_gte(_guide().line.get_theme_font_size("font_size"), 20)
	assert_gte(_guide().skip_line.get_theme_font_size("font_size"), 14)
	var back: StyleBoxFlat = _guide().panel.get_theme_stylebox("panel")
	assert_gte(back.bg_color.a, 0.7, "dark behind it, whatever it lies over")
	assert_lt(back.bg_color.get_luminance(), 0.1)
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		assert_gte(back.get_margin(side), 8.0, "room round the text")
	assert_gt(back.corner_radius_top_left, 0)
	assert_lt(_guide().skip_line.modulate.a, 1.0, "less loud than the line itself")
	for label: Label in [_guide().line, _guide().skip_line]:
		assert_gt(label.get_theme_constant("outline_size"), 0)
		assert_eq(label.get_theme_color("font_outline_color"), Color.BLACK)
		assert_eq(label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER)
	for control: Control in _guide().find_children("*", "Control", true, false):
		assert_eq(control.mouse_filter, Control.MOUSE_FILTER_IGNORE, control.name)


func test_the_crosshair_and_the_hud_draw_over_it_and_it_over_the_failing_sight() -> void:
	assert_lt(_guide().layer, (main.get_node("Player/Hud") as CanvasLayer).layer)
	assert_lt(_guide().layer, (main.get_node("RunHud") as CanvasLayer).layer)
	var view: CanvasLayer = main.get_node("HypoxiaView")
	assert_eq(_guide().layer, view.layer)
	assert_gt(_guide().get_index(), view.get_index())


func test_no_empty_panel_shows_before_the_first_line() -> void:
	assert_false(_guide().panel.visible)


func test_no_other_key_hides_it() -> void:
	_wait(1.0)
	var event := InputEventKey.new()
	event.physical_keycode = KEY_W
	event.pressed = true
	window.push_input(event)
	assert_true(_guide().panel.visible)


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


## Whole runs in any order: what the player does, what happens to them, H, death and a restart, each at any moment.
func test_whatever_happens_each_line_comes_up_once_and_only_in_the_first_run() -> void:
	var came_up := {}
	var ends := {}
	for seed_ in SEEDS:
		var random := RandomNumberGenerator.new()
		random.seed = seed_
		FirstRun.over = false
		if FileAccess.file_exists(FILE):
			DirAccess.remove_absolute(FILE)
		_launch()
		var over := _play_at_random(random, came_up)
		ends[over] = true
		FirstRun.over = FirstRun.over and random.randf() < 0.5  # a restart, or the game closed and opened again
		_launch()
		if over == "left early":
			assert_not_null(_guide(), "seed %d: nothing was explained yet" % seed_)
		else:
			assert_null(_guide(), "seed %d: again after %s" % [seed_, over])
		if is_failing():
			return
	assert_eq(came_up.size(), Opening.SHOWN.size(), "every line was tried")
	assert_eq(ends.size(), 4, "and every way to end: %s" % [ends.keys()])


## Returns how the run ended.
func _play_at_random(random: RandomNumberGenerator, came_up: Dictionary) -> String:
	var guide := _guide()
	var words := {}
	for step: Opening.Step in Opening.SHOWN:
		words[RunText.opening(step)] = step
	var did := {}  # before its line came up
	var gone := {}
	var up := Opening.Step.NONE
	var length := random.randf_range(1.0, 90.0)
	var eagerness := random.randf_range(0.0, 0.1)
	var time := 0.0
	var bacterium := _bacterium_ahead(-20.0)
	while time < length:
		for step: Opening.Step in [Opening.Step.SHOOT, Opening.Step.DASH, Opening.Step.RELOAD]:
			if random.randf() < eagerness:
				_do(step)
				if step != up:
					did[step] = true
		if random.randf() < 0.05:
			_happen(random, bacterium)
		guide._physics_process(0.1)
		time += 0.1
		var shown := guide.find_children("*", "Label", true, false).filter(
			func(label: Label) -> bool: return label.is_visible_in_tree() and words.has(label.text))
		if shown.size() > 1:
			fail_test("seed %d: %d lines at once" % [random.seed, shown.size()])
		var now: Opening.Step = words[shown[0].text] if shown.size() == 1 else Opening.Step.NONE
		if now != up:
			gone[up] = true
			if now != Opening.Step.NONE and (gone.has(now) or did.has(now)):
				fail_test("seed %d: %s came up again, or after it was done" % [random.seed, Opening.Step.find_key(now)])
			came_up[now] = true
			came_up.erase(Opening.Step.NONE)
			up = now
		if random.randf() < 0.002 or is_failing():
			var died := random.randf() < 0.5
			if died:
				_player().apply_damage(Player.MAX_HEALTH)
			else:
				_press_h()
			for i in 100:
				_happen(random, bacterium)
				guide._physics_process(0.1)
				if guide.panel.visible:
					fail_test("seed %d: a line after the end or H" % random.seed)
			return "death" if died else "H"
	return "the first bite" if gone.has(Opening.Step.TISSUE) else "left early"


func _do(step: Opening.Step) -> void:
	match step:
		Opening.Step.SHOOT:
			_player().fired.emit(Vector3.ZERO, Vector3.FORWARD)
		Opening.Step.DASH:
			_player().dashed.emit(Vector3.ZERO, Vector3.FORWARD)
		Opening.Step.RELOAD:
			_player().reload_started.emit(true)


func _happen(random: RandomNumberGenerator, bacterium: Bacterium) -> void:
	var camera := window.get_camera_3d()
	match random.randi_range(0, 5):
		0:
			_player().wish_dir = Vector3.FORWARD if random.randf() < 0.5 else Vector3.ZERO
		1:
			bacterium.global_position = camera.global_position - camera.global_basis.z * random.randf_range(-40.0, 40.0)
		2:
			_tissue(random.randi_range(0, 11)).apply_damage(5.0)
		3:
			for i in 14:
				_player().weapon.try_fire()
				_player().weapon.tick(0.2)
		4:
			_player().reload_started.emit(false)
		5:
			if random.randf() < 0.3:
				main.oxygen.level = 90.0
