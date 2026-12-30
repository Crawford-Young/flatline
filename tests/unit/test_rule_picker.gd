extends GutTest
## The question before a run: which rules to play.

var picker: RulePicker


func before_each() -> void:
	RuleSet.chosen = RuleSet.TODAY
	picker = RulePicker.new()
	add_child_autofree(picker)
	watch_signals(picker)


func after_each() -> void:
	RuleSet.chosen = RuleSet.TODAY


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	get_viewport().push_input(event)


## Which buttons are drawn with the last choice's yellow edge.
func _edged(shown: RulePicker) -> Array:
	return shown.buttons.map(func(b: Button) -> bool:
		return (b.get_theme_stylebox(["normal", "pressed", "hover", "disabled", "hover_pressed"][b.get_draw_mode()]) as StyleBoxFlat).border_color == BiteMarks.COLOR)


func _wait_out_the_delay() -> void:
	picker._process(RulePicker.DELAY)


func test_it_shows_every_set_in_plain_words() -> void:
	assert_eq(picker.buttons.size(), 3)
	for i in 3:
		var name: String = RuleSet.SETS.keys()[i]
		assert_true(picker.buttons[i].is_visible_in_tree())
		assert_string_contains(picker.buttons[i].text, "%d.  %s" % [i + 1, RuleSet.SETS[name].title])
		assert_string_contains(picker.buttons[i].text, RuleSet.words(name))


func test_a_number_key_picks_its_set_once() -> void:
	_wait_out_the_delay()
	_press(KEY_2)
	_press(KEY_3)
	assert_eq(RuleSet.chosen, "heal")
	assert_signal_emit_count(picker, "picked", 1)
	assert_true(picker.is_queued_for_deletion())
	assert_false(picker.visible)


func test_a_click_picks_its_set() -> void:
	_wait_out_the_delay()
	picker.buttons[2].pressed.emit()
	assert_eq(RuleSet.chosen, "mark")
	assert_signal_emit_count(picker, "picked", 1)


func test_a_press_left_over_from_the_last_run_picks_nothing() -> void:
	_press(KEY_2)
	assert_eq(RuleSet.chosen, "now")
	assert_signal_not_emitted(picker, "picked")


func test_a_click_too_early_moves_no_edge() -> void:
	var window := SubViewport.new()
	window.size = Vector2i(1152, 648)
	add_child_autofree(window)
	var shown := RulePicker.new()
	window.add_child(shown)
	await wait_process_frames(2)
	shown._shown_for = -100.0  # far past the frames a wait may take
	var clicks := [0]
	shown.buttons[1].pressed.connect(func() -> void: clicks[0] += 1)
	for down: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = shown.buttons[1].get_global_rect().get_center()
		click.pressed = down
		window.push_input(click)
	assert_eq(clicks[0], 1, "the click reached the button")
	assert_eq(RuleSet.chosen, "now")
	assert_eq(_edged(shown), [true, false, false])


func test_enter_plays_the_same_as_last_time_and_that_one_is_marked() -> void:
	RuleSet.chosen = "heal"
	var again := RulePicker.new()
	add_child_autofree(again)
	assert_eq(_edged(again), [false, true, false])
	watch_signals(again)
	again._process(RulePicker.DELAY)
	_press(KEY_ENTER)
	assert_signal_emit_count(again, "picked", 1)
	assert_eq(RuleSet.chosen, "heal")


func test_it_fits_a_small_window() -> void:
	var window := SubViewport.new()
	window.size = Vector2i(1152, 648)
	add_child_autofree(window)
	var shown := RulePicker.new()
	window.add_child(shown)
	await wait_process_frames(2)
	for button in shown.buttons:
		assert_true(Rect2(Vector2.ZERO, window.size).grow(-20.0).encloses(button.get_global_rect()),
			"%s" % button.get_global_rect())
