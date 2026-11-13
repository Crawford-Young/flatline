extends Node
## Capture probe for feel rides (`just ride`). Instances the game unchanged, records the player
## every physics tick and every shot, and writes one JSON capture to res://captures/ when the ride
## ends. `-- --scripted` adds the scripted headless ride (scripted_ride.gd) and quits after it.

const MAIN := preload("res://scenes/main.tscn")
const RideCapture := preload("res://tools/probe/ride_capture.gd")
const ScriptedRide := preload("res://tools/probe/scripted_ride.gd")
const CAPTURE_DIR := "res://captures"
const SCRIPTED_FLAG := "--scripted"

var _player: Player
var _capture: RideCapture
var _path := ""
var _tick := 0


func _ready() -> void:
	process_physics_priority = 100  # sample after the player has moved this tick
	var main := MAIN.instantiate()
	add_child(main)
	_player = main.get_node("Player")
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	_capture = RideCapture.new(_player.swim, _player.weapon, _player.dash,
		Engine.physics_ticks_per_second, stamp)
	_player.fired.connect(_on_fired)
	_player.dashed.connect(_on_dashed)
	var dir := ProjectSettings.globalize_path(CAPTURE_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	if not FileAccess.file_exists(dir.path_join(".gdignore")):
		FileAccess.open(dir.path_join(".gdignore"), FileAccess.WRITE).close()  # keep the editor out
	_path = dir.path_join("ride_%s.json" % stamp)
	print("RIDE_PROBE: capture=%s tick_hz=%d" % [_path, Engine.physics_ticks_per_second])
	if OS.get_cmdline_user_args().has(SCRIPTED_FLAG):
		var driver := ScriptedRide.new()
		driver.player = _player
		driver.finished.connect(get_tree().quit)
		add_child(driver)


func _physics_process(_delta: float) -> void:
	_capture.add_sample(_now(), _player.global_position, _player.velocity, _player.wish_dir,
		_player.yaw, _player.pitch)
	_tick += 1


## Simulated seconds since the ride began: fixed physics ticks, not wall clock.
func _now() -> float:
	return float(_tick) / Engine.physics_ticks_per_second


func _on_fired(origin: Vector3, direction: Vector3) -> void:
	_capture.add_fire(_now(), origin, direction)


func _on_dashed(origin: Vector3, direction: Vector3) -> void:
	_capture.add_dash(_now(), origin, direction)


func _exit_tree() -> void:
	var file := FileAccess.open(_path, FileAccess.WRITE)
	file.store_string(_capture.to_json())
	file.close()
	print("RIDE_PROBE: wrote %d samples, %d shots, %d dashes -> %s" % [
		_capture.sample_count(), _capture.to_dict().fires.size(), _capture.to_dict().dashes.size(), _path])
