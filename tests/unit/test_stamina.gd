extends GutTest
## Stamina: dash charges that refill one at a time. The refill timer runs only while a charge is
## missing and keeps its progress when another charge is spent mid-refill.

var stamina: Stamina


func before_each() -> void:
	stamina = Stamina.new()


func _ticks(hz: float, n: int) -> void:
	for i in n:
		stamina.tick(1.0 / hz)


func test_default_tunables() -> void:
	assert_eq(stamina.max_charges, 3)
	assert_eq(stamina.refill_time, 2.5)


func test_starts_full() -> void:
	assert_eq(stamina.charges(), 3)


func test_each_spend_takes_one_charge_until_none_are_left() -> void:
	assert_true(stamina.try_spend())
	assert_eq(stamina.charges(), 2)
	assert_true(stamina.try_spend())
	assert_true(stamina.try_spend())
	assert_eq(stamina.charges(), 0)
	assert_false(stamina.try_spend(), "no charge, no spend")
	assert_eq(stamina.charges(), 0, "a refused spend never goes negative")


func test_charges_refill_one_at_a_time() -> void:
	for i in 3:
		stamina.try_spend()
	stamina.tick(2.4)
	assert_eq(stamina.charges(), 0, "2.4 s: the first charge is not back yet")
	stamina.tick(0.1)
	assert_eq(stamina.charges(), 1, "2.5 s: one charge")
	stamina.tick(2.5)
	assert_eq(stamina.charges(), 2, "5.0 s: two")
	stamina.tick(2.5)
	assert_eq(stamina.charges(), 3, "7.5 s: full")


func test_refill_boundary_at_60hz() -> void:
	stamina.try_spend()
	_ticks(60.0, 149)
	assert_eq(stamina.charges(), 2, "149 ticks = 2.483 s, still refilling")
	_ticks(60.0, 1)
	assert_eq(stamina.charges(), 3, "150 ticks = 2.5 s, refilled")


func test_refill_boundary_at_30hz() -> void:
	stamina.try_spend()
	_ticks(30.0, 74)
	assert_eq(stamina.charges(), 2, "74 ticks = 2.467 s, still refilling")
	_ticks(30.0, 1)
	assert_eq(stamina.charges(), 3, "75 ticks = 2.5 s, refilled")


func test_a_spend_mid_refill_keeps_the_refill_progress() -> void:
	stamina.try_spend()
	stamina.tick(2.0)
	stamina.try_spend()
	assert_eq(stamina.charges(), 1)
	stamina.tick(0.5)
	assert_eq(stamina.charges(), 2, "the first refill finishes on its own schedule, 2.5 s after it began")
	stamina.tick(2.4)
	assert_eq(stamina.charges(), 2, "the second refill starts from zero after the first")
	stamina.tick(0.1)
	assert_eq(stamina.charges(), 3)


func test_the_timer_does_not_run_while_full() -> void:
	stamina.tick(100.0)
	stamina.try_spend()
	stamina.tick(2.4)
	assert_eq(stamina.charges(), 2, "time spent full banks no refill progress")
	stamina.tick(0.1)
	assert_eq(stamina.charges(), 3)


func test_reaching_full_drops_any_leftover_progress() -> void:
	stamina.try_spend()
	stamina.tick(4.0)
	assert_eq(stamina.charges(), 3, "never above the maximum")
	stamina.try_spend()
	stamina.tick(2.4)
	assert_eq(stamina.charges(), 2, "the 1.5 s past the refill is not carried into the next one")


func test_a_long_tick_refills_several_charges_and_carries_the_overshoot() -> void:
	for i in 3:
		stamina.try_spend()
	stamina.tick(6.0)
	assert_eq(stamina.charges(), 2, "6.0 s: two refills, 1.0 s into the third")
	stamina.tick(1.4)
	assert_eq(stamina.charges(), 2)
	stamina.tick(0.1)
	assert_eq(stamina.charges(), 3, "7.5 s in total")


func test_the_maximum_is_read_live() -> void:
	stamina.max_charges = 5
	assert_eq(stamina.charges(), 5)
	stamina.try_spend()
	stamina.max_charges = 1
	assert_eq(stamina.charges(), 0, "one spent of one")
	assert_false(stamina.try_spend())
