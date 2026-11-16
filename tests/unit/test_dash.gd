extends GutTest
## Dash: a burst in a fixed direction that spends one Stamina charge, with a minimum gap from one
## dash start to the next. What the player does after it ends (the glide) is SwimMotion's job.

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


func _ticks(hz: float, n: int) -> void:
	for i in n:
		dash.tick(1.0 / hz)


func test_default_tunables() -> void:
	assert_eq(dash.speed, 18.0)
	assert_eq(dash.duration, 0.22)
	assert_eq(dash.min_gap, 0.3)
	assert_eq(dash.stamina.max_charges, 3)
	assert_eq(dash.stamina.refill_time, 2.5)


func test_idle_and_full_by_default() -> void:
	assert_false(dash.is_active())
	assert_eq(dash.velocity(), Vector3.ZERO)
	assert_eq(dash.stamina.charges(), 3)


func test_start_activates_with_normalised_velocity_and_spends_a_charge() -> void:
	assert_true(dash.try_start(Vector3(0, 0, -5)))
	assert_true(dash.is_active())
	assert_almost_eq(dash.velocity(), Vector3(0, 0, -18), Vector3.ONE * 0.0001)
	assert_eq(dash.stamina.charges(), 2)


func test_zero_direction_is_refused_and_spends_nothing() -> void:
	assert_false(dash.try_start(Vector3.ZERO))
	assert_false(dash.is_active())
	assert_eq(dash.stamina.charges(), 3)


func test_refused_while_active() -> void:
	dash.try_start(Vector3.RIGHT)
	dash.tick(0.05)
	assert_false(dash.try_start(Vector3.LEFT))
	assert_almost_eq(dash.velocity(), Vector3(18, 0, 0), Vector3.ONE * 0.0001)
	assert_eq(dash.stamina.charges(), 2, "the refused press spends nothing")


func test_lasts_fourteen_ticks_at_60hz() -> void:
	dash.try_start(Vector3.RIGHT)
	_ticks(60.0, 13)
	assert_true(dash.is_active(), "13 ticks = 0.217 s, under 0.22 s")
	_ticks(60.0, 1)
	assert_false(dash.is_active(), "14 ticks = 0.233 s")
	assert_eq(dash.velocity(), Vector3.ZERO, "Dash stops pushing; the caller keeps its own velocity")


func test_distance_at_60hz_is_about_four_metres() -> void:
	dash.try_start(Vector3.RIGHT)
	assert_almost_eq(_travel(60.0, 1.0), 18.0 * 0.22, 18.0 / 60.0)


func test_distance_at_30hz_within_one_tick() -> void:
	dash.try_start(Vector3.RIGHT)
	assert_almost_eq(_travel(30.0, 1.0), 18.0 * 0.22, 18.0 / 30.0)


func test_min_gap_boundary_at_60hz() -> void:
	dash.try_start(Vector3.RIGHT)
	_ticks(60.0, 17)
	assert_false(dash.is_active())
	assert_false(dash.try_start(Vector3.RIGHT), "17 ticks = 0.283 s, inside the 0.3 s gap")
	assert_eq(dash.stamina.charges(), 2, "a press inside the gap spends nothing")
	_ticks(60.0, 1)
	assert_true(dash.try_start(Vector3.RIGHT), "18 ticks = 0.3 s")
	assert_eq(dash.stamina.charges(), 1)


func test_min_gap_boundary_at_30hz() -> void:
	dash.try_start(Vector3.RIGHT)
	_ticks(30.0, 8)
	assert_false(dash.try_start(Vector3.RIGHT), "8 ticks = 0.267 s, inside the gap")
	_ticks(30.0, 1)
	assert_true(dash.try_start(Vector3.RIGHT), "9 ticks = 0.3 s")


func test_three_dashes_spend_every_charge_and_a_fourth_is_refused() -> void:
	for i in 3:
		assert_true(dash.try_start(Vector3.RIGHT), "dash %d" % (i + 1))
		dash.tick(0.3)
	assert_eq(dash.stamina.charges(), 0)
	assert_false(dash.try_start(Vector3.RIGHT), "no charge, no dash")
	assert_false(dash.is_active())


func test_the_dash_ticks_its_stamina_so_a_spent_charge_comes_back() -> void:
	for i in 3:
		dash.try_start(Vector3.RIGHT)
		dash.tick(0.3)
	_ticks(60.0, 95)
	assert_false(dash.try_start(Vector3.RIGHT), "0.9 + 1.583 s = 2.483 s after the first spend: still empty")
	_ticks(60.0, 1)
	assert_eq(dash.stamina.charges(), 1, "2.5 s after the first dash its charge is back")
	assert_true(dash.try_start(Vector3.RIGHT))


func test_gap_overshoot_is_carried_into_the_next_gap() -> void:
	dash.try_start(Vector3.RIGHT)
	dash.tick(0.175)
	dash.tick(0.175)
	assert_true(dash.try_start(Vector3.RIGHT), "0.35 s in: the gap crossed zero 0.05 s ago")
	dash.tick(0.23)
	assert_false(dash.is_active())
	assert_false(dash.try_start(Vector3.RIGHT), "0.3 - 0.05 carried = 0.25 s gap, 0.23 s gone")
	dash.tick(0.02)
	assert_true(dash.try_start(Vector3.RIGHT))


func test_idle_time_does_not_shorten_the_next_gap() -> void:
	dash.try_start(Vector3.RIGHT)
	for i in 10:
		dash.tick(0.6)
	dash.try_start(Vector3.RIGHT)
	dash.tick(0.29)
	assert_false(dash.try_start(Vector3.RIGHT), "a full 0.3 s gap after an idle spell")
	dash.tick(0.01)
	assert_true(dash.try_start(Vector3.RIGHT))
