extends GutTest
## FirstRun: whether this player still has to be shown the game, across launches and in this one.

const FILE := "user://test_first_run"

var _file := FirstRun.file
var _over := FirstRun.over


func before_each() -> void:
	FirstRun.file = FILE
	_next_launch()


func after_each() -> void:
	if FileAccess.file_exists(FILE):
		DirAccess.remove_absolute(FILE)
	FirstRun.file = _file
	FirstRun.over = _over


func _next_launch() -> void:
	FirstRun.over = false


func test_the_first_run_is_first_until_it_is_finished() -> void:
	assert_true(FirstRun.is_first())
	FirstRun.finish()
	assert_false(FirstRun.is_first(), "a restart")
	_next_launch()
	assert_false(FirstRun.is_first(), "the next launch")
	assert_string_contains(FileAccess.get_file_as_string(FirstRun.file), "Delete this file to see it again")


func test_a_launch_that_did_not_finish_it_is_followed_by_another_first_run() -> void:
	assert_true(FirstRun.is_first())
	_next_launch()
	assert_true(FirstRun.is_first())


func test_a_game_played_without_the_opening_leaves_no_file() -> void:
	FirstRun.over = true
	FirstRun.finish()
	assert_false(FileAccess.file_exists(FirstRun.file))


func test_when_it_cannot_be_saved_a_restart_still_does_not_show_it_again() -> void:
	FirstRun.file = "user://no_such_folder/seen"
	FirstRun.finish()
	assert_false(FirstRun.is_first())
	_next_launch()
	assert_true(FirstRun.is_first(), "nothing was saved")
