extends Node
## Capture probe for feel rides (`just ride`). Instances the game unchanged and records, from the
## outside, the player every physics tick (motion plus dash charges, rounds left, health, oxygen, wave, live
## bacteria and living tissue), every shot and dash, and the run's events: reloads, wave starts, bacterium spawns, shot
## hits, kills, bites on the player and tissue, tissue deaths and the run end. It also times every drawn
## frame, and shows for a few seconds where the ride will be saved. L steps through the looks to pick
## from (looks.gd). It asks which rules to play first (rule_picker.gd), and records from then on. Writes one JSON
## capture per run to res://captures/ (user://captures/ in the exported build, where res:// is
## read-only): when the probe leaves the tree, or when the run clock starts
## over under it (a restart that keeps the probe). `-- --scripted` adds the scripted headless ride
## (scripted_ride.gd) and quits after it.

const MAIN := preload("res://scenes/main.tscn")
const MAIN_SCRIPT := preload("res://scripts/main.gd")
const SAVE_NOTE := preload("res://tools/probe/save_note.tscn")
const RideCapture := preload("res://tools/probe/ride_capture.gd")
const Looks := preload("res://scripts/looks/looks.gd")
const ScriptedRide := preload("res://tools/probe/scripted_ride.gd")
const PACKAGED_FEATURE := "ride"  ## the custom feature of the exported build (export_presets.cfg)

var dir := ProjectSettings.globalize_path(RideCapture.capture_dir(OS.has_feature(PACKAGED_FEATURE)))

## Where a ride goes, in this order, when it can't be written to `dir`.
var spare_dirs: Array[String] = [
	ProjectSettings.globalize_path("user://captures"), ProjectSettings.globalize_path("user://"), OS.get_temp_dir()]

var _can_save := true
var _main: MAIN_SCRIPT
var _player: Player
var _bacteria_root: Node
var _capture: RideCapture
var _looks: Looks
var _path := ""
var _tick := 0
var _ids := {}  ## bacterium instance id -> spawn-order id in the current capture
var _next_id := 0
var _wave := 0
var _dead_tissue := {}  ## unit index -> true once its death is recorded
var _last_elapsed := 0.0


func _ready() -> void:
	process_physics_priority = 100  # sample after the player and the run loop have moved this tick
	set_physics_process(false)
	RulePicker.ask(self, _start)


func _start() -> void:
	set_physics_process(true)
	if OS.get_cmdline_user_args().has(RulePicker.SCRIPTED_FLAG):
		FirstRun.over = true  # the opening is for a person, and marks the player's own file
	_main = MAIN.instantiate() as MAIN_SCRIPT
	_looks = Looks.new()
	_looks.dress(_main)
	add_child(_main)
	add_child(_looks)
	var rule_label := RuleLabel.new()
	rule_label.name = "RuleLabel"
	rule_label.watch(_main)
	add_child(rule_label)
	_looks.changed.connect(_on_look_changed)
	_player = _main.get_node("Player")
	_bacteria_root = _main.get_node("Bacteria")
	_player.fired.connect(_on_fired)
	_player.dashed.connect(_on_dashed)
	_player.reload_started.connect(_on_reload_started)
	_main.run_ended.connect(_on_run_ended)
	_main.tissue_healed.connect(_on_tissue_healed)
	_main.child_entered_tree.connect(_on_main_child)
	_bacteria_root.child_entered_tree.connect(_on_bacterium_spawned)
	_choose_dir()
	_start_capture()
	get_window().size_changed.connect(_on_window_resized)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	RenderingServer.frame_post_draw.connect(_on_frame_drawn)
	var note := SAVE_NOTE.instantiate()
	(note.get_node("Text") as Label).text = save_text()
	add_child(note)
	if OS.get_cmdline_user_args().has(RulePicker.SCRIPTED_FLAG):
		var driver := ScriptedRide.new()
		driver.player = _player
		driver.finished.connect(get_tree().quit)
		add_child(driver)


## Moves to the first spare folder that can be written to when `dir` can't.
func _choose_dir() -> void:
	for candidate: String in [dir] + spare_dirs:
		if RideCapture.can_write(candidate):
			dir = candidate
			return
	_can_save = false


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_main):
		_finish_capture()
		return
	if _main.elapsed_time() < _last_elapsed:  # the run started over: close the old run's capture
		_finish_capture()
		_start_capture()
	_last_elapsed = _main.elapsed_time()
	_poll_wave()
	_poll_tissue()
	_capture.add_sample(_now(), _player.global_position, _player.velocity, _player.wish_dir,
		_player.yaw, _player.pitch, _main.player_health(), _main.oxygen_level(), _main.wave_number(),
		_live_bacteria(), _main.tissue_field.living_indices().size(), _main.dash_charges(),
		_player.weapon.rounds_left())
	_tick += 1


## Simulated seconds since this capture began: fixed physics ticks, not wall clock.
func _now() -> float:
	return float(_tick) / Engine.physics_ticks_per_second


func save_text() -> String:
	if not _can_save:
		return "This ride can't be recorded: nothing can be written to %s" % RideCapture.shown_path(dir, OS.get_name())
	return "Recording this ride. It is saved when you close the game or restart, in %s" % RideCapture.shown_path(dir, OS.get_name())


func _start_capture() -> void:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	_capture = RideCapture.new(_player.swim, _player.weapon, _player.dash,
		Engine.physics_ticks_per_second, stamp, _main.wave_director, _main.tissue_field, _main.oxygen,
		_player.health, MAIN_SCRIPT.AGGRO_RADIUS, _main.rules)
	_capture.add_look(0.0, Looks.chosen)
	_path = RideCapture.free_path(dir, stamp)
	_tick = 0
	_ids.clear()
	_next_id = 0
	_wave = 0
	_dead_tissue.clear()
	_last_elapsed = 0.0
	print("RIDE_PROBE: capture=%s tick_hz=%d" % [_path, Engine.physics_ticks_per_second])


func _finish_capture() -> void:
	if _capture == null:
		return
	if _save(_capture.to_json()):
		var doc := _capture.to_dict()
		print("RIDE_PROBE: wrote %d samples, %d shots, %d dashes, %d events -> %s" % [
			_capture.sample_count(), doc.fires.size(), doc.dashes.size(), _capture.event_count(), _path])
	else:
		push_error("RIDE_PROBE: the ride could not be saved, neither to %s nor to a spare folder" % _path)
	_capture = null


## Writes to `_path`, or else to the first spare folder that takes it.
func _save(json: String) -> bool:
	if RideCapture.write_file(_path, json):
		return true
	for spare in spare_dirs:
		var path := RideCapture.free_path(spare, _path.get_file().get_basename().trim_prefix("ride_"))
		if RideCapture.write_file(path, json):
			_path = path
			return true
	return false


func _live_bacteria() -> int:
	var count := 0
	for node in _bacteria_root.get_children():
		if node is Bacterium and not node.is_queued_for_deletion():
			count += 1
	return count


func _poll_wave() -> void:
	while _wave < _main.wave_number():
		_wave += 1
		_capture.add_wave_start(_now(), _wave)


func _poll_tissue() -> void:
	var field: TissueField = _main.tissue_field
	for unit in field.unit_count():
		if field.health_of(unit).is_dead() and not _dead_tissue.has(unit):
			_dead_tissue[unit] = true
			_capture.add_tissue_death(_now(), unit)


func _on_frame_drawn() -> void:
	if _capture == null:
		return
	var viewport := get_viewport().get_viewport_rid()
	_capture.add_frame(Time.get_ticks_usec(), Engine.get_process_frames(),
		RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu(),
		RenderingServer.viewport_get_measured_render_time_gpu(viewport))


func _on_window_resized() -> void:
	if _capture == null:
		return
	_capture.add_window(_now(), DisplayServer.window_get_size())


func _on_look_changed(look: String) -> void:
	_capture.add_look(_now(), look)


func _on_fired(origin: Vector3, direction: Vector3) -> void:
	_capture.add_fire(_now(), origin, direction)


func _on_dashed(origin: Vector3, direction: Vector3) -> void:
	_capture.add_dash(_now(), origin, direction)


func _on_reload_started(manual: bool) -> void:
	_capture.add_reload(_now(), manual)


func _on_tissue_healed(unit: int) -> void:
	_dead_tissue.erase(unit)
	_capture.add_tissue_healed(_now(), unit)


func _on_run_ended(reason: RunState.EndReason, survival_time: float) -> void:
	_capture.add_run_end(_now(), str(RunState.EndReason.find_key(reason)), survival_time)


## Player shots land in main; each reports `damaged` when it hurts something.
func _on_main_child(node: Node) -> void:
	if node is Projectile:
		(node as Projectile).damaged.connect(_on_shot_damaged)


func _on_shot_damaged(collider: Object, amount: float) -> void:
	var kind := "bacterium" if collider is Bacterium else "tissue" if collider is Tissue else "other"
	_capture.add_hit(_now(), kind, amount, _ids.get(collider.get_instance_id(), -1))


func _on_bacterium_spawned(node: Node) -> void:
	if not node is Bacterium:
		return
	var bacterium := node as Bacterium
	_poll_wave()  # the wave start lands before its first spawn
	var id := _next_id
	_next_id += 1
	_ids[bacterium.get_instance_id()] = id
	_capture.add_spawn(_now(), id, bacterium.global_position, _main.wave_number())
	bacterium.died.connect(_on_bacterium_died)
	bacterium.attacked.connect(_on_bacterium_attacked)


func _on_bacterium_died(bacterium: Bacterium) -> void:
	_capture.add_kill(_now(), _ids.get(bacterium.get_instance_id(), -1))


func _on_bacterium_attacked(victim: Object, amount: float) -> void:
	if victim == _player:
		_capture.add_player_damage(_now(), amount, _main.player_health())
	elif victim is Tissue:
		var tissue := victim as Tissue
		_capture.add_tissue_damage(_now(), tissue.index, amount, tissue.field.health_of(tissue.index).current)
		_poll_tissue()  # its death lands right after the bite that caused it


func _exit_tree() -> void:
	_finish_capture()
