extends GutTest
## CameraFollow: the camera pivot trails its target with frame-rate independent exponential
## smoothing and never falls more than max_trail behind.

const EPS := 0.000001

var follow: CameraFollow


func before_each() -> void:
	follow = CameraFollow.new()
	follow.time_constant = 0.1
	follow.max_trail = 0.5


func test_first_step_lands_on_the_target() -> void:
	var at := follow.step(Vector3(3, 4, 5), 0.016)
	assert_almost_eq(at, Vector3(3, 4, 5), Vector3.ONE * EPS, "no lag in from the origin on the first tick")
	assert_almost_eq(follow.position, at, Vector3.ONE * EPS)


func test_closes_on_a_still_target_exponentially() -> void:
	follow.snap(Vector3(0.3, 0, 0))
	var at := follow.step(Vector3.ZERO, 0.05)
	assert_almost_eq(at, Vector3(0.3 * exp(-0.05 / 0.1), 0, 0), Vector3.ONE * EPS)


func test_closes_63_percent_in_one_time_constant() -> void:
	follow.snap(Vector3(0, 0, 0.4))
	follow.step(Vector3.ZERO, follow.time_constant)
	assert_almost_eq(follow.position.z, 0.4 * exp(-1.0), EPS)


func test_smoothing_does_not_depend_on_the_frame_rate() -> void:
	var coarse := CameraFollow.new()
	coarse.time_constant = 0.1
	coarse.max_trail = 0.5
	coarse.snap(Vector3(0.4, -0.2, 0.1))
	coarse.step(Vector3.ZERO, 0.1)
	follow.snap(Vector3(0.4, -0.2, 0.1))
	for i in 10:
		follow.step(Vector3.ZERO, 0.01)
	assert_almost_eq(follow.position, coarse.position, Vector3.ONE * EPS, "ten 10 ms ticks = one 100 ms tick")


func test_trails_behind_a_moving_target() -> void:
	follow.max_trail = 10.0
	var dt := 1.0 / 60.0
	var target := Vector3.ZERO
	follow.step(target, dt)
	for i in 120:
		target += Vector3(0, 0, -2.0) * dt
		follow.step(target, dt)
	var k := exp(-dt / follow.time_constant)
	var steady := 2.0 * dt * k / (1.0 - k)  # e = (e + v dt) k at steady speed: about v * time_constant
	var lag := follow.position - target
	assert_almost_eq(lag.z, steady, 0.0001, "behind, at the steady-state trail")
	assert_almost_eq(lag.x, 0.0, EPS)
	assert_almost_eq(lag.y, 0.0, EPS)


func test_a_jump_leaves_it_exactly_max_trail_behind_toward_where_it_was() -> void:
	follow.snap(Vector3.ZERO)
	var at := follow.step(Vector3(3, 0, 4), 0.016)
	assert_almost_eq((at - Vector3(3, 0, 4)).length(), 0.5, EPS, "clamped to max_trail")
	assert_almost_eq((at - Vector3(3, 0, 4)).normalized(), Vector3(-0.6, 0, -0.8), Vector3.ONE * EPS, "on the line back")


func test_a_sustained_dash_never_outruns_the_cap() -> void:
	var dt := 1.0 / 60.0
	var target := Vector3.ZERO
	follow.step(target, dt)
	var worst := 0.0
	for i in 60:
		target += Vector3(18.0, 0, 0) * dt
		follow.step(target, dt)
		worst = maxf(worst, follow.position.distance_to(target))
	assert_almost_eq(worst, 0.5, EPS, "18 m/s would trail 1.6 m unclamped: held at max_trail")


func test_zero_or_negative_delta_does_not_move_it_but_still_clamps() -> void:
	follow.snap(Vector3(0.2, 0, 0))
	assert_almost_eq(follow.step(Vector3.ZERO, 0.0), Vector3(0.2, 0, 0), Vector3.ONE * EPS)
	assert_almost_eq(follow.step(Vector3.ZERO, -1.0), Vector3(0.2, 0, 0), Vector3.ONE * EPS)
	assert_almost_eq(follow.step(Vector3(2, 0, 0), 0.0), Vector3(1.5, 0, 0), Vector3.ONE * EPS, "the cap holds at any delta")


func test_no_time_constant_means_no_lag() -> void:
	follow.time_constant = 0.0
	follow.snap(Vector3(0.3, 0, 0))
	assert_almost_eq(follow.step(Vector3(1, 1, 1), 0.016), Vector3(1, 1, 1), Vector3.ONE * EPS)


func test_a_negative_cap_is_no_trail() -> void:
	follow.max_trail = -1.0
	follow.snap(Vector3(0.3, 0, 0))
	assert_almost_eq(follow.step(Vector3.ZERO, 0.016), Vector3.ZERO, Vector3.ONE * EPS)


func test_snap_moves_it_and_the_next_step_starts_from_there() -> void:
	follow.step(Vector3.ZERO, 0.016)
	follow.snap(Vector3(0, 0.2, 0))
	assert_almost_eq(follow.position, Vector3(0, 0.2, 0), Vector3.ONE * EPS)
	follow.step(Vector3.ZERO, 0.05)
	assert_almost_eq(follow.position.y, 0.2 * exp(-0.05 / 0.1), EPS)


func test_defaults_are_the_named_feel_constants() -> void:
	var fresh := CameraFollow.new()
	assert_eq(fresh.time_constant, CameraFollow.TIME_CONSTANT)
	assert_eq(fresh.max_trail, CameraFollow.MAX_TRAIL)
	assert_almost_eq(CameraFollow.TIME_CONSTANT, 0.09, EPS)
	assert_almost_eq(CameraFollow.MAX_TRAIL, 0.7, EPS)
