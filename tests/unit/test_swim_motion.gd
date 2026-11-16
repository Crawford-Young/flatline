extends GutTest
## SwimMotion: ramps toward the wish velocity, glides to a stop on release, and bleeds speed above
## max_speed (a dash's exit) back down at overspeed_drag instead of clamping it.

const HZ := 60.0

var swim: SwimMotion


func before_each() -> void:
	swim = SwimMotion.new()


## Seconds of HZ ticks until `done` holds for the velocity (capped at 10 s).
func _time_until(start: Vector3, wish: Vector3, done: Callable) -> float:
	var v := start
	var ticks := 0
	while not done.call(v) and ticks < 600:
		v = swim.step(v, wish, 1.0 / HZ)
		ticks += 1
	return ticks / HZ


func test_tunables_are_the_momentum_defaults() -> void:
	assert_eq(swim.max_speed, 7.0)
	assert_eq(swim.acceleration, 26.0)
	assert_eq(swim.braking, 12.0)
	assert_eq(swim.overspeed_drag, 20.0)


func test_accelerates_toward_wish_direction() -> void:
	var v := swim.step(Vector3.ZERO, Vector3.RIGHT, 0.1)
	assert_almost_eq(v.x, 2.6, 0.0001, "26 m/s^2 for 0.1 s")
	assert_almost_eq(v.y, 0.0, 0.0001)
	assert_almost_eq(v.z, 0.0, 0.0001)


func test_unnormalised_wish_matches_unit_wish() -> void:
	var a := swim.step(Vector3.ZERO, Vector3(0, 0, -50), 0.1)
	var b := swim.step(Vector3.ZERO, Vector3(0, 0, -1), 0.1)
	assert_almost_eq(a, b, Vector3.ONE * 0.0001)


func test_never_exceeds_max_speed_under_sustained_input_from_rest() -> void:
	var v := Vector3.ZERO
	for i in 200:
		v = swim.step(v, Vector3(1, 1, 1), 0.1)
		assert_lte(v.length(), swim.max_speed + 0.0001)
	assert_almost_eq(v.length(), swim.max_speed, 0.001)


func test_ramps_to_90_percent_in_about_a_quarter_second() -> void:
	var t := _time_until(Vector3.ZERO, Vector3.RIGHT, func(v: Vector3) -> bool: return v.length() >= 0.9 * 7.0)
	assert_almost_eq(t, 0.24, 1.0 / HZ, "0.9 * 7 / 26 = 0.242 s")


func test_braking_slows_linearly_without_input() -> void:
	var v := swim.step(Vector3(4, 0, 0), Vector3.ZERO, 0.01)
	assert_almost_eq(v.x, 4.0 - 12.0 * 0.01, 0.0001)


func test_braking_never_reverses_velocity() -> void:
	var v := swim.step(Vector3(0.5, 0, 0), Vector3.ZERO, 1.0)
	assert_eq(v, Vector3.ZERO)


func test_braking_eventually_stops() -> void:
	var v := Vector3(5, 2, -3)
	for i in 600:
		v = swim.step(v, Vector3.ZERO, 0.1)
	assert_eq(v, Vector3.ZERO)


func test_release_from_full_speed_glides_about_two_metres_in_about_0_58_s() -> void:
	var v := Vector3(7, 0, 0)
	var travelled := 0.0
	var ticks := 0
	while v.length() > 0.001 and ticks < 600:  # at rest: float residue of 35 x 0.2 m/s steps is not motion
		v = swim.step(v, Vector3.ZERO, 1.0 / HZ)
		travelled += v.length() / HZ
		ticks += 1
	assert_almost_eq(ticks / HZ, 0.58, 1.0 / HZ, "7 / 12 = 0.583 s")
	assert_almost_eq(travelled, 2.0, 0.1, "v^2 / 2a = 2.04 m; 1.98 m summed per tick")


func test_overspeed_carries_instead_of_clamping() -> void:
	var v := swim.step(Vector3(18, 0, 0), Vector3.ZERO, 0.1)
	assert_almost_eq(v, Vector3(16, 0, 0), Vector3.ONE * 0.0001, "18 - 20 * 0.1")


func test_overspeed_bleeds_at_the_drag_rate_with_input_along_it() -> void:
	var v := swim.step(Vector3(18, 0, 0), Vector3.RIGHT, 0.1)
	assert_almost_eq(v, Vector3(16, 0, 0), Vector3.ONE * 0.0001, "the wish never adds speed above max_speed")


func test_drag_alone_never_takes_speed_below_max_speed() -> void:
	assert_almost_eq(swim.step(Vector3(7.5, 0, 0), Vector3.ZERO, 0.1), Vector3(7, 0, 0), Vector3.ONE * 0.0001)
	assert_almost_eq(swim.step(Vector3(7.5, 0, 0), Vector3.RIGHT, 0.1), Vector3(7, 0, 0), Vector3.ONE * 0.0001)


func test_dash_exit_speed_bleeds_to_max_speed_in_about_0_55_s() -> void:
	var t := _time_until(Vector3(18, 0, 0), Vector3.RIGHT, func(v: Vector3) -> bool: return v.length() <= 7.0 + 0.0001)
	assert_almost_eq(t, 0.55, 1.0 / HZ, "(18 - 7) / 20 = 0.55 s")


func test_overspeed_never_gains_speed_whatever_the_wish() -> void:
	for wish in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3(1, 1, 0), Vector3(-1, 0.2, 0.5)]:
		var v := Vector3(18, 0, 0)
		var ticks := 0
		while v.length() > swim.max_speed + 0.0001 and ticks < 600:
			ticks += 1
			var next := swim.step(v, wish, 1.0 / HZ)
			assert_lte(next.length(), v.length() + 0.0001, "wish %s" % wish)
			v = next


func test_steering_while_over_speed_turns_the_velocity() -> void:
	var v := swim.step(Vector3(18, 0, 0), Vector3.UP, 1.0 / HZ)
	assert_gt(v.y, 0.0, "it turns toward the wish")
	assert_gt(v.length(), swim.max_speed, "and is still carrying speed")
	for i in 120:
		v = swim.step(v, Vector3.UP, 1.0 / HZ)
	assert_almost_eq(v, Vector3(0, 7, 0), Vector3.ONE * 0.01, "held long enough, it swims the wish at max_speed")


func test_reversing_over_speed_slows_at_least_at_the_drag_rate() -> void:
	var v := swim.step(Vector3(18, 0, 0), Vector3.LEFT, 0.1)
	assert_lte(v.length(), 16.0 + 0.0001)
	assert_gt(v.x, 0.0, "one tick does not flip it")


func test_two_half_steps_match_one_full_step_accelerating() -> void:
	var start := Vector3(1, 0, 0)
	var full := swim.step(start, Vector3.UP, 0.2)
	var half := swim.step(swim.step(start, Vector3.UP, 0.1), Vector3.UP, 0.1)
	assert_almost_eq(half, full, Vector3.ONE * 0.001)


func test_two_half_steps_match_one_full_step_braking() -> void:
	var start := Vector3(3, 1, 0)
	var full := swim.step(start, Vector3.ZERO, 0.2)
	var half := swim.step(swim.step(start, Vector3.ZERO, 0.1), Vector3.ZERO, 0.1)
	assert_almost_eq(half, full, Vector3.ONE * 0.001)


func test_two_half_steps_match_one_full_step_over_speed() -> void:
	var start := Vector3(18, 0, 0)
	var full := swim.step(start, Vector3.ZERO, 0.2)
	var half := swim.step(swim.step(start, Vector3.ZERO, 0.1), Vector3.ZERO, 0.1)
	assert_almost_eq(half, full, Vector3.ONE * 0.001)
