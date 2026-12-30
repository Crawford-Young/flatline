extends GutTest


func test_starts_full() -> void:
	var h := Health.new(50.0)
	assert_eq(h.max_health, 50.0)
	assert_eq(h.current, 50.0)
	assert_false(h.is_dead())


func test_damage_reduces_current() -> void:
	var h := Health.new(10.0)
	assert_false(h.damage(3.0))
	assert_eq(h.current, 7.0)


func test_damage_clamps_at_zero_and_reports_killing_blow() -> void:
	var h := Health.new(10.0)
	assert_true(h.damage(25.0))
	assert_eq(h.current, 0.0)
	assert_true(h.is_dead())


func test_exact_lethal_damage_is_the_killing_blow() -> void:
	var h := Health.new(10.0)
	assert_true(h.damage(10.0))


func test_damage_after_death_is_a_noop_and_not_a_killing_blow() -> void:
	var h := Health.new(10.0)
	h.damage(10.0)
	assert_false(h.damage(5.0))
	assert_eq(h.current, 0.0)


func test_negative_or_zero_damage_ignored() -> void:
	var h := Health.new(10.0)
	assert_false(h.damage(-4.0))
	assert_false(h.damage(0.0))
	assert_eq(h.current, 10.0)


func test_default_max_health() -> void:
	assert_eq(Health.new().max_health, Health.DEFAULT_MAX)


func test_restore_fills_it_up_from_death_too() -> void:
	var h := Health.new(50.0)
	h.damage(50.0)
	h.restore()
	assert_eq(h.current, 50.0)
	assert_false(h.is_dead())
