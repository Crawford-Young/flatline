extends GutTest
## MeleeAttack: in reach it winds up, then the bite lands only if the victim is still in reach as the
## wind-up ends (else it whiffs); a bite, a whiff or a cancelled wind-up is followed by a recovery.

const TICK := 1.0 / 60.0
const NEAR := 1.0
const FAR := 5.0
const BITE := MeleeAttack.Result.BITE
const WHIFF := MeleeAttack.Result.WHIFF
const NONE := MeleeAttack.Result.NONE

var attack: MeleeAttack


func before_each() -> void:
	# 10 damage, 0.45 s wind-up (27 ticks at 60 Hz), 0.9 s recovery (54 ticks), 1.5 m reach
	attack = MeleeAttack.new(10.0, 0.45, 0.9, 1.5)


## Steps `n` ticks at `distance`, returning the tick numbers (1-based) of every bite and whiff.
func _run(n: int, distance: float) -> Dictionary:
	var out := {BITE: [] as Array[int], WHIFF: [] as Array[int]}
	for i in range(1, n + 1):
		var result := attack.step(TICK, distance)
		if result != NONE:
			out[result].append(i)
	return out


func test_keeps_its_tunables() -> void:
	assert_eq(attack.damage, 10.0)
	assert_eq(attack.wind_up, 0.45)
	assert_eq(attack.recovery, 0.9)
	assert_eq(attack.reach, 1.5)


## Steps in reach until a wind-up starts; returns how many steps that took (600 means never).
func _ticks_until_wind_up() -> int:
	for i in range(1, 600):
		attack.step(TICK, NEAR)
		if attack.is_winding_up():
			return i
	return 600


func test_reach_is_inclusive() -> void:
	assert_true(attack.in_reach(1.5))
	assert_true(attack.in_reach(0.0))
	assert_false(attack.in_reach(1.5001))


func test_entering_reach_starts_a_wind_up_not_a_bite() -> void:
	assert_false(attack.is_winding_up())
	assert_eq(attack.step(TICK, NEAR), NONE, "no instant bite")
	assert_true(attack.is_winding_up())


func test_out_of_reach_never_winds_up() -> void:
	var out := _run(300, 1.6)
	assert_eq(out[BITE].size() + out[WHIFF].size(), 0)
	assert_false(attack.is_winding_up())


func test_the_bite_lands_one_wind_up_after_it_starts() -> void:
	attack.step(TICK, NEAR)  # tick 0 starts it
	var out := _run(27, NEAR)
	assert_eq(out[BITE], [27] as Array[int], "0.45 s at 60 Hz, not held a tick by float drift")
	assert_eq(_ticks_until_wind_up(), 54, "a bite recovers for 0.9 s")


func test_a_victim_gone_from_reach_as_the_wind_up_ends_is_a_whiff() -> void:
	attack.step(TICK, NEAR)
	_run(10, NEAR)
	var out := _run(17, FAR)  # dashed away mid wind-up
	assert_eq(out[BITE].size(), 0)
	assert_eq(out[WHIFF], [17] as Array[int], "it commits: the jaws still close, on nothing")
	assert_eq(_ticks_until_wind_up(), 54, "a whiff recovers too")


func test_only_the_moment_the_wind_up_ends_decides() -> void:
	attack.step(TICK, NEAR)
	_run(20, FAR)
	var out := _run(7, NEAR)  # out and back in before the jaws close
	assert_eq(out[BITE], [7] as Array[int])


func test_bites_follow_a_recovery_once_per_cycle() -> void:
	var out := _run(600, NEAR)
	# Starts on tick 1, bites 27 ticks later, then every 81 ticks (1.35 s): 28, 109, ... 595.
	assert_eq(out[BITE], [28, 109, 190, 271, 352, 433, 514, 595] as Array[int])
	assert_eq(out[WHIFF].size(), 0)


func test_after_a_whiff_it_recovers_before_winding_up_again() -> void:
	attack.step(TICK, NEAR)
	_run(27, FAR)  # whiff on the 27th
	_run(53, NEAR)
	assert_false(attack.is_winding_up(), "still recovering 53 ticks on")
	attack.step(TICK, NEAR)
	assert_true(attack.is_winding_up(), "0.9 s after the whiff it winds up again")


func test_cancel_stops_a_wind_up_and_starts_the_recovery() -> void:
	attack.step(TICK, NEAR)
	_run(10, NEAR)
	assert_true(attack.cancel())
	assert_false(attack.is_winding_up())
	var out := _run(81, NEAR)
	# Recovery 54 ticks from the cancel, then a fresh 27-tick wind-up.
	assert_eq(out[BITE], [54 + 27] as Array[int])


func test_cancel_does_nothing_unless_winding_up() -> void:
	assert_false(attack.cancel(), "ready: nothing to cancel")
	attack.step(TICK, NEAR)
	assert_true(attack.is_winding_up(), "and no recovery was started")
	_run(27, NEAR)
	assert_false(attack.cancel(), "recovering: nothing to cancel")
	var out := _run(81, NEAR)
	assert_eq(out[BITE], [81] as Array[int], "the recovery runs its course unchanged")


func test_wind_up_progress_runs_from_zero_to_one() -> void:
	assert_eq(attack.wind_up_progress(), 0.0, "ready")
	attack.step(TICK, NEAR)
	assert_eq(attack.wind_up_progress(), 0.0, "just started")
	attack.step(0.225, NEAR)
	assert_almost_eq(attack.wind_up_progress(), 0.5, 0.0001)
	attack.step(0.2249, NEAR)
	assert_almost_eq(attack.wind_up_progress(), 1.0, 0.001)
	attack.step(0.001, NEAR)
	assert_eq(attack.wind_up_progress(), 0.0, "resolved: recovering")


func test_a_zero_wind_up_bites_on_the_next_tick_without_nan() -> void:
	attack.wind_up = 0.0
	attack.step(TICK, NEAR)
	assert_eq(attack.wind_up_progress(), 0.0, "finite with nothing to divide by")
	assert_eq(attack.step(TICK, NEAR), BITE)


func test_a_long_tick_carries_its_overshoot_into_the_recovery() -> void:
	attack.step(TICK, NEAR)
	assert_eq(attack.step(1.0, NEAR), BITE, "one bite, however long the tick")
	assert_eq(attack.step(0.34, NEAR), NONE)
	assert_false(attack.is_winding_up(), "0.9 - 0.55 = 0.35 s of recovery left")
	attack.step(0.01, NEAR)
	assert_true(attack.is_winding_up())


func test_idle_time_is_not_banked() -> void:
	attack.step(100.0, FAR)
	assert_eq(attack.step(TICK, NEAR), NONE, "a long wait still winds up first")
	assert_true(attack.is_winding_up())
