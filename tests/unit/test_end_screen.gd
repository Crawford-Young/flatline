extends GutTest
## EndScreen: hidden during the run; once the run ends it shows the survival time, the reason in
## plain words and one action, Restart, by button or the `restart` key (R). It asks for the restart
## once; main does the reload. Scene test: smoke-level plus presence; no coverage gate on visual scenes.

const END_SCREEN_PATH := "res://scenes/end_screen.tscn"

var screen: CanvasLayer


func before_each() -> void:
	screen = (load(END_SCREEN_PATH) as PackedScene).instantiate()
	add_child_autofree(screen)


func _label(label_name: String) -> Label:
	return screen.get_node_or_null("Center/Panel/Rows/" + label_name) as Label


func _button() -> Button:
	return screen.get_node_or_null("Center/Panel/Rows/Restart") as Button


func _press_r() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_R
	key.pressed = true
	get_viewport().push_input(key)
	var release := InputEventKey.new()
	release.physical_keycode = KEY_R
	get_viewport().push_input(release)


func test_hidden_until_the_run_ends() -> void:
	assert_false(screen.visible)
	assert_false(_button().is_visible_in_tree(), "no Restart button during the run")


func test_after_death_shows_the_time_the_reason_and_restart() -> void:
	screen.show_end(RunState.EndReason.PLAYER_DEAD, 75.25, "Why it ended.", "What to try.")
	assert_true(screen.visible)
	for label_name in ["Reason", "Cause", "Caption", "Time", "Tip"]:
		assert_not_null(_label(label_name), "%s is a label" % label_name)
		if _label(label_name) != null:
			assert_true(_label(label_name).is_visible_in_tree(), "%s is shown" % label_name)
	assert_eq(_label("Reason").text, "You died")
	assert_eq(_label("Cause").text, "Why it ended.")
	assert_eq(_label("Tip").text, "What to try.")
	assert_eq(_label("Caption").text, "Survived")
	assert_eq(_label("Time").text, "1:15.2")
	assert_not_null(_button())
	if _button() != null:
		assert_true(_button().is_visible_in_tree(), "Restart is shown")
		assert_eq(_button().text, "Restart (R)")


func test_after_hypoxia_names_the_oxygen() -> void:
	screen.show_end(RunState.EndReason.HYPOXIA, 12.0, "", "")
	assert_eq(_label("Reason").text, "You ran out of oxygen")
	assert_eq(_label("Time").text, "0:12.0")


func test_the_survival_time_is_the_biggest_text() -> void:
	var time_size := _label("Time").get_theme_font_size("font_size")
	for label_name in ["Reason", "Cause", "Caption", "Tip"]:
		assert_gt(time_size, _label(label_name).get_theme_font_size("font_size"), "bigger than %s" % label_name)


func test_the_cause_and_the_tip_are_big_enough_to_read() -> void:
	for label_name in ["Cause", "Tip"]:
		assert_gte(_label(label_name).get_theme_font_size("font_size"), 20)


func test_restart_is_the_only_button() -> void:
	assert_eq(screen.find_children("*", "BaseButton", true, false).size(), 1, "Restart only, no Quit")


func test_a_press_left_over_from_the_run_does_not_restart() -> void:
	screen._process(EndScreen.RESTART_DELAY)  # time before the end does not count
	screen.show_end(RunState.EndReason.HYPOXIA, 5.0, "", "")
	watch_signals(screen)
	_press_r()
	_button().pressed.emit()
	screen._process(EndScreen.RESTART_DELAY * 0.9)
	_press_r()
	_button().pressed.emit()
	assert_signal_not_emitted(screen, "restart_requested")
	screen._process(EndScreen.RESTART_DELAY * 0.2)
	_press_r()
	assert_signal_emit_count(screen, "restart_requested", 1, "a new press after that does")


func test_the_button_asks_for_a_restart_once() -> void:
	screen.show_end(RunState.EndReason.PLAYER_DEAD, 5.0, "", "")
	screen._process(EndScreen.RESTART_DELAY)
	watch_signals(screen)
	_button().pressed.emit()
	_button().pressed.emit()
	assert_signal_emit_count(screen, "restart_requested", 1)


func test_r_asks_for_a_restart_once_the_run_is_over() -> void:
	screen.show_end(RunState.EndReason.HYPOXIA, 5.0, "", "")
	screen._process(EndScreen.RESTART_DELAY)
	watch_signals(screen)
	_press_r()
	_press_r()
	assert_signal_emit_count(screen, "restart_requested", 1)


func test_r_does_nothing_during_the_run() -> void:
	watch_signals(screen)
	_press_r()
	assert_signal_not_emitted(screen, "restart_requested")


func test_a_held_swim_key_cannot_press_restart() -> void:
	assert_eq(_button().focus_mode, Control.FOCUS_NONE, "Space/Enter never reach the button through focus")
