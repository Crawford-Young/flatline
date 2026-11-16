class_name Weapon
extends RefCounted
## Fire cooldown driven by a rate of fire (shots per second), a magazine and a reload. Each shot
## spends a round; the shot that empties the magazine starts the reload, firing is blocked while
## it runs, and it refills the whole magazine when its time ends.

const MIN_FIRE_RATE := 0.01
const MIN_MAGAZINE := 1  ## rounds; a magazine always holds at least one
## Absorbs float drift so a cooldown or reload that is due is not held one more tick.
const READY_EPSILON := 0.00001

const FIRE_RATE := 5.0  ## shots/s
const DAMAGE := 12.0  ## per shot: five kill a 60-health bacterium
const PROJECTILE_SPEED := 90.0  ## m/s
const MAGAZINE_SIZE := 20  ## rounds
const RELOAD_TIME := 1.5  ## s

var fire_rate := FIRE_RATE
var damage := DAMAGE
var projectile_speed := PROJECTILE_SPEED
var magazine_size := MAGAZINE_SIZE
var reload_time := RELOAD_TIME

var _cooldown := 0.0
var _spent := 0  ## rounds fired since the last refill
var _reload_left := 0.0  ## s until the running reload refills the magazine; 0 when none runs


func fire_interval() -> float:
	return 1.0 / maxf(fire_rate, MIN_FIRE_RATE)


## The tick that crosses zero keeps its overshoot (negative) so a shot fired on
## it carries the remainder; an idle weapon drops it on the next tick, so idle
## time never shortens the following gap.
func tick(delta: float) -> void:
	if _cooldown > READY_EPSILON:
		_cooldown -= delta
	else:
		_cooldown = 0.0
	if is_reloading():
		_reload_left -= delta
		if _reload_left <= READY_EPSILON:
			_refill()


func can_fire() -> bool:
	return _cooldown <= READY_EPSILON and not is_reloading() and rounds_left() > 0


func try_fire() -> bool:
	if not can_fire():
		return false
	_cooldown += fire_interval()
	_spent += 1
	if rounds_left() == 0:
		_start_reload()
	return true


## A manual reload: starts only when the magazine is not full and no reload is running.
func try_reload() -> bool:
	if is_reloading() or rounds_left() >= _capacity():
		return false
	_start_reload()
	return true


func rounds_left() -> int:
	return maxi(_capacity() - _spent, 0)


func is_reloading() -> bool:
	return _reload_left > 0.0


## 0 to 1 through the running reload; 0 when none runs.
func reload_progress() -> float:
	if not is_reloading():
		return 0.0
	return clampf(1.0 - _reload_left / reload_time, 0.0, 1.0)


func _capacity() -> int:
	return maxi(magazine_size, MIN_MAGAZINE)


func _start_reload() -> void:
	if reload_time <= READY_EPSILON:
		_refill()
		return
	_reload_left = reload_time


func _refill() -> void:
	_reload_left = 0.0
	_spent = 0
