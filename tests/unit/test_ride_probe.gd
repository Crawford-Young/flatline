extends GutTest
## The ride probe round the game: the line that says where the ride is saved, and what it records.

const RideCapture := preload("res://tools/probe/ride_capture.gd")
const PROBE := preload("res://tools/probe/ride_probe.tscn")
const DIR := "user://test_ride_probe"
const SPARE := "user://test_ride_probe_spare"
const LONG_PATH := "C:/Users/some-long-user-name/AppData/Roaming/Godot/app_userdata/Flatline/captures"
const WINDOW := Vector2i(1280, 720)
const HUD_FOOT := 0.75  ## the line stays below this share of the window height

var probe: Node


func before_each() -> void:
	FirstRun.over = true  # test_opening_guide has the first run
	probe = PROBE.instantiate()
	probe.dir = ProjectSettings.globalize_path(DIR)
	probe.spare_dirs = [ProjectSettings.globalize_path(SPARE)] as Array[String]


func after_each() -> void:
	if is_instance_valid(probe):
		probe.free()
	RuleSet.chosen = RuleSet.TODAY
	for dir: String in [DIR, SPARE]:
		_clear(dir)


## Removes the folder, or the file standing in its place.
func _clear(dir: String) -> void:
	if DirAccess.dir_exists_absolute(dir):
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir.path_join(".gdignore"))
	DirAccess.remove_absolute(dir)


## A file with the folder's name: nothing can be written in it, for any user on any system.
func _block(dir: String) -> void:
	_clear(dir)
	FileAccess.open(dir, FileAccess.WRITE).close()


func _saved_rides(dir: String) -> Array:
	return Array(DirAccess.get_files_at(dir)).map(func(file: String) -> Variant:
		return JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(file))))


func _assert_one_ride_in(dir: String) -> void:
	var rides := _saved_rides(dir)
	assert_eq(rides.size(), 1, dir)
	if rides.size() == 1:
		assert_gt((rides[0].samples as Array).size(), 0, "the ride is whole")


## Puts the probe in the tree and answers its question.
func _launch(rules := RuleSet.TODAY) -> void:
	add_child(probe)
	var picker: RulePicker = probe.get_node("RulePicker")
	picker._process(RulePicker.DELAY)
	picker.pick(rules)


func _note() -> CanvasLayer:
	return probe.get_node_or_null("SaveNote")


func _label() -> Label:
	return probe.get_node_or_null("SaveNote/Text")


func test_a_line_says_where_and_when_the_ride_is_saved() -> void:
	_launch()
	assert_not_null(_label(), "the line is there from the start of the run")
	assert_true(_label().is_visible_in_tree())
	assert_eq(_label().text, "Recording this ride. It is saved when you close the game or restart, in %s"
		% RideCapture.shown_path(ProjectSettings.globalize_path(DIR), OS.get_name()))


func test_the_line_is_drawn_under_the_hud_and_over_the_dying_lung_and_ignores_the_mouse() -> void:
	_launch()
	assert_lt(_note().layer, (probe.get_node("Main/RunHud") as CanvasLayer).layer, "under the HUD")
	assert_gt(_note().layer, (probe.get_node("Main/HypoxiaView") as CanvasLayer).layer, "over the dying lung's view")
	assert_eq(_label().mouse_filter, Control.MOUSE_FILTER_IGNORE)


func test_a_long_windows_path_fits_the_window_on_one_line_clear_of_the_hud() -> void:
	probe.dir = LONG_PATH
	var window := SubViewport.new()
	window.size = WINDOW
	add_child_autofree(window)
	var note := (load("res://tools/probe/save_note.tscn") as PackedScene).instantiate()
	window.add_child(note)
	var label: Label = note.get_node("Text")
	label.text = probe.save_text()
	await wait_process_frames(2)
	assert_string_contains(label.text, LONG_PATH.get_file())
	assert_eq(label.get_line_count(), 1)
	assert_lt(label.get_minimum_size().x, float(WINDOW.x))
	assert_true(Rect2(Vector2.ZERO, WINDOW).encloses(label.get_global_rect()), "inside the window: %s" % label.get_global_rect())
	assert_gt(label.get_global_rect().position.y, WINDOW.y * HUD_FOOT, "at the bottom")


func test_the_line_goes_after_some_seconds() -> void:
	_launch()
	var timer: Timer = _note().get_node("Timer")
	assert_between(timer.wait_time, 5.0, 12.0, "long enough to read, gone early in the run")
	assert_false(timer.is_stopped(), "counting from the start of the run")
	timer.start(0.05)
	await timer.timeout
	await wait_process_frames(2)
	assert_null(_note())


## Headless nothing is drawn, so only the frames' absence shows here; the exported build proves their presence.
func test_the_saved_ride_holds_frame_columns_and_window_changes() -> void:
	_launch()
	await wait_process_frames(5)
	get_window().size_changed.emit()
	probe.free()
	var files := DirAccess.get_files_at(DIR)
	assert_eq(files.size(), 1)
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR.path_join(files[0])))
	assert_eq(saved.frames, {"frame_us": [], "cpu_us": [], "gpu_us": []})
	assert_eq(saved.events.map(func(event: Dictionary) -> String: return event.type), ["look", "window"])
	assert_eq([saved.events[0].look, saved.events[0].frame], ["now", 0.0])


func test_nothing_runs_or_records_before_the_rules_are_picked() -> void:
	add_child(probe)
	await wait_physics_frames(5)
	get_window().size_changed.emit()
	assert_null(probe.get_node_or_null("Main"))
	probe.free()
	assert_eq(DirAccess.get_files_at(DIR).size() if DirAccess.dir_exists_absolute(DIR) else 0, 0)


func test_the_picked_rules_are_played_named_on_screen_and_saved_with_what_healed() -> void:
	_launch("heal")
	assert_eq(probe.get_node("Main").rules.name, "heal")
	assert_string_contains(probe.get_node("RuleLabel").label.text, "Rules: Healing")
	probe.get_node("Main/Tissue/Tissue4").apply_damage(150.0)
	await wait_physics_frames(2)
	probe.get_node("Main")._on_wave_cleared()
	probe.free()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR.path_join(DirAccess.get_files_at(DIR)[0])))
	assert_eq(saved.header.rules.name, "heal")
	var told: Array = saved.events.filter(func(event: Dictionary) -> bool: return event.has("unit"))
	assert_eq(told.map(func(event: Dictionary) -> Array: return [event.type, event.unit]),
		[["tissue_death", 4.0], ["tissue_healed", 4.0]])


func test_a_folder_blocked_from_the_start_moves_the_ride_and_the_line_to_the_spare_one() -> void:
	_block(DIR)
	_launch()
	assert_string_contains(_label().text, RideCapture.shown_path(ProjectSettings.globalize_path(SPARE), OS.get_name()))
	await wait_physics_frames(5)
	probe.free()
	_assert_one_ride_in(SPARE)


func test_a_folder_deleted_during_the_ride_is_made_again() -> void:
	_launch()
	await wait_physics_frames(5)
	_clear(DIR)
	probe.free()
	_assert_one_ride_in(DIR)


func test_a_folder_blocked_during_the_ride_sends_it_to_the_spare_one() -> void:
	_launch()
	await wait_physics_frames(5)
	_block(DIR)
	probe.free()
	_assert_one_ride_in(SPARE)


func test_with_nowhere_to_write_the_game_plays_and_the_line_says_so() -> void:
	_block(DIR)
	_block(SPARE)
	_launch()
	assert_string_contains(_label().text, "can't be recorded")
	await wait_physics_frames(5)
	assert_gt((probe.get_node("Main") as Node).elapsed_time(), 0.0)
	probe.free()
	assert_push_error("could not be saved")


func test_both_exported_builds_boot_the_probe_and_leave_out_the_same_files() -> void:
	var presets := ConfigFile.new()
	assert_eq(presets.load("res://export_presets.cfg"), OK)
	assert_eq(presets.get_value("preset.0", "name"), "Windows")
	assert_eq(presets.get_value("preset.1", "name", ""), "Linux")
	for key in ["custom_features", "export_filter", "exclude_filter"]:
		assert_eq(presets.get_value("preset.1", key, ""), presets.get_value("preset.0", key), key)
	assert_eq(presets.get_value("preset.1", "custom_features", ""), "ride")
