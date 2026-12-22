extends GutTest
## Recoil: a step per kick up to a cap, decaying exponentially to rest. The view and the arm both use it.

const EPS := 0.000001

var recoil: Recoil


func before_each() -> void:
	recoil = Recoil.new(0.02, 0.05)


func test_starts_at_rest() -> void:
	assert_eq(recoil.offset, 0.0)


func test_kicks_stack_up_to_the_cap() -> void:
	recoil.kick()
	assert_almost_eq(recoil.offset, 0.02, EPS)
	recoil.kick()
	assert_almost_eq(recoil.offset, 0.04, EPS, "two kicks stack")
	recoil.kick()
	assert_almost_eq(recoil.offset, 0.05, EPS, "the third would pass the cap")
	recoil.kick()
	assert_almost_eq(recoil.offset, 0.05, EPS)


func test_a_cap_of_one_step_snaps_back_without_stacking() -> void:
	recoil = Recoil.new(0.12, 0.12)
	recoil.kick()
	recoil.tick(0.05)
	recoil.kick()
	assert_almost_eq(recoil.offset, 0.12, EPS)


func test_a_cap_below_one_step_still_caps() -> void:
	recoil = Recoil.new(0.02, 0.01)
	recoil.kick()
	assert_almost_eq(recoil.offset, 0.01, EPS)


func test_decays_exponentially_at_the_recovery_rate() -> void:
	recoil.kick()
	recoil.tick(0.05)
	assert_almost_eq(recoil.offset, 0.02 * exp(-10.0 * 0.05), EPS)
	assert_eq(Recoil.RECOVERY_RATE, 10.0)


func test_ninety_percent_recovered_after_ln10_over_rate() -> void:
	recoil.kick()
	recoil.tick(log(10.0) / Recoil.RECOVERY_RATE)
	assert_almost_eq(recoil.offset, 0.002, EPS)


func test_decay_does_not_depend_on_the_frame_rate() -> void:
	var coarse := Recoil.new(0.02, 0.05)
	coarse.kick()
	coarse.tick(0.1)
	recoil.kick()
	for i in 10:
		recoil.tick(0.01)
	assert_almost_eq(recoil.offset, coarse.offset, EPS, "ten 10 ms frames = one 100 ms frame")


func test_snaps_to_exactly_zero_once_negligible() -> void:
	recoil.kick()
	recoil.tick(5.0)
	assert_eq(recoil.offset, 0.0)
	recoil.tick(0.1)
	assert_eq(recoil.offset, 0.0, "and stays there")


func test_a_non_positive_delta_changes_nothing() -> void:
	recoil.kick()
	recoil.tick(0.0)
	recoil.tick(-1.0)
	assert_almost_eq(recoil.offset, 0.02, EPS)
