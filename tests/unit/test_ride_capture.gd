extends GutTest
## The ride probe's capture document: header with tunables and sample count, per-tick samples, fires.

const RideCapture := preload("res://tools/probe/ride_capture.gd")

var capture: RideCapture
var swim: SwimMotion
var weapon: Weapon
var dash: Dash


func before_each() -> void:
	swim = SwimMotion.new()
	weapon = Weapon.new()
	dash = Dash.new()
	capture = RideCapture.new(swim, weapon, dash, 60, "2026-11-13T12:00:00")


func test_empty_capture_has_header_and_zero_samples() -> void:
	var doc := capture.to_dict()
	assert_eq(doc.header.sample_count, 0)
	assert_eq(doc.samples.size(), 0)
	assert_eq(doc.fires.size(), 0)
	assert_eq(doc.header.tick_hz, 60)
	assert_eq(doc.header.started, "2026-11-13T12:00:00")


func test_header_records_tunables_in_effect() -> void:
	swim.max_speed = 9.5
	weapon.fire_rate = 3.0
	dash.speed = 30.0
	dash.duration = 0.2
	dash.cooldown = 2.0
	var h: Dictionary = RideCapture.new(swim, weapon, dash, 120, "x").to_dict().header
	assert_eq(h.swim, {"max_speed": 9.5, "acceleration": swim.acceleration, "braking": swim.braking})
	assert_eq(h.weapon, {"fire_rate": 3.0, "damage": weapon.damage, "projectile_speed": weapon.projectile_speed})
	assert_eq(h.dash, {"speed": 30.0, "duration": 0.2, "cooldown": 2.0})


func test_format_version_is_two_with_dashes() -> void:
	assert_eq(capture.to_dict().header.version, 2)
	assert_eq(capture.to_dict().dashes.size(), 0)


func test_dash_event_records_time_origin_and_direction() -> void:
	capture.add_dash(2.5, Vector3(1, 2, 3), Vector3(0, 0, -1))
	assert_eq(capture.to_dict().dashes, [{"t": 2.5, "origin": [1.0, 2.0, 3.0], "dir": [0.0, 0.0, -1.0]}])


func test_sample_records_state_and_derived_speed() -> void:
	capture.add_sample(0.5, Vector3(1, 2, 3), Vector3(3, 0, 4), Vector3(0, 0, -1), 0.25, -0.1)
	var doc := capture.to_dict()
	assert_eq(doc.header.sample_count, 1)
	assert_eq(doc.samples[0], {
		"t": 0.5, "pos": [1.0, 2.0, 3.0], "vel": [3.0, 0.0, 4.0], "speed": 5.0,
		"wish": [0.0, 0.0, -1.0], "yaw": 0.25, "pitch": -0.1})


func test_fire_event_records_time_origin_and_direction() -> void:
	capture.add_fire(1.25, Vector3(0, 1, 0), Vector3(0, 0, -1))
	assert_eq(capture.to_dict().fires, [{"t": 1.25, "origin": [0.0, 1.0, 0.0], "dir": [0.0, 0.0, -1.0]}])


func test_sample_count_tracks_samples() -> void:
	for i in 5:
		capture.add_sample(i / 60.0, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 0.0, 0.0)
	assert_eq(capture.sample_count(), 5)
	assert_eq(capture.to_dict().header.sample_count, 5)


func test_json_round_trips() -> void:
	capture.add_sample(0.0, Vector3(1, 0, 0), Vector3.ZERO, Vector3.ZERO, 0.0, 0.0)
	capture.add_fire(0.0, Vector3.ZERO, Vector3.FORWARD)
	capture.add_dash(0.0, Vector3.ZERO, Vector3.FORWARD)
	var parsed: Dictionary = JSON.parse_string(capture.to_json())
	assert_eq(parsed.dashes.size(), 1)
	assert_eq(int(parsed.header.sample_count), 1)
	assert_eq(parsed.samples.size(), 1)
	assert_eq(parsed.fires.size(), 1)
	assert_eq(parsed.header.probe, "ride_probe")
