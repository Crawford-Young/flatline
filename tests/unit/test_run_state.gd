extends GutTest

var run: RunState


func before_each() -> void:
	run = RunState.new()


func test_starts_empty() -> void:
	assert_eq(run.elapsed, 0.0)
	assert_eq(run.kills, 0)
	assert_eq(run.end_reason, RunState.EndReason.NONE)
	assert_false(run.is_ended())


func test_tick_accumulates_time() -> void:
	run.tick(1.5)
	run.tick(0.5)
	assert_eq(run.elapsed, 2.0)


func test_kills_counted() -> void:
	run.add_kill()
	run.add_kill()
	assert_eq(run.kills, 2)


func test_end_is_one_shot_first_reason_wins() -> void:
	assert_true(run.end(RunState.EndReason.HYPOXIA))
	assert_false(run.end(RunState.EndReason.PLAYER_DEAD))
	assert_eq(run.end_reason, RunState.EndReason.HYPOXIA)
	assert_true(run.is_ended())


func test_end_with_none_is_ignored() -> void:
	assert_false(run.end(RunState.EndReason.NONE))
	assert_false(run.is_ended())


func test_time_and_kills_stop_after_end() -> void:
	run.tick(3.0)
	run.add_kill()
	run.end(RunState.EndReason.PLAYER_DEAD)
	run.tick(10.0)
	run.add_kill()
	assert_eq(run.elapsed, 3.0)
	assert_eq(run.kills, 1)


func test_score_is_survival_seconds() -> void:
	run.tick(42.5)
	assert_eq(run.score(), 42.5)
