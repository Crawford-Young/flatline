extends SceneTree
## Plays a new player's first run of main.tscn as a sharp, a sloppy and an idle player, and as a pupil who does what
## each line says and nothing else, and then restarts it. Prints which line of the opening came up when and how it
## went. Exits 1 when one of them did not get through it, was not shown something it had not done by itself, or met the
## opening again in the second run; when the idle player was taken to have done something, or the pupil was not.
## `just test-opening` starts it through run-check.mjs, which also reads the engine's own errors. The player's own file is left alone.

const SkillBot := preload("res://tools/run_check/skill_bot.gd")
const RunBot := preload("res://tools/run_check/run_bot.gd")
const MAIN := "res://scenes/main.tscn"
const FILE := "user://opening_check"
const PLAYERS: Array[String] = ["sharp", "sloppy", "idle", "pupil"]
const TAUGHT := {
	Opening.Step.SWIM: &"swim_forward", Opening.Step.SHOOT: &"fire", Opening.Step.DASH: &"dash",
	Opening.Step.RELOAD: &"reload"}
const TIME_LIMIT := 600.0  ## s of game time in which a run must end
const SECOND_RUN := 30.0  ## s of the second run played: past its first bite

var _failed := false


func _initialize() -> void:
	FirstRun.file = FILE
	_play_all()


func _play_all() -> void:
	for player in PLAYERS:
		_forget()
		await _play(player)
	_forget()
	print("RUN_CHECK: ", "failed" if _failed else "passed")
	quit(1 if _failed else 0)


## As on a computer that has never run the game.
func _forget() -> void:
	FirstRun.over = false
	if FileAccess.file_exists(FILE):
		DirAccess.remove_absolute(FILE)


func _play(player: String) -> void:
	change_scene_to_file(MAIN)
	await scene_changed
	var bot := _bot_for(player)
	var main := current_scene
	var guide: OpeningGuide = main.get_node_or_null("OpeningGuide")
	if guide == null:
		_fail(player, "the first run had no opening")
		return
	var learned := {}  # the lines that went because the player did it
	var known := {}  # what the player did, or never had a reason to
	main.get_node("Player").fired.connect(func(_at: Vector3, _to: Vector3) -> void: known[Opening.Step.SHOOT] = true)
	main.get_node("Player").dashed.connect(func(_at: Vector3, _to: Vector3) -> void: known[Opening.Step.DASH] = true)
	main.get_node("Player").reload_started.connect(func(_manual: bool) -> void: known[Opening.Step.RELOAD] = true)
	if player == "idle":
		known[Opening.Step.RELOAD] = true
	var story: Array[String] = []
	var up := Opening.Step.NONE
	var was_done := false
	while not main.run_state.is_ended() and main.elapsed_time() < TIME_LIMIT:
		await physics_frame
		if paused:
			_fail(player, "the opening paused the game")
		var opening := guide.opening
		if opening.step != up:
			if up != Opening.Step.NONE:
				story.append("-%.1f%s" % [main.elapsed_time(), " done" if was_done else ""])
			if opening.step != Opening.Step.NONE:
				story.append("%s %.1f" % [Opening.Step.find_key(opening.step), main.elapsed_time()])
		if player == "pupil":
			_obey(opening)
		if opening.is_done():
			learned[opening.step] = true
		up = opening.step
		was_done = opening.is_done()
	print("OPENING: %s, run of %.0f s: %s" % [player, main.elapsed_time(), " ".join(story).replace(" -", "-")])
	if not main.run_state.is_ended():
		_fail(player, "the run did not end")
	for step: Opening.Step in Opening.SHOWN:
		if not guide.opening.has_shown(step) and not known.has(step):
			_fail(player, "was never shown %s" % Opening.Step.find_key(step))
	if player == "idle" and not learned.is_empty():
		_fail(player, "was taken to have done something")
	if player == "pupil" and not learned.has_all(TAUGHT.keys()):
		_fail(player, "did as told, but not every line saw it")
	if guide.panel.visible:
		_fail(player, "the opening is still up after the end")
	for action: StringName in TAUGHT.values():
		Input.action_release(action)
	bot.release_all()
	bot.free()
	FirstRun.over = false  # as after closing the game: only the file says so now
	reload_current_scene()
	await scene_changed
	while current_scene.elapsed_time() < SECOND_RUN:
		await physics_frame
		if current_scene.has_node("OpeningGuide"):
			_fail(player, "the second run showed the opening again")
			break


## Holds what the line asks for while it is up, and keeps firing until the magazine runs low.
func _obey(opening: Opening) -> void:
	var asked := {opening.step: true}
	if opening.has_shown(Opening.Step.SHOOT) and not opening.has_shown(Opening.Step.RELOAD):
		asked[Opening.Step.SHOOT] = true
	for step: Opening.Step in TAUGHT:
		if asked.has(step):
			Input.action_press(TAUGHT[step])
		else:
			Input.action_release(TAUGHT[step])


func _bot_for(player: String) -> Node:
	var bot: Node = RunBot.new() if player in ["idle", "pupil"] else SkillBot.new()
	root.add_child(bot)
	if player in ["idle", "pupil"]:
		bot.play(current_scene, RunBot.Style.IDLE, 1)
	else:
		bot.play_as(current_scene, player, 1)
	return bot


func _fail(player: String, what: String) -> void:
	_failed = true
	print("OPENING: %s: %s" % [player, what])
