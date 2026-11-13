extends GutTest

var swim: SwimMotion


func before_each() -> void:
	swim = SwimMotion.new()


func test_accelerates_toward_wish_direction() -> void:
	var v := swim.step(Vector3.ZERO, Vector3.RIGHT, 0.1)
	assert_gt(v.x, 0.0)
	assert_almost_eq(v.y, 0.0, 0.0001)
	assert_almost_eq(v.z, 0.0, 0.0001)


func test_unnormalised_wish_matches_unit_wish() -> void:
	var a := swim.step(Vector3.ZERO, Vector3(0, 0, -50), 0.1)
	var b := swim.step(Vector3.ZERO, Vector3(0, 0, -1), 0.1)
	assert_almost_eq(a, b, Vector3.ONE * 0.0001)


func test_never_exceeds_max_speed_under_sustained_input() -> void:
	var v := Vector3.ZERO
	for i in 200:
		v = swim.step(v, Vector3(1, 1, 1), 0.1)
		assert_lte(v.length(), swim.max_speed + 0.0001)
	assert_almost_eq(v.length(), swim.max_speed, 0.001)


func test_overspeed_velocity_is_clamped() -> void:
	var v := swim.step(Vector3(100, 0, 0), Vector3.RIGHT, 0.016)
	assert_lte(v.length(), swim.max_speed + 0.0001)


func test_braking_slows_linearly_without_input() -> void:
	var v := swim.step(Vector3(4, 0, 0), Vector3.ZERO, 0.01)
	assert_almost_eq(v.x, 4.0 - swim.braking * 0.01, 0.0001)


func test_braking_never_reverses_velocity() -> void:
	var v := swim.step(Vector3(0.5, 0, 0), Vector3.ZERO, 1.0)
	assert_eq(v, Vector3.ZERO)


func test_braking_eventually_stops() -> void:
	var v := Vector3(5, 2, -3)
	for i in 600:
		v = swim.step(v, Vector3.ZERO, 0.1)
	assert_eq(v, Vector3.ZERO)


func test_full_speed_stops_within_five_ticks_at_60hz() -> void:
	var v := Vector3(swim.max_speed, 0, 0)
	var ticks := 0
	while v.length() > 0.0 and ticks < 100:
		v = swim.step(v, Vector3.ZERO, 1.0 / 60.0)
		ticks += 1
	assert_lte(ticks, 5)


func test_reaches_90_percent_of_max_within_six_ticks_at_60hz() -> void:
	var v := Vector3.ZERO
	var ticks := 0
	while v.length() < 0.9 * swim.max_speed and ticks < 100:
		v = swim.step(v, Vector3.RIGHT, 1.0 / 60.0)
		ticks += 1
	assert_lte(ticks, 6)


func test_tunables_are_snappy_defaults() -> void:
	assert_eq(swim.max_speed, 8.0)
	assert_eq(swim.acceleration, 100.0)
	assert_eq(swim.braking, 120.0)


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
