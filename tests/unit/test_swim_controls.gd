extends GutTest

const EPS := 0.0001


func test_forward_at_rest_view_is_minus_z() -> void:
	var wish := SwimControls.wish_direction(0.0, 0.0, 1.0, 0.0, 0.0)
	assert_almost_eq(wish, Vector3(0, 0, -1), Vector3.ONE * EPS)


func test_back_is_opposite_of_forward() -> void:
	var wish := SwimControls.wish_direction(0.7, 0.3, -1.0, 0.0, 0.0)
	var fwd := SwimControls.wish_direction(0.7, 0.3, 1.0, 0.0, 0.0)
	assert_almost_eq(wish, -fwd, Vector3.ONE * EPS)


func test_forward_follows_yaw() -> void:
	# Yaw +90 deg turns the view left (counter-clockwise seen from above): forward becomes -X.
	var wish := SwimControls.wish_direction(PI / 2.0, 0.0, 1.0, 0.0, 0.0)
	assert_almost_eq(wish, Vector3(-1, 0, 0), Vector3.ONE * EPS)


func test_forward_includes_pitch() -> void:
	# Looking 45 deg up: forward climbs as fast as it advances.
	var wish := SwimControls.wish_direction(0.0, PI / 4.0, 1.0, 0.0, 0.0)
	assert_almost_eq(wish.y, sqrt(0.5), EPS)
	assert_almost_eq(wish.z, -sqrt(0.5), EPS)
	assert_almost_eq(wish.x, 0.0, EPS)


func test_strafe_right_is_plus_x_at_rest_view() -> void:
	var wish := SwimControls.wish_direction(0.0, 0.0, 0.0, 1.0, 0.0)
	assert_almost_eq(wish, Vector3(1, 0, 0), Vector3.ONE * EPS)


func test_strafe_stays_horizontal_under_pitch() -> void:
	var wish := SwimControls.wish_direction(0.4, -1.2, 0.0, 1.0, 0.0)
	assert_almost_eq(wish.y, 0.0, EPS)
	assert_almost_eq(wish.length(), 1.0, EPS)


func test_vertical_is_world_up_regardless_of_view() -> void:
	var wish := SwimControls.wish_direction(1.3, 0.9, 0.0, 0.0, 1.0)
	assert_almost_eq(wish, Vector3.UP, Vector3.ONE * EPS)
	var down := SwimControls.wish_direction(-2.0, -0.5, 0.0, 0.0, -1.0)
	assert_almost_eq(down, Vector3.DOWN, Vector3.ONE * EPS)


func test_no_input_is_zero_wish() -> void:
	assert_eq(SwimControls.wish_direction(0.5, 0.5, 0.0, 0.0, 0.0), Vector3.ZERO)


func test_combined_input_sums_axes() -> void:
	var wish := SwimControls.wish_direction(0.0, 0.0, 1.0, 1.0, 1.0)
	assert_almost_eq(wish, Vector3(1, 1, -1), Vector3.ONE * EPS)


func test_look_mouse_right_turns_view_right() -> void:
	var look := SwimControls.look(0.0, 0.0, Vector2(100, 0), 0.01)
	assert_almost_eq(look.x, -1.0, EPS)
	assert_almost_eq(look.y, 0.0, EPS)


func test_look_mouse_up_pitches_view_up() -> void:
	# Screen y grows downward, so a negative relative y is the mouse moving up.
	var look := SwimControls.look(0.0, 0.0, Vector2(0, -50), 0.01)
	assert_almost_eq(look.y, 0.5, EPS)


func test_look_pitch_is_clamped_both_ways() -> void:
	var up := SwimControls.look(0.0, 0.0, Vector2(0, -100000), 0.01)
	assert_almost_eq(up.y, SwimControls.MAX_PITCH, EPS)
	var down := SwimControls.look(0.0, 0.0, Vector2(0, 100000), 0.01)
	assert_almost_eq(down.y, -SwimControls.MAX_PITCH, EPS)
	assert_lt(SwimControls.MAX_PITCH, PI / 2.0)


func test_look_yaw_wraps_into_minus_pi_to_pi() -> void:
	var look := SwimControls.look(3.0, 0.0, Vector2(-100, 0), 0.01)
	assert_almost_eq(look.x, 4.0 - TAU, EPS)


func test_aim_direction_points_at_target() -> void:
	var dir := SwimControls.aim_direction(Vector3(1, 2, 3), Vector3(1, 2, -7), Vector3.RIGHT)
	assert_almost_eq(dir, Vector3(0, 0, -1), Vector3.ONE * EPS)


func test_aim_direction_is_unit_length() -> void:
	var dir := SwimControls.aim_direction(Vector3.ZERO, Vector3(3, 4, 12), Vector3.RIGHT)
	assert_almost_eq(dir.length(), 1.0, EPS)


func test_aim_direction_falls_back_when_target_is_origin() -> void:
	var dir := SwimControls.aim_direction(Vector3(5, 5, 5), Vector3(5, 5, 5), Vector3(0, 0, -3))
	assert_almost_eq(dir, Vector3(0, 0, -1), Vector3.ONE * EPS)
