extends GutTest
## EnemyMotion: velocity eases toward the steering velocity at a capped acceleration (inertia),
## a knockback adds an impulse along the hit and holds the steering at zero for the stagger time.

const TICK := 1.0 / 60.0
const EPS := 0.0001

var motion: EnemyMotion


func before_each() -> void:
	# 9 m/s^2 acceleration, 4 m/s knockback, 0.2 s stagger (12 ticks at 60 Hz)
	motion = EnemyMotion.new(9.0, 4.0, 0.2)


func _steps(from: Vector3, steer: Vector3, n: int) -> Vector3:
	var v := from
	for i in n:
		v = motion.step(v, steer, TICK)
	return v


func test_keeps_its_tunables() -> void:
	assert_eq(motion.acceleration, 9.0)
	assert_eq(motion.knockback_speed, 4.0)
	assert_eq(motion.stagger_time, 0.2)


func test_moves_toward_the_steering_velocity_at_the_acceleration() -> void:
	var v := motion.step(Vector3.ZERO, Vector3(0, 0, -3.5), TICK)
	assert_almost_eq(v, Vector3(0, 0, -9.0 / 60.0), Vector3.ONE * EPS, "0.15 m/s gained per tick")


func test_from_rest_reaches_cruise_in_about_0_39_s() -> void:
	var cruise := Vector3(3.5, 0, 0)
	assert_lt(_steps(Vector3.ZERO, cruise, 23).length(), 3.5, "not yet at 0.383 s")
	assert_almost_eq(_steps(Vector3.ZERO, cruise, 24), cruise, Vector3.ONE * EPS, "there by 0.4 s, 3.5 / 9 = 0.389 s")
	assert_almost_eq(_steps(cruise, cruise, 60), cruise, Vector3.ONE * EPS, "never overshoots")


func test_arcs_into_a_turn_instead_of_snapping() -> void:
	var v := _steps(Vector3(3.5, 0, 0), Vector3(0, 0, -3.5), 12)
	assert_gt(v.x, 0.0, "still carrying its old heading 0.2 s into a right-angle turn")
	assert_lt(v.z, 0.0, "already bending toward the new one")


func test_knockback_adds_an_impulse_along_the_hit() -> void:
	var v := motion.knock_back(Vector3(1, 0, 0), Vector3(0, 0, -2))
	assert_almost_eq(v, Vector3(1, 0, -4), Vector3.ONE * EPS, "4 m/s along the unit hit direction")
	assert_true(motion.is_staggered())


func test_a_hit_without_a_direction_staggers_without_an_impulse() -> void:
	assert_eq(motion.knock_back(Vector3(1, 0, 0), Vector3.ZERO), Vector3(1, 0, 0))
	assert_true(motion.is_staggered())


func test_stagger_holds_the_steering_at_zero_for_its_time() -> void:
	assert_false(motion.is_staggered(), "not before a hit")
	var v := motion.knock_back(Vector3.ZERO, Vector3.FORWARD)
	var steer := Vector3(3.5, 0, 0)
	v = _steps(v, steer, 12)
	assert_almost_eq(v, Vector3(0, 0, -4.0 + 9.0 * 0.2), Vector3.ONE * EPS, "only braking for 0.2 s, never steering")
	assert_false(motion.is_staggered())
	v = motion.step(v, steer, TICK)
	assert_gt(v.x, 0.0, "steering again on the next tick")


func test_the_inertia_absorbs_a_knockback_in_about_0_44_s() -> void:
	var v := motion.knock_back(Vector3.ZERO, Vector3.BACK)
	assert_gt(_steps(v, Vector3.ZERO, 26).length(), 0.0, "still sliding at 0.433 s")
	v = motion.knock_back(Vector3.ZERO, Vector3.BACK)
	assert_eq(_steps(v, Vector3.ZERO, 27), Vector3.ZERO, "stopped by 0.45 s: 4 / 9 = 0.444 s")


func test_a_new_hit_restarts_the_stagger() -> void:
	var v := motion.knock_back(Vector3.ZERO, Vector3.FORWARD)
	v = _steps(v, Vector3.ZERO, 10)
	v = motion.knock_back(v, Vector3.FORWARD)
	_steps(v, Vector3.ZERO, 11)
	assert_true(motion.is_staggered(), "0.2 s from the second hit, not the first")
