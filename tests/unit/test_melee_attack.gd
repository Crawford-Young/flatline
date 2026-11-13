extends GutTest
## MeleeAttack: a bite lands at once on entering reach, then no faster than one per interval while in reach.

const TICK := 1.0 / 60.0

var attack: MeleeAttack


func before_each() -> void:
	attack = MeleeAttack.new(10.0, 1.0, 1.5)


func test_keeps_its_tunables() -> void:
	assert_eq(attack.damage, 10.0)
	assert_eq(attack.interval, 1.0)
	assert_eq(attack.reach, 1.5)


func test_reach_is_inclusive() -> void:
	assert_true(attack.in_reach(1.5))
	assert_true(attack.in_reach(0.0))
	assert_false(attack.in_reach(1.5001))


func test_first_bite_lands_at_once_in_reach() -> void:
	assert_true(attack.try_attack(1.0))


func test_out_of_reach_never_bites() -> void:
	for i in 300:
		attack.tick(TICK)
		assert_false(attack.try_attack(1.6))


func test_a_miss_out_of_reach_does_not_spend_the_bite() -> void:
	assert_false(attack.try_attack(3.0))
	assert_true(attack.try_attack(1.0), "still ready when it closes in")


func test_bites_wait_one_interval() -> void:
	assert_true(attack.try_attack(1.0))
	attack.tick(0.5)
	assert_false(attack.try_attack(1.0))
	attack.tick(0.49)
	assert_false(attack.try_attack(1.0))
	attack.tick(0.01)
	assert_true(attack.try_attack(1.0))


func test_sixty_hertz_ticks_bite_every_sixty_ticks() -> void:
	assert_true(attack.try_attack(1.0))
	var bites_at: Array[int] = []
	for i in range(1, 181):
		attack.tick(TICK)
		if attack.try_attack(1.0):
			bites_at.append(i)
	assert_eq(bites_at, [60, 120, 180] as Array[int], "one bite per second, not held a tick by float drift")


func test_bites_over_time_match_the_interval() -> void:
	var bites := 0
	for i in 600:
		attack.tick(TICK)
		if attack.try_attack(1.0):
			bites += 1
	assert_eq(bites, 10, "ten seconds at one bite per second")


func test_leaving_reach_does_not_reset_the_interval() -> void:
	assert_true(attack.try_attack(1.0))
	attack.tick(0.3)
	assert_false(attack.try_attack(5.0))
	attack.tick(0.3)
	assert_false(attack.try_attack(1.0), "darting out and back in does not bite early")


func test_idle_time_is_not_banked() -> void:
	attack.tick(100.0)
	assert_true(attack.try_attack(1.0))
	assert_false(attack.try_attack(1.0), "one bite, not a burst")
