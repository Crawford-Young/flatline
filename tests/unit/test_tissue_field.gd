extends GutTest


func test_all_units_living_initially() -> void:
	var t := TissueField.new(5, 10.0)
	assert_eq(t.unit_count(), 5)
	assert_eq(t.healthy_fraction(), 1.0)
	assert_eq(t.living_indices(), [0, 1, 2, 3, 4])


func test_damage_kills_a_unit_and_reports_it() -> void:
	var t := TissueField.new(4, 10.0)
	assert_false(t.damage(1, 4.0))
	assert_true(t.damage(1, 6.0))
	assert_eq(t.living_indices(), [0, 2, 3])
	assert_almost_eq(t.healthy_fraction(), 0.75, 0.0001)


func test_damage_to_dead_unit_is_not_a_kill() -> void:
	var t := TissueField.new(2, 10.0)
	t.damage(0, 10.0)
	assert_false(t.damage(0, 10.0))


func test_out_of_range_index_is_ignored() -> void:
	var t := TissueField.new(2, 10.0)
	assert_false(t.damage(-1, 99.0))
	assert_false(t.damage(2, 99.0))
	assert_eq(t.healthy_fraction(), 1.0)


func test_all_dead_gives_zero_fraction() -> void:
	var t := TissueField.new(3, 1.0)
	for i in 3:
		t.damage(i, 1.0)
	assert_eq(t.healthy_fraction(), 0.0)
	assert_eq(t.living_indices(), [])


func test_empty_field_is_zero_fraction_not_a_crash() -> void:
	var t := TissueField.new(0)
	assert_eq(t.healthy_fraction(), 0.0)


func test_health_of_exposes_unit_health() -> void:
	var t := TissueField.new(2, 10.0)
	t.damage(0, 3.0)
	assert_eq(t.health_of(0).current, 7.0)
	assert_eq(t.health_of(1).current, 10.0)


func test_heal_worst_takes_the_dead_first_then_the_most_hurt() -> void:
	var field := TissueField.new(4, 100.0)
	field.damage(0, 30.0)
	field.damage(2, 100.0)
	field.damage(3, 60.0)
	assert_eq(field.heal_worst(), 2)
	assert_eq(field.health_of(2).current, 100.0)
	assert_eq(field.heal_worst(), 3)
	assert_eq(field.heal_worst(), 0)
	assert_eq(field.heal_worst(), -1, "none is hurt")
	assert_eq(field.healthy_fraction(), 1.0)
