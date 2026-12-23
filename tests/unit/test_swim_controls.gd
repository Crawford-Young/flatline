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


func test_arm_direction_points_at_a_far_front_target() -> void:
	var dir := SwimControls.arm_direction(Vector3(1, 1, 0), Vector3(1, 1, -10), Vector3(0, 0, -1))
	assert_almost_eq(dir, Vector3(0, 0, -1), Vector3.ONE * EPS)
	var angled := SwimControls.arm_direction(Vector3.ZERO, Vector3(5, 0, -5), Vector3(0, 0, -1))
	assert_almost_eq(angled, Vector3(sqrt(0.5), 0, -sqrt(0.5)), Vector3.ONE * EPS)


func test_arm_direction_uses_view_forward_when_target_is_too_close() -> void:
	var dir := SwimControls.arm_direction(Vector3.ZERO, Vector3(0.5, 0, -1.0), Vector3(0, 0, -2))
	assert_almost_eq(dir, Vector3(0, 0, -1), Vector3.ONE * EPS)


func test_arm_direction_close_limit_is_inclusive_of_the_minimum_distance() -> void:
	var target := Vector3(0.5, 0, -1.0).normalized() * SwimControls.MIN_ARM_AIM_DISTANCE
	var dir := SwimControls.arm_direction(Vector3.ZERO, target, Vector3(0, 0, -1))
	assert_almost_eq(dir, target.normalized(), Vector3.ONE * EPS, "at the minimum distance the arm still tracks the target")


func test_arm_direction_uses_view_forward_when_target_is_behind() -> void:
	var dir := SwimControls.arm_direction(Vector3.ZERO, Vector3(0, 0, 8), Vector3(0, 0, -1))
	assert_almost_eq(dir, Vector3(0, 0, -1), Vector3.ONE * EPS)
	var side := SwimControls.arm_direction(Vector3.ZERO, Vector3(8, 0, 0), Vector3(0, 0, -1))
	assert_almost_eq(side, Vector3(0, 0, -1), Vector3.ONE * EPS, "exactly abeam counts as not in front")


func test_shot_leaves_the_muzzle_when_it_can_aim_at_the_target() -> void:
	var muzzle := Vector3(0.3, 0.4, -1.0)
	var origin := SwimControls.shot_origin(muzzle, Vector3(0.5, 0.8, -9.0), Vector3(0.5, 0.8, 2.6), Vector3(0, 0, -1))
	assert_eq(origin, muzzle)


func test_shot_at_a_target_the_muzzle_is_past_starts_just_short_of_it_on_the_view_ray() -> void:
	var target := Vector3(0.5, 0.8, -0.6)
	var origin := SwimControls.shot_origin(Vector3(0.3, 0.4, -1.0), target, Vector3(0.5, 0.8, 2.6), Vector3(0, 0, -2))
	assert_almost_eq(origin, target + Vector3(0, 0, SwimControls.CONTACT_GAP), Vector3.ONE * EPS)
	assert_almost_eq(SwimControls.arm_direction(origin, target, Vector3(0, 0, -2)), Vector3(0, 0, -1), Vector3.ONE * EPS)


func test_point_blank_shot_never_starts_behind_the_view() -> void:
	var view := Vector3(0.5, 0.8, 2.6)
	var origin := SwimControls.shot_origin(Vector3(0.3, 0.4, -1.0), view + Vector3(0, 0, -0.1), view, Vector3(0, 0, -1))
	assert_almost_eq(origin, view, Vector3.ONE * EPS)


func test_shot_from_a_muzzle_behind_a_wall_starts_level_with_it_on_the_view_ray() -> void:
	var muzzle := Vector3(0.3, 0.4, -1.0)
	var target := Vector3(0.5, 0.8, -9.0)
	var origin := SwimControls.shot_origin(muzzle, target, Vector3(0.5, 0.8, 2.6), Vector3(0, 0, -2), true)
	assert_almost_eq(origin, Vector3(0.5, 0.8, -1.0), Vector3.ONE * EPS)


func test_shot_from_a_muzzle_behind_both_a_wall_and_the_view_starts_at_the_view() -> void:
	var view := Vector3(0.5, 0.8, -1.4)
	var origin := SwimControls.shot_origin(Vector3(0.3, 0.4, -1.0), Vector3(0.5, 0.8, -9.0), view, Vector3(0, 0, -1), true)
	assert_almost_eq(origin, view, Vector3.ONE * EPS)


func test_a_wall_before_the_muzzle_leaves_a_point_blank_shot_as_it_is() -> void:
	var target := Vector3(0.5, 0.8, -0.6)
	var origin := SwimControls.shot_origin(Vector3(0.3, 0.4, -1.0), target, Vector3(0.5, 0.8, 2.6), Vector3(0, 0, -1), true)
	assert_almost_eq(origin, target + Vector3(0, 0, SwimControls.CONTACT_GAP), Vector3.ONE * EPS)
