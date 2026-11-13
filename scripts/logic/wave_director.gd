class_name WaveDirector
extends RefCounted
## Escalating waves. tick(delta) returns how many enemies to spawn right now.

enum State { INTERMISSION, ACTIVE }

const MIN_SPAWN_INTERVAL := 0.001

## Enemies in wave n = base_count + growth * (n - 1), never below 1.
var base_count := 5
var growth := 2
var spawn_interval := 0.8
var intermission := 4.0
var initial_delay := 2.0

var wave_number := 0
var enemies_alive := 0
var state := State.INTERMISSION

var _timer := 0.0
var _spawn_accum := 0.0
var _spawned := 0


func _init() -> void:
	reset()


## Back to wave 0, counting down initial_delay (call after changing initial_delay).
func reset() -> void:
	wave_number = 0
	enemies_alive = 0
	state = State.INTERMISSION
	_timer = initial_delay
	_spawn_accum = 0.0
	_spawned = 0


func enemies_in_wave(n: int) -> int:
	return maxi(base_count + growth * (n - 1), 1)


func enemies_remaining_to_spawn() -> int:
	if state != State.ACTIVE:
		return 0
	return enemies_in_wave(wave_number) - _spawned


func notify_enemy_killed() -> void:
	enemies_alive = maxi(enemies_alive - 1, 0)
	if state == State.ACTIVE and enemies_alive == 0 and enemies_remaining_to_spawn() == 0:
		state = State.INTERMISSION
		_timer = intermission


func tick(delta: float) -> int:
	var remaining := delta
	if state == State.INTERMISSION:
		_timer -= delta
		if _timer > 0.0:
			return 0
		remaining = -_timer
		_start_next_wave()
	_spawn_accum += remaining
	# The floor keeps a zero or negative interval from dividing by zero: the
	# wave then releases as fast as the per-wave cap allows.
	var interval := _interval()
	var due := int(_spawn_accum / interval)
	var count := mini(due, enemies_remaining_to_spawn())
	_spawn_accum = maxf(_spawn_accum - float(count) * interval, 0.0)
	_spawned += count
	enemies_alive += count
	return count


func _start_next_wave() -> void:
	wave_number += 1
	state = State.ACTIVE
	_spawned = 0
	# The first enemy spawns the moment the wave starts.
	_spawn_accum = _interval()


func _interval() -> float:
	return maxf(spawn_interval, MIN_SPAWN_INTERVAL)
