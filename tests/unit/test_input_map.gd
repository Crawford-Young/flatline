extends GutTest
## Every action the player script reads is declared in project.godot, and the control scheme
## binds the keys the README promises (the end screen's `restart` too).

const PLAYER_SCRIPT := "res://scripts/player.gd"
const END_SCREEN_SCRIPT := "res://scripts/end_screen.gd"


func _actions_read_by_player() -> PackedStringArray:
	# The player script names actions only as StringName literals (&"...").
	var source := FileAccess.get_file_as_string(PLAYER_SCRIPT)
	var regex := RegEx.create_from_string("&\"([A-Za-z0-9_]+)\"")
	var names := PackedStringArray()
	for m in regex.search_all(source):
		if not names.has(m.get_string(1)):
			names.append(m.get_string(1))
	return names


func _project_input() -> ConfigFile:
	var cfg := ConfigFile.new()
	assert_eq(cfg.load("res://project.godot"), OK)
	return cfg


func _physical_keys(action: StringName) -> Array[Key]:
	var keys: Array[Key] = []
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			keys.append((e as InputEventKey).physical_keycode)
	return keys


func test_player_reads_the_full_control_set() -> void:
	var names := _actions_read_by_player()
	for expected in ["swim_forward", "swim_back", "swim_left", "swim_right", "swim_up", "swim_down", "fire", "dash", "reload", "release_mouse"]:
		assert_has(names, expected)


func test_every_action_the_player_reads_is_in_project_godot() -> void:
	var cfg := _project_input()
	var names := _actions_read_by_player()
	assert_gt(names.size(), 0)
	for action in names:
		assert_true(cfg.has_section_key("input", action), "project.godot declares input/%s" % action)
		assert_true(InputMap.has_action(action), "InputMap has %s at runtime" % action)
		assert_gt(InputMap.action_get_events(action).size(), 0, "%s has a binding" % action)


func test_keyboard_bindings() -> void:
	assert_eq(_physical_keys(&"swim_forward"), [KEY_W] as Array[Key])
	assert_eq(_physical_keys(&"swim_back"), [KEY_S] as Array[Key])
	assert_eq(_physical_keys(&"swim_left"), [KEY_A] as Array[Key])
	assert_eq(_physical_keys(&"swim_right"), [KEY_D] as Array[Key])
	assert_eq(_physical_keys(&"swim_up"), [KEY_SPACE] as Array[Key])
	assert_eq(_physical_keys(&"swim_down"), [KEY_CTRL] as Array[Key])
	assert_eq(_physical_keys(&"dash"), [KEY_SHIFT] as Array[Key])
	assert_eq(_physical_keys(&"release_mouse"), [KEY_ESCAPE] as Array[Key])
	assert_eq(_physical_keys(&"reload"), [KEY_R] as Array[Key], "shares R with restart: test_main_scene pins they never both act")


func test_restart_is_declared_and_bound_to_r() -> void:
	var cfg := _project_input()
	assert_true(cfg.has_section_key("input", "restart"), "project.godot declares input/restart")
	assert_true(InputMap.has_action(&"restart"), "InputMap has restart at runtime")
	assert_eq(_physical_keys(&"restart"), [KEY_R] as Array[Key])


func test_the_opening_is_skipped_with_a_key_nothing_else_uses() -> void:
	assert_true(_project_input().has_section_key("input", "skip_opening"))
	assert_eq(_physical_keys(&"skip_opening"), [KEY_H] as Array[Key])
	for action in InputMap.get_actions():
		if action != &"skip_opening" and not action.begins_with("ui_"):
			assert_does_not_have(_physical_keys(action), KEY_H, action)


func test_the_end_screen_reads_restart() -> void:
	assert_true(FileAccess.get_file_as_string(END_SCREEN_SCRIPT).contains("&\"restart\""))


func test_fire_is_left_mouse() -> void:
	var events := InputMap.action_get_events(&"fire")
	assert_eq(events.size(), 1)
	assert_true(events[0] is InputEventMouseButton)
	assert_eq((events[0] as InputEventMouseButton).button_index, MOUSE_BUTTON_LEFT)
