extends GutTest
## Opening: which line of the first run's guide is up, when each is picked, and how each goes.

const TICK := 0.1  ## s

var opening: Opening


func before_each() -> void:
	opening = Opening.new()


func _run(seconds: float, due: Array[Opening.Step] = []) -> void:
	for i in roundi(seconds / TICK):
		opening.tick(TICK, due)


## Past the goal and the swim line, as a player who swims goes.
func _get_going() -> void:
	_run(Opening.SHOWN[Opening.Step.GOAL] + Opening.GAP + 0.2)
	assert_eq(opening.step, Opening.Step.SWIM)
	opening.swam(Opening.SWIM_TIME)
	_run(Opening.DONE_TIME + Opening.GAP + 0.2)
	assert_eq(opening.step, Opening.Step.NONE)


func test_it_opens_with_the_goal_then_swimming() -> void:
	_run(TICK)
	assert_eq(opening.step, Opening.Step.GOAL)
	_run(Opening.SHOWN[Opening.Step.GOAL] - 0.3)
	assert_eq(opening.step, Opening.Step.GOAL, "long enough to read")
	_run(Opening.GAP + 0.6)
	assert_eq(opening.step, Opening.Step.SWIM)


func test_swimming_counts_only_while_its_line_is_up() -> void:
	_run(TICK)
	opening.swam(Opening.SWIM_TIME * 2.0)
	_run(Opening.SHOWN[Opening.Step.GOAL] + Opening.GAP + 0.2)
	assert_eq(opening.step, Opening.Step.SWIM, "up and down are news even to someone already swimming")
	opening.swam(Opening.SWIM_TIME * 0.6)
	assert_false(opening.is_done())
	opening.swam(Opening.SWIM_TIME * 0.6)
	assert_true(opening.is_done())


func test_a_line_is_gone_once_done() -> void:
	_get_going()
	_run(TICK, [Opening.Step.SHOOT])
	assert_eq(opening.step, Opening.Step.SHOOT)
	opening.did(Opening.Step.SHOOT)
	assert_true(opening.is_done(), "says so for a moment")
	assert_eq(opening.step, Opening.Step.SHOOT)
	_run(Opening.DONE_TIME + 0.1, [Opening.Step.SHOOT])
	assert_eq(opening.step, Opening.Step.NONE)
	_run(30.0, [Opening.Step.SHOOT])
	assert_eq(opening.step, Opening.Step.NONE, "and never comes back")


func test_nobody_has_to_do_it() -> void:
	for step: Opening.Step in Opening.SHOWN:
		opening = Opening.new()
		for i in 1000:
			opening.tick(TICK, [step])
			if opening.step == Opening.Step.NONE and i > 400:
				break
		assert_true(opening.has_shown(step), "%s came up" % Opening.Step.find_key(step))
		assert_eq(opening.step, Opening.Step.NONE, "%s went by itself" % Opening.Step.find_key(step))


func test_the_times_let_a_person_read_and_see() -> void:
	for step: Opening.Step in Opening.SHOWN:
		var words := RunText.opening(step).split(" ").size()
		assert_between(Opening.SHOWN[step], words / 4.0, 10.0, Opening.Step.find_key(step))
	assert_gte(Opening.LEAST, 4.0, "a control's line cut short was still read")
	assert_gte(Opening.SWIM_TIME, 2.0, "a tap is not swimming")
	assert_gte(Opening.DONE_TIME, 0.8)
	assert_gte(Opening.GAP, 0.4)


func test_a_line_waits_until_it_is_useful() -> void:
	_get_going()
	_run(60.0)
	assert_eq(opening.step, Opening.Step.NONE)
	_run(TICK, [Opening.Step.RELOAD])
	assert_eq(opening.step, Opening.Step.RELOAD)


func test_what_the_player_already_did_is_not_taught() -> void:
	opening.did(Opening.Step.SHOOT)
	_get_going()
	_run(5.0, [Opening.Step.SHOOT])
	assert_false(opening.has_shown(Opening.Step.SHOOT))


func test_the_first_bite_cuts_a_control_short_but_leaves_time_to_read_it() -> void:
	_get_going()
	_run(1.0, [Opening.Step.SHOOT])
	_run(Opening.LEAST - 1.5, [Opening.Step.SHOOT, Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.SHOOT, "not read yet")
	_run(1.0, [Opening.Step.SHOOT, Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.TISSUE)
	_run(Opening.SHOWN[Opening.Step.TISSUE] - 1.0, [Opening.Step.SHOOT, Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.TISSUE, "it has all its own time")
	_run(20.0, [Opening.Step.SHOOT, Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.NONE, "each line comes up once")


func test_the_falling_oxygen_cuts_a_control_short_too() -> void:
	_get_going()
	_run(1.0, [Opening.Step.SHOOT])
	_run(Opening.LEAST, [Opening.Step.SHOOT, Opening.Step.OXYGEN])
	assert_eq(opening.step, Opening.Step.OXYGEN)


func test_a_first_bite_at_six_seconds_leaves_time_to_learn_swimming() -> void:
	assert_gt(Opening.LEAST, Opening.SWIM_TIME + 1.0)
	_run(6.0)
	assert_eq(opening.step, Opening.Step.SWIM)
	_run(1.0, [Opening.Step.TISSUE])
	opening.swam(Opening.SWIM_TIME)
	assert_eq(opening.step, Opening.Step.SWIM)
	assert_true(opening.is_done())


func test_done_during_the_first_bite_it_does_not_come_back() -> void:
	_get_going()
	_run(Opening.LEAST + 0.2, [Opening.Step.SHOOT])
	_run(1.0, [Opening.Step.TISSUE])
	opening.did(Opening.Step.SHOOT)
	assert_false(opening.is_done(), "the tissue line is not the one done")
	_run(20.0, [Opening.Step.SHOOT, Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.NONE)


func test_a_line_just_done_says_so_before_it_makes_way_for_the_first_bite() -> void:
	_get_going()
	_run(Opening.LEAST + 0.2, [Opening.Step.SHOOT])
	opening.did(Opening.Step.SHOOT)
	_run(Opening.DONE_TIME - 0.2, [Opening.Step.SHOOT, Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.SHOOT)
	assert_true(opening.is_done())
	_run(Opening.GAP + 0.4, [Opening.Step.SHOOT, Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.TISSUE)
	assert_false(opening.is_done())
	_run(20.0, [Opening.Step.SHOOT, Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.NONE)


func test_a_line_whose_moment_has_passed_goes_without_being_done() -> void:
	_get_going()
	_run(1.0, [Opening.Step.RELOAD])
	opening.drop(Opening.Step.SHOOT)
	assert_eq(opening.step, Opening.Step.RELOAD, "only its own moment")
	opening.drop(Opening.Step.RELOAD)
	assert_eq(opening.step, Opening.Step.NONE)
	assert_false(opening.is_done())
	_run(20.0, [Opening.Step.RELOAD])
	assert_eq(opening.step, Opening.Step.NONE, "each line comes up once")


func test_a_line_done_says_so_even_when_its_moment_has_passed() -> void:
	_get_going()
	_run(1.0, [Opening.Step.RELOAD])
	opening.did(Opening.Step.RELOAD)
	opening.drop(Opening.Step.RELOAD)
	assert_eq(opening.step, Opening.Step.RELOAD)


func test_the_screen_is_clear_for_a_moment_between_two_lines() -> void:
	_run(Opening.SHOWN[Opening.Step.GOAL] + 0.1)
	assert_eq(opening.step, Opening.Step.NONE)
	_run(Opening.GAP - 0.2)
	assert_eq(opening.step, Opening.Step.NONE, "or the change is missed")
	_run(0.3)
	assert_eq(opening.step, Opening.Step.SWIM)
	_run(Opening.SHOWN[Opening.Step.SWIM])
	assert_eq(opening.step, Opening.Step.NONE)
	_run(Opening.GAP - 0.2, [Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.NONE, "an urgent one waits for it too")


func test_after_the_first_bite_shooting_and_dashing_no_longer_wait_for_their_moment() -> void:
	_get_going()
	_run(Opening.SHOWN[Opening.Step.TISSUE] + Opening.GAP + 0.3, [Opening.Step.TISSUE])
	assert_eq(opening.step, Opening.Step.SHOOT, "there is something to shoot, seen or not")
	_run(Opening.SHOWN[Opening.Step.SHOOT] + Opening.GAP + 0.3)
	assert_eq(opening.step, Opening.Step.DASH, "and somewhere to get to")


func test_it_is_taught_once_the_first_bite_has_been_explained() -> void:
	_get_going()
	assert_false(opening.is_taught())
	_run(Opening.SHOWN[Opening.Step.TISSUE] - 0.5, [Opening.Step.TISSUE])
	assert_false(opening.is_taught(), "not read yet")
	_run(1.0, [Opening.Step.TISSUE])
	assert_true(opening.is_taught())


func test_skipping_ends_all_of_it() -> void:
	_run(1.0)
	opening.did(Opening.Step.GOAL)
	opening.skip()
	assert_eq(opening.step, Opening.Step.NONE)
	assert_false(opening.is_done())
	assert_true(opening.is_taught())
	assert_true(opening.is_over())
	_run(20.0, [Opening.Step.SHOOT, Opening.Step.TISSUE, Opening.Step.OXYGEN])
	assert_eq(opening.step, Opening.Step.NONE)


func test_it_is_over_once_every_line_has_gone() -> void:
	var every: Array[Opening.Step] = []
	every.assign(Opening.SHOWN.keys())
	_run(20.0, every)
	assert_false(opening.is_over())
	_run(100.0, every)
	assert_true(opening.is_over())
