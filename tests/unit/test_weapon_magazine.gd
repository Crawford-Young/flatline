extends GutTest
## Weapon magazine and reload: each shot spends a round, the emptying shot starts the reload, a
## manual reload needs a partial magazine and no reload running, and the reload refills it all.

var weapon: Weapon


func before_each() -> void:
	weapon = Weapon.new()
	weapon.magazine_size = 3
	weapon.reload_time = 1.0


func _fire_ready() -> bool:
	weapon.tick(10.0)
	weapon.tick(0.0)
	return weapon.try_fire()


func test_defaults_are_the_named_feel_constants() -> void:
	var fresh := Weapon.new()
	assert_eq(fresh.fire_rate, 5.0)
	assert_eq(fresh.damage, 12.0)
	assert_eq(fresh.projectile_speed, 90.0)
	assert_eq(fresh.magazine_size, 20)
	assert_eq(fresh.reload_time, 1.5)
	assert_eq(fresh.rounds_left(), 20, "starts full")
	assert_false(fresh.is_reloading())
	assert_eq(fresh.reload_progress(), 0.0)


func test_each_shot_spends_one_round() -> void:
	assert_true(_fire_ready())
	assert_eq(weapon.rounds_left(), 2)
	assert_false(weapon.is_reloading())


func test_the_shot_that_empties_the_magazine_starts_the_reload() -> void:
	for i in 3:
		assert_true(_fire_ready(), "shot %d" % i)
	assert_eq(weapon.rounds_left(), 0)
	assert_true(weapon.is_reloading(), "automatic reload")
	weapon.tick(weapon.fire_interval() + 0.01)  # the cooldown is over, the 1 s reload is not
	assert_true(weapon.is_reloading())
	assert_false(weapon.try_fire(), "no firing while reloading")


func test_the_reload_refills_the_whole_magazine_when_its_time_ends() -> void:
	_fire_ready()
	assert_true(weapon.try_reload())
	weapon.tick(0.5)
	assert_almost_eq(weapon.reload_progress(), 0.5, 0.0001)
	assert_false(weapon.try_fire(), "blocked while reloading")
	assert_eq(weapon.rounds_left(), 2, "the old rounds stay until it ends")
	for i in 30:
		weapon.tick(1.0 / 60.0)
	assert_false(weapon.is_reloading(), "1 s at 60 Hz ends it despite float drift")
	assert_eq(weapon.rounds_left(), 3)
	assert_eq(weapon.reload_progress(), 0.0)
	assert_true(weapon.try_fire())


func test_a_manual_reload_needs_a_partial_magazine_and_no_reload_running() -> void:
	assert_false(weapon.try_reload(), "full: nothing to reload")
	_fire_ready()
	assert_true(weapon.try_reload())
	assert_false(weapon.try_reload(), "already reloading")


func test_a_zero_reload_time_refills_at_once() -> void:
	weapon.reload_time = 0.0
	_fire_ready()
	assert_true(weapon.try_reload())
	assert_false(weapon.is_reloading())
	assert_eq(weapon.rounds_left(), 3)


func test_a_magazine_below_one_still_holds_one_round() -> void:
	weapon.magazine_size = 0
	assert_eq(weapon.rounds_left(), 1)
	assert_true(_fire_ready())
	assert_true(weapon.is_reloading())
