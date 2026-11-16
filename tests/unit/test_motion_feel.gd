extends GutTest
## MotionFeel: speed FOV, strafe roll and body bank, each eased toward a target read off the
## view-space velocity (x right, y up, -z forward).

const EPS := 0.000001

var feel: MotionFeel


func before_each() -> void:
	feel = MotionFeel.new()
	feel.rest_fov = 70.0
	feel.swim_fov = 80.0
	feel.dash_fov = 90.0
	feel.max_speed = 5.0
	feel.dash_speed = 15.0
	feel.max_roll = 0.04
	feel.max_bank = 0.2
	feel.fov_rate = 4.0
	feel.roll_rate = 10.0
	feel.bank_rate = 10.0
	feel.fov = 70.0  # the eased state starts at REST_FOV; begin this fixture at its own rest


func test_starts_level_at_the_rest_fov() -> void:
	var fresh := MotionFeel.new()
	assert_eq(fresh.fov, MotionFeel.REST_FOV)
	assert_eq(fresh.roll, 0.0)
	assert_eq(fresh.bank, Vector2.ZERO)


func test_fov_target_runs_rest_to_swim_to_dash_on_speed() -> void:
	assert_almost_eq(feel.fov_for(0.0), 70.0, EPS)
	assert_almost_eq(feel.fov_for(2.5), 75.0, EPS, "halfway to max_speed")
	assert_almost_eq(feel.fov_for(5.0), 80.0, EPS)
	assert_almost_eq(feel.fov_for(10.0), 85.0, EPS, "halfway from max_speed to dash_speed")
	assert_almost_eq(feel.fov_for(15.0), 90.0, EPS)
	assert_almost_eq(feel.fov_for(40.0), 90.0, EPS, "never past the dash fov")


func test_fov_target_survives_degenerate_speeds() -> void:
	feel.max_speed = 0.0
	feel.dash_speed = 0.0
	assert_almost_eq(feel.fov_for(0.0), 70.0, EPS)
	assert_almost_eq(feel.fov_for(1.0), 90.0, EPS, "no divide by zero: any motion is past both stops")


func test_fov_eases_toward_its_target_at_fov_rate() -> void:
	feel.tick(Vector3(0, 0, -5.0), 0.1)
	assert_almost_eq(feel.fov, 80.0 + (70.0 - 80.0) * exp(-4.0 * 0.1), EPS, "no pop: part way")


func test_easing_does_not_depend_on_the_frame_rate() -> void:
	var coarse := _copy()
	coarse.tick(Vector3(3.0, 0, -4.0), 0.1)
	for i in 10:
		feel.tick(Vector3(3.0, 0, -4.0), 0.01)
	assert_almost_eq(feel.fov, coarse.fov, 0.00001)
	assert_almost_eq(feel.roll, coarse.roll, EPS)
	assert_almost_eq(feel.bank, coarse.bank, Vector2.ONE * EPS)


func test_roll_target_is_signed_by_the_rightward_speed_over_max_speed() -> void:
	assert_almost_eq(feel.roll_for(Vector3(2.5, 0, 0)), 0.02, EPS, "half speed right, half roll right")
	assert_almost_eq(feel.roll_for(Vector3(-5.0, 0, 0)), -0.04, EPS, "full speed left")
	assert_almost_eq(feel.roll_for(Vector3(15.0, 0, 0)), 0.04, EPS, "a sideways dash holds at max_roll")
	assert_almost_eq(feel.roll_for(Vector3(0, 3.0, -5.0)), 0.0, EPS, "no roll without sideways motion")


func test_roll_eases_at_roll_rate() -> void:
	feel.tick(Vector3(5.0, 0, 0), 0.05)
	assert_almost_eq(feel.roll, 0.04 * (1.0 - exp(-10.0 * 0.05)), EPS)


func test_bank_leans_toward_the_velocity_in_view_space() -> void:
	assert_almost_eq(feel.bank_for(Vector3(0, 0, -2.5)), Vector2(0, 0.1), Vector2.ONE * EPS, "forward: lean forward")
	assert_almost_eq(feel.bank_for(Vector3(0, 0, 5.0)), Vector2(0, -0.2), Vector2.ONE * EPS, "back: lean back")
	assert_almost_eq(feel.bank_for(Vector3(-5.0, 0, 0)), Vector2(-0.2, 0), Vector2.ONE * EPS, "left: lean left")
	assert_almost_eq(feel.bank_for(Vector3(0, 5.0, 0)), Vector2.ZERO, Vector2.ONE * EPS, "straight up: stays upright")


func test_bank_never_passes_max_bank_in_any_direction() -> void:
	var diagonal := feel.bank_for(Vector3(5.0, 0, -5.0))
	assert_almost_eq(diagonal.length(), 0.2, EPS, "a fast diagonal tilts max_bank in total, not per axis")
	assert_almost_eq(diagonal.x, diagonal.y, EPS, "toward the diagonal")
	assert_almost_eq(feel.bank_for(Vector3(0, 0, -15.0)).length(), 0.2, EPS, "a dash holds at max_bank")


func test_bank_eases_at_bank_rate_and_levels_at_rest() -> void:
	feel.tick(Vector3(0, 0, -5.0), 0.05)
	assert_almost_eq(feel.bank.y, 0.2 * (1.0 - exp(-10.0 * 0.05)), EPS)
	feel.tick(Vector3.ZERO, 5.0)
	assert_eq(feel.bank, Vector2.ZERO, "exactly level once settled")
	assert_eq(feel.roll, 0.0)
	assert_eq(feel.fov, 70.0)


func test_zero_or_negative_delta_changes_nothing() -> void:
	feel.tick(Vector3(5.0, 0, -5.0), 0.05)
	var fov := feel.fov
	var roll := feel.roll
	var bank := feel.bank
	feel.tick(Vector3(-15.0, 0, 15.0), 0.0)
	feel.tick(Vector3(-15.0, 0, 15.0), -1.0)
	assert_eq(feel.fov, fov)
	assert_eq(feel.roll, roll)
	assert_eq(feel.bank, bank)


func test_defaults_are_the_named_feel_constants() -> void:
	var fresh := MotionFeel.new()
	assert_eq(fresh.rest_fov, MotionFeel.REST_FOV)
	assert_eq(fresh.swim_fov, MotionFeel.SWIM_FOV)
	assert_eq(fresh.dash_fov, MotionFeel.DASH_FOV)
	assert_eq(fresh.max_speed, MotionFeel.MAX_SPEED)
	assert_eq(fresh.dash_speed, MotionFeel.DASH_SPEED)
	assert_eq(fresh.fov_rate, MotionFeel.FOV_RATE)
	assert_eq(fresh.max_roll, MotionFeel.MAX_ROLL)
	assert_eq(fresh.roll_rate, MotionFeel.ROLL_RATE)
	assert_eq(fresh.max_bank, MotionFeel.MAX_BANK)
	assert_eq(fresh.bank_rate, MotionFeel.BANK_RATE)
	assert_almost_eq(MotionFeel.REST_FOV, 75.0, EPS)
	assert_almost_eq(MotionFeel.SWIM_FOV, 79.0, EPS)
	assert_almost_eq(MotionFeel.DASH_FOV, 87.0, EPS)
	assert_almost_eq(MotionFeel.MAX_SPEED, SwimMotion.new().max_speed, EPS, "the swim top speed")
	assert_almost_eq(MotionFeel.DASH_SPEED, Dash.new().speed, EPS, "the dash speed")
	assert_almost_eq(MotionFeel.FOV_RATE, 6.0, EPS)
	assert_almost_eq(MotionFeel.MAX_ROLL, deg_to_rad(2.0), EPS)
	assert_almost_eq(MotionFeel.ROLL_RATE, 8.0, EPS)
	assert_almost_eq(MotionFeel.MAX_BANK, deg_to_rad(12.0), EPS)
	assert_almost_eq(MotionFeel.BANK_RATE, 8.0, EPS)


func _copy() -> MotionFeel:
	var other := MotionFeel.new()
	for property in ["rest_fov", "swim_fov", "dash_fov", "max_speed", "dash_speed", "max_roll", "max_bank",
			"fov_rate", "roll_rate", "bank_rate", "fov", "roll", "bank"]:
		other.set(property, feel.get(property))
	return other
