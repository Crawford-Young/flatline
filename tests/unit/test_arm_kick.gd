extends GutTest
## ArmKick: each shot snaps the weapon arm's model back along its axis; it settles exponentially.

const EPS := 0.000001

var kick: ArmKick


func before_each() -> void:
	kick = ArmKick.new()


func test_defaults_are_the_named_feel_constants() -> void:
	assert_eq(ArmKick.KICK_DISTANCE, 0.12)
	assert_eq(kick.kick_distance, ArmKick.KICK_DISTANCE)
	assert_eq(kick.recovery_rate, ArmKick.RECOVERY_RATE)
	assert_eq(kick.offset, 0.0)
	assert_true(kick.is_at_rest())


func test_a_shot_snaps_it_back_the_full_distance_without_stacking() -> void:
	kick.kick()
	assert_almost_eq(kick.offset, 0.12, EPS)
	assert_false(kick.is_at_rest())
	kick.tick(0.05)
	kick.kick()
	assert_almost_eq(kick.offset, 0.12, EPS, "snaps back, not further back")


func test_it_settles_exponentially_and_frame_rate_independently() -> void:
	kick.kick()
	kick.tick(0.1)
	assert_almost_eq(kick.offset, 0.12 * exp(-kick.recovery_rate * 0.1), EPS)
	var fine := ArmKick.new()
	fine.kick()
	for i in 10:
		fine.tick(0.01)
	assert_almost_eq(fine.offset, kick.offset, EPS)


func test_it_snaps_to_rest_and_ignores_a_non_positive_delta() -> void:
	kick.kick()
	kick.tick(0.0)
	kick.tick(-1.0)
	assert_almost_eq(kick.offset, 0.12, EPS)
	kick.tick(10.0)
	assert_eq(kick.offset, 0.0)
	assert_true(kick.is_at_rest())
