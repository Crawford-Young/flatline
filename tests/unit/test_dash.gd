extends GutTest

var dash: Dash


func before_each() -> void:
	dash = Dash.new()


## Moves with the dash velocity then ticks, as a caller would per physics frame.
func _travel(hz: float, seconds: float) -> float:
	var dt := 1.0 / hz
	var dist := 0.0
	for i in int(round(seconds * hz)):
		dist += dash.velocity().length() * dt
		dash.tick(dt)
	return dist


func test_default_tunables() -> void:
	assert_eq(dash.speed, 24.0)
	assert_eq(dash.duration, 0.15)
	assert_eq(dash.cooldown, 1.5)


func test_idle_by_default() -> void:
	assert_false(dash.is_active())
	assert_eq(dash.velocity(), Vector3.ZERO)
	assert_eq(dash.cooldown_remaining(), 0.0)


func test_start_activates_with_normalised_velocity() -> void:
	assert_true(dash.try_start(Vector3(0, 0, -5)))
	assert_true(dash.is_active())
	assert_almost_eq(dash.velocity(), Vector3(0, 0, -24), Vector3.ONE * 0.0001)


func test_zero_direction_is_refused() -> void:
	assert_false(dash.try_start(Vector3.ZERO))
	assert_false(dash.is_active())
	assert_eq(dash.cooldown_remaining(), 0.0)


func test_refused_while_active() -> void:
	dash.try_start(Vector3.RIGHT)
	dash.tick(0.05)
	assert_false(dash.try_start(Vector3.LEFT))
	assert_almost_eq(dash.velocity(), Vector3(24, 0, 0), Vector3.ONE * 0.0001)


func test_ends_after_duration() -> void:
	dash.try_start(Vector3.RIGHT)
	_travel(60.0, 0.15)
	assert_false(dash.is_active())
	assert_eq(dash.velocity(), Vector3.ZERO)


func test_still_active_just_before_duration() -> void:
	dash.try_start(Vector3.RIGHT)
	for i in 8:
		dash.tick(1.0 / 60.0)
	assert_true(dash.is_active())


func test_cooldown_remaining_counts_from_start() -> void:
	dash.try_start(Vector3.RIGHT)
	assert_almost_eq(dash.cooldown_remaining(), 1.5, 0.0001)
	dash.tick(0.5)
	assert_almost_eq(dash.cooldown_remaining(), 1.0, 0.0001)


func test_distance_at_60hz_matches_speed_times_duration() -> void:
	dash.try_start(Vector3.RIGHT)
	assert_almost_eq(_travel(60.0, 1.0), 24.0 * 0.15, 24.0 / 60.0)


func test_distance_at_30hz_within_one_tick() -> void:
	dash.try_start(Vector3.RIGHT)
	assert_almost_eq(_travel(30.0, 1.0), 24.0 * 0.15, 24.0 / 30.0)


func test_cooldown_boundary_at_60hz() -> void:
	dash.try_start(Vector3.RIGHT)
	for i in 89:
		dash.tick(1.0 / 60.0)
	assert_false(dash.try_start(Vector3.RIGHT), "89 ticks = 1.483 s, still cooling")
	dash.tick(1.0 / 60.0)
	assert_true(dash.try_start(Vector3.RIGHT), "90 ticks = 1.5 s, ready")


func test_cooldown_boundary_at_30hz() -> void:
	dash.try_start(Vector3.RIGHT)
	for i in 44:
		dash.tick(1.0 / 30.0)
	assert_false(dash.try_start(Vector3.RIGHT), "44 ticks = 1.467 s, still cooling")
	dash.tick(1.0 / 30.0)
	assert_true(dash.try_start(Vector3.RIGHT), "45 ticks = 1.5 s, ready")


func test_cooldown_overshoot_is_carried_into_the_next_gap() -> void:
	dash.try_start(Vector3.RIGHT)
	for i in 3:
		dash.tick(0.6)
	assert_true(dash.try_start(Vector3.RIGHT))
	assert_almost_eq(dash.cooldown_remaining(), 1.5 - 0.3, 0.0001)


func test_idle_time_does_not_shorten_the_next_gap() -> void:
	dash.try_start(Vector3.RIGHT)
	for i in 10:
		dash.tick(0.6)
	dash.try_start(Vector3.RIGHT)
	assert_almost_eq(dash.cooldown_remaining(), 1.5, 0.0001)


func test_cooldown_remaining_never_negative() -> void:
	dash.try_start(Vector3.RIGHT)
	dash.tick(5.0)
	assert_eq(dash.cooldown_remaining(), 0.0)
