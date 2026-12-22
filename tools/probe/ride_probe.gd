extends Node
## Capture probe for feel rides (`just ride`). Instances the game unchanged and records, from the
## outside, the player every physics tick (motion plus dash charges, rounds left, health, oxygen, wave, live
## bacteria and living tissue), every shot and dash, and the run's events: reloads, wave starts, bacterium spawns, shot
## hits, kills, bites on the player and tissue, tissue deaths and the run end. Writes one JSON
## capture per run to res://captures/ (user://captures/ in the exported build, where res:// is
## read-only): when the probe leaves the tree, or when the run clock starts
## over under it (a restart that keeps the probe). `-- --scripted` adds the scripted headless ride
## (scripted_ride.gd) and quits after it.

const MAIN := preload("res://scenes/main.tscn")
const MAIN_SCRIPT := preload("res://scripts/main.gd")
const PROJECTILE_SCENE := "res://scenes/projectile.tscn"
const RideCapture := preload("res://tools/probe/ride_capture.gd")
const ScriptedRide := preload("res://tools/probe/scripted_ride.gd")
const PACKAGED_FEATURE := "ride"  ## the custom feature of the exported build (export_presets.cfg)
const SCRIPTED_FLAG := "--scripted"

var _main: MAIN_SCRIPT
var _player: Player
var _bacteria_root: Node
var _capture: RideCapture
var _path := ""
var _tick := 0
var _ids := {}  ## bacterium instance id -> spawn-order id in the current capture
var _next_id := 0
var _wave := 0
var _dead_tissue := {}  ## unit index -> true once its death is recorded
var _last_elapsed := 0.0


func _ready() -> void:
	process_physics_priority = 100  # sample after the player and the run loop have moved this tick
	_main = MAIN.instantiate() as MAIN_SCRIPT
	add_child(_main)
	_player = _main.get_node("Player")
	_bacteria_root = _main.get_node("Bacteria")
	_player.fired.connect(_on_fired)
	_player.dashed.connect(_on_dashed)
	_player.reload_started.connect(_on_reload_started)
	_main.run_ended.connect(_on_run_ended)
	_main.child_entered_tree.connect(_on_main_child)
	_bacteria_root.child_entered_tree.connect(_on_bacterium_spawned)
	var dir := _capture_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	if not FileAccess.file_exists(dir.path_join(".gdignore")):
		FileAccess.open(dir.path_join(".gdignore"), FileAccess.WRITE).close()  # keep the editor out
	_start_capture()
	if OS.get_cmdline_user_args().has(SCRIPTED_FLAG):
		var driver := ScriptedRide.new()
		driver.player = _player
		driver.finished.connect(get_tree().quit)
		add_child(driver)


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


func _capture_dir() -> String:
	return ProjectSettings.globalize_path(RideCapture.capture_dir(OS.has_feature(PACKAGED_FEATURE)))


func _start_capture() -> void:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	_capture = RideCapture.new(_player.swim, _player.weapon, _player.dash,
		Engine.physics_ticks_per_second, stamp, _main.wave_director, _main.tissue_field, _main.oxygen,
		_player.health, MAIN_SCRIPT.AGGRO_RADIUS)
	_path = RideCapture.free_path(_capture_dir(), stamp)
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
	var file := FileAccess.open(_path, FileAccess.WRITE)
	file.store_string(_capture.to_json())
	file.close()
	var doc := _capture.to_dict()
	print("RIDE_PROBE: wrote %d samples, %d shots, %d dashes, %d events -> %s" % [
		_capture.sample_count(), doc.fires.size(), doc.dashes.size(), _capture.event_count(), _path])
	_capture = null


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


func _on_fired(origin: Vector3, direction: Vector3) -> void:
	_capture.add_fire(_now(), origin, direction)


func _on_dashed(origin: Vector3, direction: Vector3) -> void:
	_capture.add_dash(_now(), origin, direction)


func _on_reload_started(manual: bool) -> void:
	_capture.add_reload(_now(), manual)


func _on_run_ended(reason: RunState.EndReason, survival_time: float) -> void:
	_capture.add_run_end(_now(), str(RunState.EndReason.find_key(reason)), survival_time)


## Player shots land in main; each reports `damaged` when it hurts something.
func _on_main_child(node: Node) -> void:
	if node.scene_file_path == PROJECTILE_SCENE:
		node.connect("damaged", _on_shot_damaged)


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
