extends GutTest

var wd := WaveDirector.new()


func before_each() -> void:
	wd.base_count = 3
	wd.growth = 2
	wd.spawn_interval = 1.0
	wd.intermission = 5.0
	wd.initial_delay = 2.0
	wd.reset()


## Ticks in small steps, returning total spawned.
func _run(seconds: float, step := 0.1) -> int:
	var total := 0
	var t := 0.0
	while t < seconds - 0.00001:
		total += wd.tick(step)
		t += step
	return total


func test_enemies_in_wave_grow_linearly() -> void:
	assert_eq(wd.enemies_in_wave(1), 3)
	assert_eq(wd.enemies_in_wave(2), 5)
	assert_eq(wd.enemies_in_wave(4), 9)


func test_enemies_in_wave_never_below_one() -> void:
	wd.base_count = 0
	wd.growth = -5
	assert_eq(wd.enemies_in_wave(3), 1)


func test_starts_in_intermission_at_wave_zero() -> void:
	assert_eq(wd.wave_number, 0)
	assert_eq(wd.state, WaveDirector.State.INTERMISSION)
	assert_eq(wd.enemies_alive, 0)


func test_no_spawn_during_initial_delay_then_wave_one_starts() -> void:
	assert_eq(wd.tick(1.9), 0)
	assert_eq(wd.wave_number, 0)
	assert_eq(wd.tick(0.2), 1)
	assert_eq(wd.wave_number, 1)
	assert_eq(wd.state, WaveDirector.State.ACTIVE)
	assert_eq(wd.enemies_alive, 1)


func test_spawns_are_paced_by_interval() -> void:
	wd.tick(2.0)
	assert_eq(wd.enemies_alive, 1)
	assert_eq(wd.tick(0.5), 0)
	assert_eq(wd.tick(0.5), 1)
	assert_eq(wd.enemies_alive, 2)


func test_never_over_spawns_the_wave() -> void:
	wd.tick(2.0)
	assert_eq(_run(30.0), 2)
	assert_eq(wd.enemies_alive, 3)


func test_large_delta_spawns_whole_wave_exactly_once() -> void:
	assert_eq(wd.tick(1000.0), 3)
	assert_eq(wd.wave_number, 1)
	assert_eq(wd.enemies_alive, 3)
	assert_eq(wd.tick(1000.0), 0)


func test_large_delta_partial_spawn_carries_intermission_leftover() -> void:
	# 2.0 delay + 1.5 spare: first spawn at wave start, second at +1.0.
	assert_eq(wd.tick(3.5), 2)


func test_wave_does_not_end_until_all_spawned_and_killed() -> void:
	wd.tick(2.0)
	wd.notify_enemy_killed()
	assert_eq(wd.state, WaveDirector.State.ACTIVE)
	assert_eq(wd.enemies_alive, 0)
	wd.tick(1.0)
	assert_eq(wd.state, WaveDirector.State.ACTIVE)


func test_wave_ends_then_intermission_then_next_wave_is_bigger() -> void:
	wd.tick(1000.0)
	for i in 3:
		wd.notify_enemy_killed()
	assert_eq(wd.state, WaveDirector.State.INTERMISSION)
	assert_eq(wd.enemies_alive, 0)
	assert_eq(wd.tick(4.9), 0)
	assert_eq(wd.wave_number, 1)
	assert_eq(wd.tick(0.2), 1)
	assert_eq(wd.wave_number, 2)
	assert_eq(wd.state, WaveDirector.State.ACTIVE)
	assert_eq(wd.tick(1000.0), 4)
	assert_eq(wd.enemies_in_wave(2), 5)


func test_extra_kill_notifications_do_not_go_negative() -> void:
	wd.notify_enemy_killed()
	assert_eq(wd.enemies_alive, 0)
	assert_eq(wd.state, WaveDirector.State.INTERMISSION)


func test_kill_during_intermission_after_a_wave_is_ignored() -> void:
	wd.tick(1000.0)
	for i in 3:
		wd.notify_enemy_killed()
	wd.notify_enemy_killed()
	assert_eq(wd.enemies_alive, 0)
	assert_eq(wd.state, WaveDirector.State.INTERMISSION)


func test_enemies_remaining_to_spawn() -> void:
	wd.tick(2.0)
	assert_eq(wd.enemies_remaining_to_spawn(), 2)
	wd.tick(1000.0)
	assert_eq(wd.enemies_remaining_to_spawn(), 0)


func test_nothing_remains_to_spawn_between_waves() -> void:
	assert_eq(wd.state, WaveDirector.State.INTERMISSION)
	assert_eq(wd.enemies_remaining_to_spawn(), 0, "before the first wave")


func test_zero_spawn_interval_releases_the_wave_and_never_over_spawns() -> void:
	wd.spawn_interval = 0.0
	var first := wd.tick(2.0)
	assert_eq(first, 1, "the first enemy spawns the moment the wave starts")
	var total := first + wd.tick(0.1)
	assert_eq(total, 3, "a zero interval releases the rest of the wave on the next tick")
	assert_eq(wd.tick(1000.0), 0, "and never more than the wave holds")
	assert_eq(wd.enemies_alive, 3)


func test_without_a_limit_a_wave_left_alive_waits_for_ever() -> void:
	wd.tick(1000.0)
	for i in 50:
		assert_eq(wd.tick(100.0), 0)
	assert_eq(wd.wave_number, 1)


func test_with_a_limit_the_next_wave_comes_though_some_are_left() -> void:
	wd.wave_limit = 30.0
	wd.tick(2.0)
	wd.tick(10.0)
	assert_eq(wd.enemies_alive, 3)
	assert_almost_eq(wd.next_wave_in(), 20.0, 0.001)
	wd.tick(19.9)
	assert_eq(wd.wave_number, 1)
	assert_eq(wd.tick(0.2), 1, "its first enemy comes as it starts")
	assert_eq(wd.wave_number, 2)
	assert_eq(wd.enemies_alive, 4)
	assert_almost_eq(wd.next_wave_in(), 30.0, 0.001)


func test_with_a_limit_a_cleared_wave_still_brings_the_next_after_the_pause() -> void:
	wd.wave_limit = 30.0
	wd.tick(2.0)
	wd.tick(10.0)
	for i in 3:
		wd.notify_enemy_killed()
	assert_almost_eq(wd.next_wave_in(), wd.intermission, 0.001)
	wd.tick(wd.intermission)
	assert_eq(wd.wave_number, 2)


func test_a_limit_shorter_than_the_spawning_waits_for_the_whole_wave() -> void:
	wd.wave_limit = 0.1
	wd.spawn_interval = 1.0
	wd.tick(2.0)
	wd.tick(1.0)
	assert_eq(wd.wave_number, 1)
	assert_eq(wd.next_wave_in(), 0.0)
	wd.tick(1.0)
	wd.tick(0.1)
	assert_eq(wd.wave_number, 2)


func test_cleared_comes_once_when_none_is_alive_or_to_come() -> void:
	watch_signals(wd)
	wd.tick(2.0)
	wd.notify_enemy_killed()
	assert_signal_not_emitted(wd, "cleared", "two are still to come")
	wd.tick(1000.0)
	wd.notify_enemy_killed()
	assert_signal_not_emitted(wd, "cleared")
	wd.notify_enemy_killed()
	wd.notify_enemy_killed()
	assert_signal_emit_count(wd, "cleared", 1)
