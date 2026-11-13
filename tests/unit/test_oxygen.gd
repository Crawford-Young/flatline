extends GutTest

var ox: Oxygen


func before_each() -> void:
	ox = Oxygen.new()


func test_starts_full() -> void:
	assert_eq(ox.level, Oxygen.MAX_LEVEL)
	assert_false(ox.is_depleted())


func test_holds_at_100_with_all_tissue_healthy() -> void:
	for i in 600:
		ox.tick(0.1, 1.0)
	assert_eq(ox.level, 100.0)


func test_falls_once_a_third_of_tissue_is_lost() -> void:
	ox.tick(1.0, 0.6)
	assert_lt(ox.level, 100.0)


func test_roughly_two_thirds_healthy_is_near_break_even() -> void:
	ox.tick(10.0, 2.0 / 3.0)
	assert_almost_eq(ox.level, 100.0, 0.01)


func test_formula_matches_spec() -> void:
	ox.supply_rate = 2.0
	ox.consumption_rate = 1.0
	ox.level = 50.0
	ox.tick(2.0, 0.25)
	# (2 * 0.25 - 1) * 2 = -1
	assert_almost_eq(ox.level, 49.0, 0.0001)


func test_rises_when_supply_exceeds_consumption() -> void:
	ox.level = 50.0
	ox.tick(1.0, 1.0)
	assert_gt(ox.level, 50.0)


func test_clamps_at_zero_and_reports_depleted() -> void:
	ox.tick(1000.0, 0.0)
	assert_eq(ox.level, 0.0)
	assert_true(ox.is_depleted())


func test_fraction_is_clamped_to_unit_range() -> void:
	var over := Oxygen.new()
	var one := Oxygen.new()
	over.level = 50.0
	one.level = 50.0
	over.tick(1.0, 5.0)
	one.tick(1.0, 1.0)
	assert_eq(over.level, one.level)
	var under := Oxygen.new()
	var zero := Oxygen.new()
	under.tick(1.0, -3.0)
	zero.tick(1.0, 0.0)
	assert_eq(under.level, zero.level)
