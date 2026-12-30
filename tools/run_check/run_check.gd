extends SceneTree
## Plays main.tscn to each of its endings and restarts it with R after every one, all in one process, with
## RunWatch checking the rules and RunBot at the controls. The game runs unchanged and does not know.
## Prints one line per run and exits 1 if anything was off. `just test-run` starts it through
## run-check.mjs, which also reads the engine's own errors.
##
## Other runs: `-- defend:7 evade:3:600`, each a style, a seed and optionally a limit in seconds.

const RunBot := preload("res://tools/run_check/run_bot.gd")
const RunWatch := preload("res://tools/run_check/run_watch.gd")
const MAIN := "res://scenes/main.tscn"

const TIME_LIMIT := 600.0  ## s of game time in which a run must end
const AFTER_END := 1.0  ## s watched after the end, before the restart
const RESTART_LIMIT := 10  ## frames

## The end each style must meet; DEFEND may lose either way.
const ENDS := {
	RunBot.Style.IDLE: RunState.EndReason.PLAYER_DEAD,
	RunBot.Style.CHASE: RunState.EndReason.PLAYER_DEAD,
	RunBot.Style.EVADE: RunState.EndReason.HYPOXIA}
## A defended run must get this far, which takes 32 kills: shots that miss or do nothing leave it in wave 1.
const DEFEND_WAVE := 5

var runs: Array[Dictionary] = [
	{"style": RunBot.Style.CHASE, "seed": 1, "limit": TIME_LIMIT},
	{"style": RunBot.Style.EVADE, "seed": 1, "limit": TIME_LIMIT},
	{"style": RunBot.Style.DEFEND, "seed": 1, "limit": TIME_LIMIT}]

var bot := RunBot.new()
var watch := RunWatch.new()

var _start := {}  ## what the current scene started from
var _problems: Array[String] = []  ## of the current run
var _failed := false


func _initialize() -> void:
	FirstRun.over = true  # the opening is for a person, and marks the player's own file
	_read_arguments()
	watch.broken.connect(func(what: String) -> void: _problems.append(what))
	root.add_child(watch)
	root.add_child(bot)
	scene_changed.connect(_on_scene_changed)
	_play_all()


## Before the new scene's first tick.
func _on_scene_changed() -> void:
	watch.attach(current_scene)
	_start = watch.snapshot()


func _read_arguments() -> void:
	var given: Array[Dictionary] = []
	for argument in OS.get_cmdline_user_args():
		var parts := argument.split(":")
		given.append({
			"style": RunBot.Style[parts[0].to_upper()], "seed": int(parts[1]) if parts.size() > 1 else 1,
			"limit": float(parts[2]) if parts.size() > 2 else TIME_LIMIT})
	if not given.is_empty():
		runs = given


func _play_all() -> void:
	change_scene_to_file(MAIN)
	await scene_changed
	var fresh := _start
	for run in runs:
		await _play(run)
		await _restart()
		_compare(fresh, _start)
		_report(run)
	watch.detach()
	print("RUN_CHECK: ", "failed" if _failed else "passed")
	quit(1 if _failed else 0)


func _play(run: Dictionary) -> void:
	var scene := current_scene
	bot.play(scene, run.style, run.seed)
	while watch.ends.is_empty() and watch.seconds() < run.limit:
		await physics_frame
	bot.release_all()
	run.end = watch.ends.duplicate()
	if watch.ends.is_empty():
		_problems.append("no end within %.0f s" % run.limit)
	elif ENDS.get(run.style, watch.ends[0].reason) != watch.ends[0].reason:
		_problems.append("ended by %s" % RunState.EndReason.find_key(watch.ends[0].reason))
	if run.style == RunBot.Style.DEFEND and not watch.ends.is_empty() and watch.wave < DEFEND_WAVE:
		_problems.append("defended only to wave %d with %d kills, not to wave %d" % [watch.wave, watch.kills, DEFEND_WAVE])
	run.summary = "wave %d, %d spawned, %d killed, %d at once, %d bites" % [
		watch.wave, watch.spawned, watch.kills, watch.peak, watch.bites]
	var over := watch.seconds() + AFTER_END
	while watch.seconds() < over:
		if current_scene != scene:
			_problems.append("a new run began before the end had been shown for %.0f s" % AFTER_END)
			break
		await physics_frame


## Presses R and waits for the new scene. A run that never ended shows no end screen to press it on, so its
## scene is loaded afresh for the runs after it.
func _restart() -> void:
	var old := watch.scene_id()
	if watch.ends.is_empty():
		change_scene_to_file(MAIN)
	else:
		bot.tap(KEY_R)
	for i in RESTART_LIMIT:
		await process_frame
		if watch.scene_id() != old:
			return
	_problems.append("restart: R did not bring up a new run")


func _compare(fresh: Dictionary, now: Dictionary) -> void:
	for key: String in fresh:
		if now[key] != fresh[key]:
			_problems.append("restart: %s starts at %s, not %s" % [key, now[key], fresh[key]])


func _report(run: Dictionary) -> void:
	var end := "no end"
	if not run.end.is_empty():
		end = "%s at %.1f s" % [RunState.EndReason.find_key(run.end[0].reason), run.end[0].time]
	print("RUN_CHECK: %s:%d %s, %s: %s" % [
		(RunBot.Style.find_key(run.style) as String).to_lower(), run.seed, end, run.summary,
		"ok" if _problems.is_empty() else "FAILED"])
	for problem in _problems:
		print("RUN_CHECK:   ", problem)
		_failed = true
	_problems.clear()
