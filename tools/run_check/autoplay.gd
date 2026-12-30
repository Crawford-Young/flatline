extends SceneTree
## Plays whole runs of main.tscn with SkillBot at the controls and RunWatch checking the rules, and prints one
## line of JSON per run for autoplay.mjs. The game runs unchanged and does not know.
## Arguments: `sharp:7 sloppy:3:600`, each a player, a seed and optionally a limit in seconds, and `--rules=heal`
## for rules other than today's (rule_set.gd).

const SkillBot := preload("res://tools/run_check/skill_bot.gd")
const RunWatch := preload("res://tools/run_check/run_watch.gd")
const MAIN := "res://scenes/main.tscn"
const TIME_LIMIT := 600.0  ## s of game time after which a run is stopped

var bot := SkillBot.new()
var watch := RunWatch.new()

var _run := {}
var _waves: Array[Dictionary] = []
var _wounds: Array[float] = []  ## the run's time at which there were first so many units dead
var _last := {}  ## the numbers as they were a tick ago


func _initialize() -> void:
	FirstRun.over = true  # the opening is for a person, and marks the player's own file
	watch.broken.connect(func(what: String) -> void: _run.faults.append(what))
	root.add_child(watch)
	root.add_child(bot)
	var rules := RuleSet.asked(OS.get_cmdline_user_args())
	if not rules.is_empty():
		RuleSet.chosen = rules
	_play_all()


func _play_all() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--"):
			continue
		var parts := argument.split(":")
		await _play(parts[0], int(parts[1]), float(parts[2]) if parts.size() > 2 else TIME_LIMIT)
	watch.detach()
	quit()


func _play(player: String, run_seed: int, limit: float) -> void:
	_run = {
		"player": player, "seed": run_seed, "shots": 0, "hits": 0, "dashes": 0, "faults": [],
		"unnoticed_bites": 0, "forgotten_bites": 0, "target_bites": 0, "other_bites": 0, "drain": {}, "gain": 0.0,
		"rules": RuleSet.chosen, "healed": 0}
	_waves.clear()
	_wounds.clear()
	change_scene_to_file(MAIN)
	await scene_changed
	var main := current_scene
	watch.attach(main)
	_listen(main)
	_last = {"living": main.tissue_field.unit_count(), "oxygen": main.oxygen_level()}
	bot.play_as(main, player, run_seed)
	while watch.ends.is_empty() and watch.seconds() < limit:
		await physics_frame
		_note(main)
	bot.release_all()
	_run.end = "NONE" if watch.ends.is_empty() else RunState.EndReason.find_key(watch.ends[0].reason)
	_run.time = main.elapsed_time()
	_run.wave = main.wave_number()
	_run.kills = watch.kills
	_run.peak = watch.peak
	_run.health = main.player_health()
	_run.oxygen = main.oxygen_level()
	_run.wounds = _wounds
	_run.waves = _waves
	print("AUTOPLAY: ", JSON.stringify(_run))


func _listen(main: Node) -> void:
	var player: Player = main.get_node("Player")
	player.fired.connect(func(_origin: Vector3, _direction: Vector3) -> void: _run.shots += 1)
	player.dashed.connect(func(_origin: Vector3, _direction: Vector3) -> void: _run.dashes += 1)
	main.tissue_healed.connect(func(_unit: int) -> void: _run.healed += 1)
	main.child_entered_tree.connect(func(node: Node) -> void:
		if node is Projectile:
			node.damaged.connect(func(_collider: Object, _amount: float) -> void: _run.hits += 1))
	main.get_node("Bacteria").child_entered_tree.connect(func(node: Node) -> void:
		if node is Bacterium:
			node.attacked.connect(_on_bite.bind(node)))


## What the player was doing about the bacterium that bit tissue: fighting it, busy with another though it knew
## of this one, or neither, having lost sight of it or never noticed it at all.
func _on_bite(victim: Object, _amount: float, bacterium: Bacterium) -> void:
	if victim is Player:
		_waves.back().player_bites += 1
		return
	_waves.back().tissue_bites += 1
	if bot.is_target(bacterium):
		_run.target_bites += 1
	elif bot.knows(bacterium):
		_run.other_bites += 1
	elif bot.has_met(bacterium):
		_run.forgotten_bites += 1
	else:
		_run.unnoticed_bites += 1


func _note(main: Node) -> void:
	var time: float = main.elapsed_time()
	var living: int = main.tissue_field.living_indices().size()
	var oxygen: float = main.oxygen_level()
	if main.wave_number() > _waves.size():
		_waves.append({
			"size": main.wave_director.enemies_in_wave(main.wave_number()), "start": time, "alive": _last.living,
			"tissue_bites": 0, "player_bites": 0, "units_lost": 0, "oxygen": oxygen,
			"health": main.player_health(), "peak": 0, "cleared": -1.0})
	if _waves.is_empty():
		return
	var wave: Dictionary = _waves.back()
	wave.peak = maxi(wave.peak, main.wave_director.enemies_alive)
	if wave.cleared < 0.0 and main.wave_director.state == WaveDirector.State.INTERMISSION:
		wave.cleared = time - wave.start
	wave.units_lost += maxi(_last.living - living, 0)
	while main.tissue_field.unit_count() - living > _wounds.size():
		_wounds.append(time)
	var change: float = oxygen - _last.oxygen
	if change < 0.0:
		var lost := str(main.tissue_field.unit_count() - _last.living)
		_run.drain[lost] = _run.drain.get(lost, 0.0) - change
	else:
		_run.gain += change
	_last = {"living": living, "oxygen": oxygen}
