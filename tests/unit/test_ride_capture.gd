extends GutTest
## The ride probe's capture document: header with tunables and sample count, per-tick samples
## (player motion, dash stamina and run state), fires, dashes and the run's events, plus the time each
## drawn frame took.

const RideCapture := preload("res://tools/probe/ride_capture.gd")

var capture: RideCapture
var swim: SwimMotion
var weapon: Weapon
var dash: Dash
var waves: WaveDirector
var tissue: TissueField
var oxygen: Oxygen
var player_health: Health


func before_each() -> void:
	swim = SwimMotion.new()
	weapon = Weapon.new()
	dash = Dash.new()
	waves = WaveDirector.new()
	tissue = TissueField.new()
	oxygen = Oxygen.new()
	player_health = Health.new(100.0)
	capture = _capture(60, "2026-11-13T12:00:00", 8.0)


func _capture(tick_hz: int, started: String, aggro_radius: float) -> RideCapture:
	return RideCapture.new(swim, weapon, dash, tick_hz, started, waves, tissue, oxygen, player_health, aggro_radius,
		RuleSet.current())


func _sample(t: float) -> void:
	capture.add_sample(t, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 0.0, 0.0, 100.0, 100.0, 0, 0, 12, 3, 20)


func test_empty_capture_has_header_and_zero_samples() -> void:
	var doc := capture.to_dict()
	assert_eq(doc.header.sample_count, 0)
	assert_eq(doc.samples.size(), 0)
	assert_eq(doc.fires.size(), 0)
	assert_eq(doc.events.size(), 0)
	assert_eq(doc.header.tick_hz, 60)
	assert_eq(doc.header.started, "2026-11-13T12:00:00")


func test_header_records_tunables_in_effect() -> void:
	swim.max_speed = 9.5
	weapon.fire_rate = 3.0
	weapon.magazine_size = 30
	weapon.reload_time = 2.0
	dash.speed = 30.0
	dash.duration = 0.2
	dash.min_gap = 0.4
	dash.stamina.max_charges = 4
	dash.stamina.refill_time = 3.0
	swim.overspeed_drag = 15.0
	var h: Dictionary = _capture(120, "x", 8.0).to_dict().header
	assert_eq(h.swim, {"max_speed": 9.5, "acceleration": swim.acceleration, "braking": swim.braking,
		"overspeed_drag": 15.0})
	assert_eq(h.weapon, {"fire_rate": 3.0, "damage": weapon.damage, "projectile_speed": weapon.projectile_speed,
		"magazine_size": 30, "reload_time": 2.0})
	assert_eq(h.dash, {"speed": 30.0, "duration": 0.2, "min_gap": 0.4, "charges": 4, "refill_time": 3.0})


func test_header_records_run_tunables_in_effect() -> void:
	waves.base_count = 7
	waves.growth = 3
	waves.spawn_interval = 0.5
	waves.intermission = 6.0
	waves.initial_delay = 1.5
	tissue = TissueField.new(9, 40.0)
	oxygen.supply_rate = 2.0
	oxygen.consumption_rate = 0.75
	player_health = Health.new(80.0)
	var h: Dictionary = _capture(60, "x", 6.5).to_dict().header
	assert_eq(h.bacterium, {
		"speed": Bacterium.SPEED, "max_health": Bacterium.MAX_HEALTH,
		"attack_damage": Bacterium.ATTACK_DAMAGE, "attack_interval": Bacterium.ATTACK_INTERVAL,
		"attack_reach": Bacterium.ATTACK_REACH, "aggro_radius": 6.5})
	assert_eq(h.waves, {"base_count": 7, "growth": 3, "spawn_interval": 0.5, "intermission": 6.0, "initial_delay": 1.5})
	assert_eq(h.tissue, {"count": 9, "unit_health": 40.0})
	assert_eq(h.oxygen, {"supply_rate": 2.0, "consumption_rate": 0.75, "max_level": Oxygen.MAX_LEVEL})
	assert_eq(h.player, {"max_health": 80.0})


func test_header_names_the_rules_played_and_their_numbers() -> void:
	RuleSet.chosen = "mark"
	var rules: Dictionary = _capture(60, "x", 8.0).to_dict().header.rules
	RuleSet.chosen = RuleSet.TODAY
	var played: Dictionary = RuleSet.SETS.mark
	assert_eq(rules, {"name": "mark", "heals": played.heals, "wave_limit": played.wave_limit, "marks_bites": true})
	assert_eq(capture.to_dict().header.rules, {"name": "now", "heals": 0, "wave_limit": 0.0, "marks_bites": false})


func test_format_version_is_eight_with_dashes_and_events() -> void:
	assert_eq(capture.to_dict().header.version, 8)
	assert_eq(capture.to_dict().dashes.size(), 0)
	assert_eq(capture.to_dict().events.size(), 0)


func test_dash_event_records_time_origin_and_direction() -> void:
	capture.add_dash(2.5, Vector3(1, 2, 3), Vector3(0, 0, -1))
	assert_eq(capture.to_dict().dashes, [{"t": 2.5, "origin": [1.0, 2.0, 3.0], "dir": [0.0, 0.0, -1.0]}])


func test_sample_records_state_and_derived_speed() -> void:
	capture.add_sample(0.5, Vector3(1, 2, 3), Vector3(3, 0, 4), Vector3(0, 0, -1), 0.25, -0.1, 70.0, 88.5, 2, 4, 11, 1, 17)
	var doc := capture.to_dict()
	assert_eq(doc.header.sample_count, 1)
	assert_eq(doc.samples[0], {
		"t": 0.5, "pos": [1.0, 2.0, 3.0], "vel": [3.0, 0.0, 4.0], "speed": 5.0,
		"wish": [0.0, 0.0, -1.0], "yaw": 0.25, "pitch": -0.1,
		"health": 70.0, "oxygen": 88.5, "wave": 2, "bacteria": 4, "tissue": 11, "stamina": 1, "ammo": 17})


func test_fire_event_records_time_origin_and_direction() -> void:
	capture.add_fire(1.25, Vector3(0, 1, 0), Vector3(0, 0, -1))
	assert_eq(capture.to_dict().fires, [{"t": 1.25, "origin": [0.0, 1.0, 0.0], "dir": [0.0, 0.0, -1.0]}])


func test_run_events_record_time_type_and_payload_in_order() -> void:
	capture.add_wave_start(2.0, 1)
	capture.add_spawn(2.0, 0, Vector3(1, 2, 3), 1)
	capture.add_hit(3.5, "bacterium", 10.0, 0)
	capture.add_kill(4.0, 0)
	capture.add_reload(4.5, true)
	capture.add_reload(4.75, false)
	capture.add_player_damage(5.0, 10.0, 90.0)
	capture.add_tissue_damage(6.0, 4, 10.0, 40.0)
	capture.add_tissue_death(7.0, 4)
	capture.add_tissue_healed(7.5, 4)
	capture.add_run_end(8.0, "PLAYER_DEAD", 7.5)
	capture.add_window(9.0, Vector2i(2560, 1440))
	assert_eq(capture.to_dict().events, [
		{"t": 2.0, "type": "wave_start", "wave": 1},
		{"t": 2.0, "type": "spawn", "id": 0, "pos": [1.0, 2.0, 3.0], "wave": 1},
		{"t": 3.5, "type": "hit", "target": "bacterium", "damage": 10.0, "id": 0},
		{"t": 4.0, "type": "kill", "id": 0},
		{"t": 4.5, "type": "reload", "manual": true},
		{"t": 4.75, "type": "reload", "manual": false},
		{"t": 5.0, "type": "player_damage", "amount": 10.0, "health": 90.0},
		{"t": 6.0, "type": "tissue_damage", "unit": 4, "amount": 10.0, "health": 40.0},
		{"t": 7.0, "type": "tissue_death", "unit": 4},
		{"t": 7.5, "type": "tissue_healed", "unit": 4},
		{"t": 8.0, "type": "run_end", "reason": "PLAYER_DEAD", "survival_time": 7.5},
		{"t": 9.0, "type": "window", "size": [2560, 1440]},
	])


func test_a_drawn_frame_records_real_cpu_and_gpu_time_in_microseconds() -> void:
	capture.add_frame(1_000_000, 10, 0.0, 0.0)
	assert_eq(capture.to_dict().frames.frame_us.size(), 0, "the first call only starts the clock")
	capture.add_frame(1_004_166, 11, 1.25, 2.5)
	capture.add_frame(1_012_000, 12, 1.5, 0.0)
	var frames: Dictionary = capture.to_dict().frames
	assert_eq(Array(frames.frame_us), [4166, 7834])
	assert_eq(Array(frames.cpu_us), [1250, 1500])
	assert_eq(Array(frames.gpu_us), [2500, 0])


func test_time_without_a_drawn_frame_is_not_a_frame() -> void:
	capture.add_frame(1_000_000, 10, 0.0, 0.0)
	capture.add_frame(9_000_000, 900, 1.0, 1.0)  # the window was minimised: the engine looped but drew nothing
	capture.add_frame(9_005_000, 901, 1.0, 1.0)
	assert_eq(Array(capture.to_dict().frames.frame_us), [5000], "the time it was hidden is no slow frame")


func test_header_records_the_display_and_nothing_else_about_the_machine() -> void:
	var display: Dictionary = capture.to_dict().header.display
	assert_eq(display.keys(), ["adapter", "renderer", "window", "refresh_hz", "vsync"])
	assert_eq(display.renderer, "%s (%s)" % [
		RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name()])
	assert_eq(display.window.size(), 2)
	assert_eq(display.vsync, "enabled")


func test_an_unknown_refresh_rate_is_minus_one() -> void:
	assert_eq(RideCapture.known_rate(143.9), 143.9)
	assert_eq(RideCapture.known_rate(NAN), -1.0, "JSON has no NaN")
	assert_eq(RideCapture.known_rate(-1.0), -1.0)


func test_shown_path_is_the_folder_as_the_system_writes_it() -> void:
	assert_eq(RideCapture.shown_path("C:/Users/a/captures", "Windows"), "C:\\Users\\a\\captures")
	assert_eq(RideCapture.shown_path("/home/a/captures", "Linux"), "/home/a/captures")


func test_sample_count_tracks_samples() -> void:
	for i in 5:
		_sample(i / 60.0)
	assert_eq(capture.sample_count(), 5)
	assert_eq(capture.to_dict().header.sample_count, 5)


func test_captures_go_to_the_project_from_source_and_to_user_data_when_packaged() -> void:
	assert_eq(RideCapture.capture_dir(false), "res://captures")
	assert_eq(RideCapture.capture_dir(true), "user://captures")


func test_free_path_never_reuses_a_taken_capture_name() -> void:
	var dir := ProjectSettings.globalize_path("user://test_ride_capture_paths")
	DirAccess.make_dir_recursive_absolute(dir)
	for name in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(name))
	assert_eq(RideCapture.free_path(dir, "S"), dir.path_join("ride_S.json"))
	FileAccess.open(dir.path_join("ride_S.json"), FileAccess.WRITE).close()
	assert_eq(RideCapture.free_path(dir, "S"), dir.path_join("ride_S_2.json"), "a second run in the same second")
	FileAccess.open(dir.path_join("ride_S_2.json"), FileAccess.WRITE).close()
	assert_eq(RideCapture.free_path(dir, "S"), dir.path_join("ride_S_3.json"))
	for name in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(name))


func test_json_round_trips() -> void:
	_sample(0.0)
	capture.add_fire(0.0, Vector3.ZERO, Vector3.FORWARD)
	capture.add_dash(0.0, Vector3.ZERO, Vector3.FORWARD)
	capture.add_kill(0.0, 3)
	capture.add_frame(0, 1, 0.0, 0.0)
	capture.add_frame(4166, 2, 1.0, 2.0)
	assert_eq(capture.event_count(), 1)
	var parsed: Dictionary = JSON.parse_string(capture.to_json())
	assert_eq(parsed.dashes.size(), 1)
	assert_eq(int(parsed.header.sample_count), 1)
	assert_eq(parsed.samples.size(), 1)
	assert_eq(parsed.fires.size(), 1)
	assert_eq(parsed.events.size(), 1)
	assert_eq(parsed.frames, {"frame_us": [4166.0], "cpu_us": [1000.0], "gpu_us": [2000.0]})
	assert_eq(parsed.header.probe, "ride_probe")
