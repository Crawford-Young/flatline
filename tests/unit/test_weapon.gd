extends GutTest

var weapon: Weapon


func before_each() -> void:
	weapon = Weapon.new()
	weapon.magazine_size = 100000  # these pin the fire rate; test_weapon_magazine pins the magazine


func test_ready_to_fire_initially() -> void:
	assert_true(weapon.can_fire())


func test_try_fire_succeeds_then_cools_down() -> void:
	assert_true(weapon.try_fire())
	assert_false(weapon.can_fire())
	assert_false(weapon.try_fire())


func test_fires_again_after_one_interval() -> void:
	weapon.fire_rate = 4.0
	weapon.try_fire()
	weapon.tick(0.2)
	assert_false(weapon.can_fire())
	weapon.tick(0.05)
	assert_true(weapon.can_fire())
	assert_true(weapon.try_fire())


func test_shots_over_time_match_rate_of_fire() -> void:
	weapon.fire_rate = 5.0
	var shots := 0
	for i in 100:
		weapon.tick(0.1)
		if weapon.try_fire():
			shots += 1
	# 10 seconds at 5/s is about 50 shots.
	assert_between(shots, 49, 51)


func test_tick_does_not_bank_idle_time() -> void:
	weapon.fire_rate = 2.0
	weapon.tick(100.0)
	assert_true(weapon.try_fire())
	assert_false(weapon.try_fire())


func test_zero_rate_does_not_divide_by_zero() -> void:
	weapon.fire_rate = 0.0
	assert_true(weapon.try_fire())
	assert_false(weapon.can_fire())
	assert_true(is_finite(weapon.fire_interval()))


func test_exposes_damage_and_projectile_speed() -> void:
	assert_gt(weapon.damage, 0.0)
	assert_gt(weapon.projectile_speed, 0.0)


func test_held_fire_at_60hz_delivers_the_full_rate() -> void:
	weapon.fire_rate = 6.0
	var shots := 0
	for i in 600:
		if weapon.try_fire():
			shots += 1
		weapon.tick(1.0 / 60.0)
	assert_eq(shots, 60, "10 s held at 6 shots/s is 60 shots, not 55")


func test_idle_weapon_does_not_bank_time_toward_the_next_gap() -> void:
	weapon.fire_rate = 2.0
	weapon.tick(10.0)
	weapon.tick(10.0)
	assert_true(weapon.try_fire())
	weapon.tick(0.49)
	assert_false(weapon.can_fire(), "the gap after an idle spell is still a full interval")
