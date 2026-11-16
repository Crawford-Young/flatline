extends GutTest
## CameraKick: per-shot upward view kick that stacks to a cap and decays exponentially to rest.

const EPS := 0.000001

var kick: CameraKick


func before_each() -> void:
	kick = CameraKick.new()
	kick.kick_angle = 0.02
	kick.max_angle = 0.05
	kick.recovery_rate = 10.0


func test_starts_at_rest() -> void:
	assert_eq(kick.angle, 0.0)
	assert_true(kick.is_at_rest())


func test_a_kick_adds_its_angle_upward() -> void:
	kick.kick()
	assert_almost_eq(kick.angle, 0.02, EPS)
	assert_false(kick.is_at_rest())


func test_kicks_stack_up_to_the_cap() -> void:
	kick.kick()
	kick.kick()
	assert_almost_eq(kick.angle, 0.04, EPS, "two kicks stack")
	kick.kick()
	assert_almost_eq(kick.angle, 0.05, EPS, "the third would pass max_angle: capped")
	kick.kick()
	assert_almost_eq(kick.angle, 0.05, EPS)


func test_decays_exponentially_at_the_recovery_rate() -> void:
	kick.kick()
	kick.tick(0.05)
	assert_almost_eq(kick.angle, 0.02 * exp(-10.0 * 0.05), EPS)


func test_decay_does_not_depend_on_the_frame_rate() -> void:
	var coarse := CameraKick.new()
	coarse.kick_angle = 0.02
	coarse.recovery_rate = 10.0
	coarse.kick()
	coarse.tick(0.1)
	kick.kick()
	for i in 10:
		kick.tick(0.01)
	assert_almost_eq(kick.angle, coarse.angle, EPS, "ten 10 ms frames = one 100 ms frame")


func test_ninety_percent_recovered_after_ln10_over_rate() -> void:
	kick.kick()
	kick.tick(log(10.0) / kick.recovery_rate)
	assert_almost_eq(kick.angle, 0.002, EPS)


func test_snaps_to_exactly_zero_once_negligible() -> void:
	kick.kick()
	kick.tick(5.0)
	assert_eq(kick.angle, 0.0)
	assert_true(kick.is_at_rest())


func test_zero_or_negative_delta_leaves_the_angle_alone() -> void:
	kick.kick()
	kick.tick(0.0)
	assert_almost_eq(kick.angle, 0.02, EPS)
	kick.tick(-1.0)
	assert_almost_eq(kick.angle, 0.02, EPS)


func test_tick_at_rest_stays_at_rest() -> void:
	kick.tick(0.1)
	assert_eq(kick.angle, 0.0)


func test_cap_below_one_kick_still_caps() -> void:
	kick.max_angle = 0.01
	kick.kick()
	assert_almost_eq(kick.angle, 0.01, EPS)


func test_defaults_are_the_named_feel_constants() -> void:
	var fresh := CameraKick.new()
	assert_eq(fresh.kick_angle, CameraKick.KICK_ANGLE)
	assert_eq(fresh.max_angle, CameraKick.MAX_ANGLE)
	assert_eq(fresh.recovery_rate, CameraKick.RECOVERY_RATE)
	assert_gt(CameraKick.KICK_ANGLE, 0.0, "kicks upward")
	assert_lt(CameraKick.KICK_ANGLE, deg_to_rad(3.0), "a small kick, not a view jump")
	assert_gte(CameraKick.MAX_ANGLE, CameraKick.KICK_ANGLE, "the cap allows at least one full kick")
	assert_gt(CameraKick.RECOVERY_RATE, 0.0, "it recovers")
	assert_almost_eq(CameraKick.KICK_ANGLE, deg_to_rad(1.8), EPS)
	assert_almost_eq(CameraKick.MAX_ANGLE, deg_to_rad(6.0), EPS)
	assert_eq(CameraKick.RECOVERY_RATE, 10.0)
