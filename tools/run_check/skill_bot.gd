extends "res://tools/run_check/run_bot.gd"
## Plays like a person of a stated skill. It knows only the bacteria that a 16:9 screen has shown it, each
## as it was one reaction time ago, and forgets one it has not seen for MEMORY. It turns no faster than a
## hand does, and its crosshair strays from where it means to aim by a stated error on top of that. When the
## game marks the tissue being bitten, it goes and looks there once it knows of no bacterium.

## reaction: s from seeing something to acting on it, and to turn from one target to another.
## aim_error: degrees, the standard deviation of the crosshair's stray on each axis.
## turn: degrees/s, the fastest it turns.
## dodge: share of the wind-ups it sees near it that it tries to dash out of.
## keep_off: m, nearer than this it backs away.
## spare: bacteria it leaves alive, to circle round the last of them; 0 fights on.
## all: whether it knows where every bacterium is, through walls and behind it. No person does: `perfect` is
## there to show how far this way of playing gets without a mistake. Better tactics would last longer.
const PLAYERS := {
	"sharp": {
		"reaction": 0.2, "aim_error": 0.8, "turn": 360.0, "dodge": 1.0, "keep_off": 7.0, "spare": 0, "all": false},
	"middling": {
		"reaction": 0.3, "aim_error": 2.0, "turn": 220.0, "dodge": 0.6, "keep_off": 6.0, "spare": 0, "all": false},
	"sloppy": {
		"reaction": 0.42, "aim_error": 4.0, "turn": 140.0, "dodge": 0.25, "keep_off": 4.0, "spare": 0, "all": false},
	"circler": {
		"reaction": 0.3, "aim_error": 2.0, "turn": 220.0, "dodge": 0.6, "keep_off": 6.0, "spare": 1, "all": false},
	"perfect": {
		"reaction": 0.0, "aim_error": 0.0, "turn": 1440.0, "dodge": 1.0, "keep_off": 7.0, "spare": 0, "all": true}}

const ASPECT := 16.0 / 9.0  ## of the player's screen; the headless one is square
const MEMORY := 1.5  ## s it goes on knowing where a bacterium it no longer sees was
const STRAY_TIME := 0.25  ## s in which the crosshair's stray changes
const TURN_GAIN := 0.5  ## share of the angle left that one tick closes, up to the turn speed
const SEARCH_SHARE := 0.35  ## of the turn speed, while nothing is in view
const SWITCH_GAIN := 4.0  ## m nearer another must be to be worth turning to
const TURN_COST := 6.0  ## m of distance that a radian of turning is worth, choosing a target
const HIDDEN_COST := 10.0  ## m that being out of view is worth
const CLOSE := 2.6  ## m; a wind-up this near may be meant for the player
const SPARE_NEAR := 4.0  ## m; the circler keeps its last bacterium between these, inside the 8 m it chases from
const SPARE_FAR := 6.0  ## m

var skill := {}

var _sights := {}  ## bacterium instance id -> its last sightings, oldest first: {tick, at, velocity, winding}
var _target: Bacterium
var _had_target := false  ## a tick ago; the target itself may have been freed since
var _start_tick := 0  ## when it has turned its mind to its new target
var _met := {}  ## instance id -> true for every bacterium it has ever noticed
var _aim := Vector2.ZERO  ## yaw and pitch it means to look at, before the stray
var _stray := Vector2.ZERO
var _marks: BiteMarks  ## null under rules without them
var _marked := -1  ## the unit it is on its way to, or -1
var _dodged := {}  ## bacterium instance id -> the tick of the wind-up it has already decided about


func play_as(main: Node, player_name: String, run_seed: int) -> void:
	play(main, Style.DEFEND, run_seed)
	skill = PLAYERS[player_name]
	_sights.clear()
	_dodged.clear()
	_met.clear()
	_target = null
	_had_target = false
	_start_tick = 0
	_marks = main.get_node_or_null("BiteMarks")
	_marked = -1
	_aim = Vector2(_player.yaw, _player.pitch)
	_stray = Vector2.ZERO


## Whether the player has noticed it and still has it in mind.
func knows(bacterium: Bacterium) -> bool:
	return not _sight(bacterium).is_empty()


## Whether the player has ever noticed it, even if it has lost sight of it since.
func has_met(bacterium: Bacterium) -> bool:
	return _met.has(bacterium.get_instance_id())


func is_target(bacterium: Bacterium) -> bool:
	return bacterium == _target


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player):
		return
	_tick += 1
	_look_out()
	_choose_target()
	if _tick % RETHINK == 1:
		_wish = _choose_direction(_target)
	_aim_and_fire(delta)
	_dodge()
	_swim(_wish)


## Only those it knows of: it steers clear of no others.
func _living() -> Array[Bacterium]:
	return super().filter(knows)


# --- what it knows ---

func _look_out() -> void:
	var living := super._living()
	var alive := {}
	for bacterium in living:
		var id := bacterium.get_instance_id()
		alive[id] = true
		var seen: bool = _sees(bacterium) and (skill.all or _on_screen(bacterium.global_position))
		if seen or skill.all:
			var sights: Array = _sights.get_or_add(id, [])
			sights.append({"tick": _tick, "at": bacterium.global_position, "velocity": bacterium.velocity,
				"winding": bacterium.attack.is_winding_up(), "seen": seen})
	for id: int in _sights.keys():
		var sights: Array = _sights[id]
		if not alive.has(id) or _tick - sights.back().tick > _ticks(MEMORY):
			_sights.erase(id)
			_dodged.erase(id)
			continue
		while sights.size() > 1 and _tick - sights[1].tick >= _ticks(skill.reaction):
			sights.pop_front()
		if _tick - sights[0].tick >= _ticks(skill.reaction):
			_met[id] = true


## The newest sighting it has had time to react to, or {}.
func _sight(bacterium: Bacterium) -> Dictionary:
	var sights: Array = _sights.get(bacterium.get_instance_id(), [])
	if sights.is_empty() or _tick - sights[0].tick < _ticks(skill.reaction):
		return {}
	return sights[0]


## Whether it is still in view, as far as the player can tell yet.
func _in_view(bacterium: Bacterium) -> bool:
	var sight := _sight(bacterium)
	return not sight.is_empty() and sight.seen and _tick - sight.tick <= _ticks(skill.reaction)


func _on_screen(at: Vector3) -> bool:
	var local := _camera.global_transform.affine_inverse() * at
	var top := -local.z * tan(deg_to_rad(_camera.fov) / 2.0)
	return local.z < 0.0 and absf(local.y) < top and absf(local.x) < top * ASPECT


func _ticks(seconds: float) -> int:
	return roundi(seconds * Engine.physics_ticks_per_second)


# --- what it does ---

func _choose_target() -> void:
	_pick_target()
	_marked = _pick_mark()
	_had_target = _target != null


func _pick_target() -> void:
	var best: Bacterium = null
	if not _spares():
		for bacterium in _living():
			if best == null or _cost(bacterium) < _cost(best):
				best = bacterium
	if not is_instance_valid(_target) or _target.is_queued_for_deletion() or not knows(_target):
		_target = null
	if best == _target or (_target != null and best != null and _cost(best) > _cost(_target) - SWITCH_GAIN):
		return
	_target = best
	# With nothing else to do, noticing it was the whole reaction.
	_start_tick = _tick + (_ticks(skill.reaction) if _had_target else 0)


## The marked unit it heads for: the same one while its mark is up, else the nearest it has had time to notice.
func _pick_mark() -> int:
	if _marks == null or _target != null or _spares():
		return -1
	var best := -1
	for unit in _marks.watch.units(skill.reaction):
		if unit == _marked:
			return unit
		if best < 0 or _to_unit(unit).length() < _to_unit(best).length():
			best = unit
	return best


func _to_unit(unit: int) -> Vector3:
	return _player.get_node("../Tissue/Tissue%d" % unit).global_position - _player.global_position


## Whether only the bacteria it leaves alive are left. Waves have a known size, so a player can count.
func _spares() -> bool:
	var waves: WaveDirector = _player.get_parent().wave_director
	return skill.spare > 0 and waves.enemies_alive + waves.enemies_remaining_to_spawn() <= skill.spare


func _cost(bacterium: Bacterium) -> float:
	var to := _camera.global_position.direction_to(_sight(bacterium).at)
	var hidden := 0.0 if _in_view(bacterium) else HIDDEN_COST
	return _distance(bacterium) + TURN_COST * to.angle_to(-_camera.global_basis.z) + hidden


func _choose_direction(target: Bacterium) -> Vector3:
	if target == null and _marked >= 0:
		var to_unit := _to_unit(_marked)
		return to_unit.normalized() if to_unit.length() > FAR and _open(to_unit.normalized()) else _to_centre()
	if target == null:
		return _circle() if _spares() else _to_centre()
	var to := (target.global_position - _player.global_position).normalized()
	if _distance(target) < skill.keep_off:
		return _clearest_direction()
	if _distance(target) > FAR or not _sees(target):
		return to if _open(to) else _clearest_direction()
	if _rng.randf() < 0.1:
		_orbit = -_orbit
	return to.cross(Vector3.UP).normalized() * _orbit


## Round the last bacterium, near enough that it keeps chasing the player.
func _circle() -> Vector3:
	var last := _nearest()
	if last == null:
		return _to_centre()
	var to := (last.global_position - _player.global_position).normalized()
	if _distance(last) > SPARE_FAR:
		return to
	var on := -to if _distance(last) < SPARE_NEAR else to.cross(Vector3.UP).normalized() * _orbit
	return on if _open(on) else _clearest_direction()


## The middle of the chamber sees the most.
func _to_centre() -> Vector3:
	var to := -_player.global_position
	return to.normalized() if to.length() > 3.0 and _open(to.normalized()) else Vector3.ZERO


func _aim_and_fire(delta: float) -> void:
	var weapon := _player.weapon
	var watched := _nearest() if _target == null and _spares() else _target
	var limit: float = deg_to_rad(skill.turn) * delta
	var wanted := _aim
	if watched == null and _marked >= 0:
		wanted = _towards(_to_unit(_marked))
	elif watched == null:
		# Turns on the spot, nodding, until something shows.
		wanted = Vector2(_aim.x + limit * SEARCH_SHARE / TURN_GAIN, 0.7 * sin(_tick / 90.0))
	elif _tick >= _start_tick:
		var sight := _sight(watched)
		var away := _camera.global_position.distance_to(sight.at)
		var age := float(_tick - sight.tick) / Engine.physics_ticks_per_second
		var ahead: Vector3 = sight.at + sight.velocity * (age + away / weapon.projectile_speed)
		wanted = _towards(ahead - _camera.global_position)
	var left := Vector2(wrapf(wanted.x - _aim.x, -PI, PI), wanted.y - _aim.y)
	_aim += (left * TURN_GAIN).limit_length(limit)
	_set_stray(delta)
	_player.set_look(_aim.x + _stray.x,
		clampf(_aim.y + _stray.y, -SwimControls.MAX_PITCH, SwimControls.MAX_PITCH))

	if _target == null:
		_hold(&"fire", false)
		_hold(KEY_R, weapon.rounds_left() < weapon.magazine_size and not _held.has(KEY_R))
		return
	var off := (Vector2(wrapf(wanted.x - _aim.x, -PI, PI), wanted.y - _aim.y) + _stray).length()
	var body := atan(BODY / _camera.global_position.distance_to(_target.global_position))
	var on_it := off < maxf(body, 1.5 * deg_to_rad(skill.aim_error))
	_hold(&"fire", _tick >= _start_tick and _in_view(_target) and on_it)
	_hold(KEY_R, weapon.rounds_left() < 6 and _distance(_target) > NEAR)


## The yaw and pitch that look along `way`.
func _towards(way: Vector3) -> Vector2:
	var to := way.normalized()
	return Vector2(atan2(-to.x, -to.z), asin(clampf(to.y, -1.0, 1.0)))


## A random walk pulled back to zero, whose standard deviation is the aim error.
func _set_stray(delta: float) -> void:
	var keep := exp(-delta / STRAY_TIME)
	var push: float = deg_to_rad(skill.aim_error) * sqrt(1.0 - keep * keep)
	_stray = _stray * keep + Vector2(_rng.randfn(0.0, push), _rng.randfn(0.0, push))


## Decides once about each wind-up it sees near it.
func _dodge() -> void:
	var dash := false
	for bacterium in _living():
		var id := bacterium.get_instance_id()
		var sight := _sight(bacterium)
		if not sight.winding or _distance(bacterium) > CLOSE:
			_dodged.erase(id)
		elif not _dodged.has(id):
			_dodged[id] = true
			dash = dash or _rng.randf() < skill.dodge
	_hold(KEY_SHIFT, dash)
