extends GutTest
## FadeTimer: one-shot fade for brief effects (muzzle flash, hit marker, target reaction).

const EPS := 0.000001

var timer: FadeTimer


func before_each() -> void:
	timer = FadeTimer.new(0.2)


func test_starts_inactive_at_zero_strength() -> void:
	assert_false(timer.is_active())
	assert_eq(timer.strength(), 0.0)


func test_trigger_starts_at_full_strength() -> void:
	timer.trigger()
	assert_true(timer.is_active())
	assert_eq(timer.strength(), 1.0)


func test_strength_falls_linearly_over_the_duration() -> void:
	timer.trigger()
	timer.tick(0.05)
	assert_almost_eq(timer.strength(), 0.75, EPS)
	timer.tick(0.05)
	assert_almost_eq(timer.strength(), 0.5, EPS)
	assert_true(timer.is_active())


func test_ends_after_the_duration_without_going_negative() -> void:
	timer.trigger()
	timer.tick(0.2)
	assert_false(timer.is_active())
	assert_eq(timer.strength(), 0.0)
	timer.tick(1.0)
	assert_eq(timer.strength(), 0.0)


func test_retrigger_restarts_at_full_strength() -> void:
	timer.trigger()
	timer.tick(0.15)
	timer.trigger()
	assert_eq(timer.strength(), 1.0)


func test_negative_delta_is_ignored() -> void:
	timer.trigger()
	timer.tick(-0.1)
	assert_eq(timer.strength(), 1.0)


func test_keeps_its_duration() -> void:
	assert_eq(timer.duration, 0.2)


func test_non_positive_duration_is_clamped_so_strength_stays_finite() -> void:
	var instant := FadeTimer.new(0.0)
	assert_gt(instant.duration, 0.0)
	instant.trigger()
	assert_eq(instant.strength(), 1.0)
	instant.tick(0.001)
	assert_false(instant.is_active())
	assert_eq(instant.strength(), 0.0)
