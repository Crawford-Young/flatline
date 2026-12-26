extends Node
## Checks a running main.tscn from outside: every physics tick after the game has moved, and the HUD
## every rendered frame. Each broken rule is reported once per run, through `broken`. Physics rules use the
## game's own numbers; clocks, spawn counts and the HUD's words are worked out here a second time.

signal broken(what: String)

const STUCK_TIME := 15.0  ## s a bacterium may stay on one spot without a bite, away from its target
const STUCK_MOVE := 0.5  ## m
const CROWD_RANGE := 5.0  ## m from the target; nearer than this it may be waiting for others to make room
const CROWD := 5  ## bacteria round one target; fewer all have room to bite
const LOST_TIME := 20.0  ## s it may go without a bite or getting nearer to a target that stays put
const OWED_TIME := 10.0  ## s a spawn may wait for a free point
const QUIET_TIME := 6.0  ## s without a live bacterium: more than the pause between waves
const CLOCK_SLACK := 0.02  ## s; about one tick
const WALL_SLACK := 0.05  ## m a centre may be past a wall's true surface before it counts as outside
const SOLID_EVERY := 6  ## ticks between looks for bodies outside the arena

var spawned := 0
var kills := 0
var bites := 0
var peak := 0  ## most bacteria alive at once
var wave := 0
var ends: Array[Dictionary] = []  ## {reason, time} for each run_ended

var _main: Node
var _player: Player
var _bacteria: Node
var _arena: Node
var _labels: Dictionary[String, Label] = {}
var _tick := 0
var _said := {}  ## rule -> true once broken this run
var _tracks := {}  ## bacterium instance id -> {at: Vector3, since: tick}
var _chases := {}  ## bacterium instance id -> {target: Vector3, nearest: m, since: tick}
var _wave_spawns := 0
var _tick_spawns := 0
var _owed_since := 0
var _quiet_since := 0
var _start_nodes := 0
var _before := {}  ## last tick's numbers, for what may only go one way


func _ready() -> void:
	process_physics_priority = 100
	process_priority = 100


## Starts over on a scene that has just come up and has not ticked yet.
func attach(main: Node) -> void:
	_main = main
	_player = main.get_node("Player")
	_bacteria = main.get_node("Bacteria")
	_arena = main.get_node("LungArena/Sac")
	for row in ["Health", "Oxygen", "Wave", "Time", "Ammo/Count"]:
		_labels[row] = main.get_node("RunHud/Panel/Rows/" + row)
	spawned = 0
	kills = 0
	bites = 0
	peak = 0
	ends.clear()
	_tick = 0
	_said.clear()
	_tracks.clear()
	_chases.clear()
	wave = 0
	_wave_spawns = 0
	_tick_spawns = 0
	_owed_since = 0
	_quiet_since = 0
	_before = {}
	_start_nodes = get_tree().get_node_count()
	main.run_ended.connect(func(reason: RunState.EndReason, time: float) -> void:
		ends.append({"reason": reason, "time": time}))
	_bacteria.child_entered_tree.connect(_on_child)


func scene_id() -> int:
	return _main.get_instance_id() if is_instance_valid(_main) else 0


func detach() -> void:
	_main = null


## Everything a new run starts from; two runs that start alike have equal snapshots.
func snapshot() -> Dictionary:
	var tissue: Array[float] = []
	for i in _main.tissue_field.unit_count():
		tissue.append(_main.tissue_field.health_of(i).current)
	return {
		"wave": _main.wave_number(), "clock": _main.elapsed_time(), "ended": _main.run_state.is_ended(),
		"kills": _main.run_state.kills, "oxygen": _main.oxygen_level(), "health": _main.player_health(),
		"rounds": _player.weapon.rounds_left(), "reloading": _player.weapon.is_reloading(),
		"dashes": _main.dash_charges(), "tissue": tissue, "bacteria": _living().size(),
		"alive by the waves' count": _main.wave_director.enemies_alive,
		"place": _player.global_position, "velocity": _player.velocity,
		"look": Vector2(_player.yaw, _player.pitch), "end screen": _main.get_node("EndScreen").visible,
		"nodes": get_tree().get_node_count()}


func seconds() -> float:
	return float(_tick) / Engine.physics_ticks_per_second


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_main) or not _main.is_inside_tree():
		return
	_tick += 1
	var living := _living()
	peak = maxi(peak, living.size())
	_check_numbers()
	_check_end()
	_check_bodies(living)
	if ends.is_empty():
		_check_waves(living)
		_check_targets(living)
	if living.is_empty() and _transient_nodes() == 0:
		var nodes := get_tree().get_node_count()
		_expect(nodes == _start_nodes, "nodes", "%d nodes in a quiet moment, %d at the start" % [nodes, _start_nodes])


func _process(_delta: float) -> void:
	if is_instance_valid(_main) and _main.is_inside_tree():
		_check_hud()


func _expect(holds: bool, rule: String, what: String) -> void:
	if holds or _said.has(rule):
		return
	_said[rule] = true
	broken.emit("%s: %s (at %.1f s, wave %d)" % [rule, what, seconds(), _main.wave_number()])


func _living() -> Array[Bacterium]:
	var out: Array[Bacterium] = []
	for node in _bacteria.get_children():
		if node is Bacterium and not node.is_queued_for_deletion():
			out.append(node)
	return out


## Shots, damage numbers and bacteria on their way out.
func _transient_nodes() -> int:
	var count := _bacteria.get_child_count()
	for node in _main.get_children():
		if node is Projectile:
			count += 1
	return count


func _on_child(node: Node) -> void:
	if not node is Bacterium:
		return
	spawned += 1
	_wave_spawns += 1
	_tick_spawns += 1
	_expect(ends.is_empty(), "spawn", "a bacterium appeared after the end")
	node.died.connect(func(_who: Bacterium) -> void: kills += 1)
	node.attacked.connect(func(_victim: Object, _amount: float) -> void:
		bites += 1
		_chases.erase(node.get_instance_id())
		_expect(ends.is_empty() or ends[0].time >= _main.elapsed_time(), "bite", "a bite after the end"))


func _check_numbers() -> void:
	var now := {
		"health": _main.player_health(), "oxygen": _main.oxygen_level(), "clock": _main.elapsed_time(),
		"wave": _main.wave_number(), "rounds": _player.weapon.rounds_left(), "dashes": _main.dash_charges()}
	var top := {
		"health": _player.health.max_health, "oxygen": Oxygen.MAX_LEVEL, "clock": INF, "wave": INF,
		"rounds": _player.weapon.magazine_size, "dashes": _player.dash.stamina.max_charges}
	for key: String in now:
		# Written so that a NaN fails.
		_expect(now[key] >= 0 and now[key] <= top[key], key, "%s is out of range" % now[key])
	for i in _main.tissue_field.unit_count():
		var unit: Health = _main.tissue_field.health_of(i)
		_expect(unit.current >= 0.0 and unit.current <= unit.max_health, "tissue", "unit %d has %s" % [i, unit.current])
	if not _before.is_empty():
		_expect(now.health <= _before.health, "healing", "health rose from %s to %s" % [_before.health, now.health])
		_expect(now.wave - _before.wave in [0, 1], "wave order", "from wave %d to %d" % [_before.wave, now.wave])
	_before = now
	if ends.is_empty():
		_expect(absf(now.clock - seconds()) <= CLOCK_SLACK, "clock", "it reads %.2f s after %.2f s" % [now.clock, seconds()])


func _check_end() -> void:
	var dead: bool = _main.player_health() <= 0.0
	var out: bool = _main.oxygen_level() <= 0.0
	_expect(ends.size() <= 1, "end count", "run_ended came %d times" % ends.size())
	_expect(ends.is_empty() == not (dead or out), "end", "health %s and oxygen %s, but %d ends" % [
		_main.player_health(), _main.oxygen_level(), ends.size()])
	_expect(_main.get_node("EndScreen").visible == not ends.is_empty(), "end screen", "shown and ended disagree")
	if ends.is_empty():
		return
	var reason: RunState.EndReason = ends[0].reason
	_expect(dead if reason == RunState.EndReason.PLAYER_DEAD else out, "end reason",
		"%s with health %s and oxygen %s" % [RunState.EndReason.find_key(reason), _main.player_health(), _main.oxygen_level()])
	_expect(_main.elapsed_time() == ends[0].time, "end time", "ended at %s, the clock reads %s" % [ends[0].time, _main.elapsed_time()])


func _check_waves(living: Array[Bacterium]) -> void:
	var waves: WaveDirector = _main.wave_director
	if _main.wave_number() != wave:
		# This tick's first spawn already belongs to the new wave. Only a timed one starts with others alive.
		var last := _wave_spawns - _tick_spawns
		if _main.rules.name == RuleSet.TODAY:
			_expect(living.size() == _tick_spawns, "wave start", "wave %d started with %d bacteria of the last one alive" % [
				_main.wave_number(), living.size() - _tick_spawns])
		if wave > 0:
			_expect(last == waves.enemies_in_wave(wave), "wave size", "wave %d had %d bacteria, not %d" % [
				wave, last, waves.enemies_in_wave(wave)])
		wave = _main.wave_number()
		_wave_spawns = _tick_spawns
	_tick_spawns = 0
	var owed := waves.enemies_alive - living.size()
	_expect(owed >= 0, "alive count", "%d live bacteria, the waves count %d" % [living.size(), waves.enemies_alive])
	if owed <= 0:
		_owed_since = _tick
	if not living.is_empty():
		_quiet_since = _tick
	_expect(_since(_owed_since) < OWED_TIME, "owed spawns", "%d waiting for %.0f s" % [owed, OWED_TIME])
	_expect(_since(_quiet_since) < QUIET_TIME, "stalled wave", "no bacterium for %.0f s" % QUIET_TIME)


func _check_targets(living: Array[Bacterium]) -> void:
	for bacterium in living:
		var victim := bacterium.victim
		if not is_instance_valid(victim):
			_expect(false, "target", "%s has none" % bacterium.name)
			continue
		var id := bacterium.get_instance_id()
		var at := bacterium.global_position
		var from_target := at.distance_to(bacterium.target_position)
		if not _tracks.has(id) or from_target < CROWD_RANGE or at.distance_to(_tracks[id].at) > STUCK_MOVE:
			_tracks[id] = {"at": at, "since": _tick}
		_expect(_since(_tracks[id].since) < STUCK_TIME, "stuck bacterium",
			"%s has been at %s for %.0f s, %.1f m from its target" % [bacterium.name, at, STUCK_TIME, from_target])
		var waiting := from_target < CROWD_RANGE and _near(living, bacterium.target_position) >= CROWD
		if (not _chases.has(id) or waiting or _chases[id].target != bacterium.target_position
				or from_target < _chases[id].nearest - STUCK_MOVE):
			_chases[id] = {"target": bacterium.target_position, "nearest": from_target, "since": _tick}
		_expect(_since(_chases[id].since) < LOST_TIME, "lost bacterium",
			"%s has not bitten or come nearer for %.0f s, %.1f m from its target" % [bacterium.name, LOST_TIME, from_target])


func _near(living: Array[Bacterium], target: Vector3) -> int:
	return living.filter(func(b: Bacterium) -> bool: return b.global_position.distance_to(target) < CROWD_RANGE).size()


func _check_bodies(living: Array[Bacterium]) -> void:
	var bodies: Array[CharacterBody3D] = [_player]
	bodies.append_array(living)
	for body in bodies:
		_expect(body.global_transform.is_finite() and body.velocity.is_finite(), "number", "%s is not finite" % body.name)
		if _tick % SOLID_EVERY == 0:
			_expect(not _is_solid(body.global_position), "outside", "%s is in the wall at %s" % [body.name, body.global_position])
	_expect(_player.get_node("CameraPivot/Camera3D").global_transform.is_finite(), "number", "the camera is not finite")


func _since(tick: int) -> float:
	return float(_tick - tick) / Engine.physics_ticks_per_second


## Whether the arena is solid there: its CSG pieces in order, each adding to or cutting from what is before it.
func _is_solid(at: Vector3) -> bool:
	var solid := false
	for piece in _arena.get_children():
		if not piece is CSGShape3D:
			continue
		var local: Vector3 = piece.global_transform.affine_inverse() * at
		var cut: bool = piece.operation == CSGShape3D.OPERATION_SUBTRACTION
		var depth := _depth_in(piece, local)
		if cut and depth > -WALL_SLACK:
			solid = false
		elif not cut and depth > WALL_SLACK:
			solid = true
	return solid


## m inside the piece's true shape, negative outside.
func _depth_in(piece: Node, at: Vector3) -> float:
	if piece is CSGSphere3D:
		return piece.radius - at.length()
	if piece is CSGCylinder3D:
		return minf(piece.radius - Vector2(at.x, at.z).length(), piece.height / 2.0 - absf(at.y))
	if piece is CSGBox3D:
		var gap: Vector3 = piece.size / 2.0 - at.abs()
		return minf(gap.x, minf(gap.y, gap.z))
	_expect(false, "arena", "%s is a shape this check cannot read" % piece.name)
	return -INF


func _check_hud() -> void:
	var weapon := _player.weapon
	var tenths := floori(_main.elapsed_time() * 10.0 + 0.0001)
	var clock := "%d:%04.1f" % [floori(tenths / 600.0), (tenths % 600) / 10.0]
	var expected := {
		"Health": "Health %d" % ceili(_main.player_health()),
		"Oxygen": "Oxygen %d" % ceili(_main.oxygen_level()),
		"Wave": "Wave %d" % _main.wave_number(),
		"Time": "Time %s" % clock,
		"Ammo/Count": "Reloading" if weapon.is_reloading() else "%d / %d" % [weapon.rounds_left(), weapon.magazine_size]}
	for row: String in expected:
		_expect(_labels[row].text == expected[row], "HUD", "it says %s, not %s" % [_labels[row].text, expected[row]])
	if ends.is_empty():
		return
	var rows := _main.get_node("EndScreen/Center/Panel/Rows")
	var why := "You died" if ends[0].reason == RunState.EndReason.PLAYER_DEAD else "Respiratory failure: blood oxygen too low"
	_expect(rows.get_node("Reason").text == why, "end text", "it says %s, not %s" % [rows.get_node("Reason").text, why])
	_expect(rows.get_node("Time").text == clock, "end text", "it says %s, not %s" % [rows.get_node("Time").text, clock])
