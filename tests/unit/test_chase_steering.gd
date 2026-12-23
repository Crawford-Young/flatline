extends GutTest
## ChaseSteering: straight-line free-swimming chase that eases to a hold distance from the target,
## plus a bounded push away from crowding neighbours that can slow a chase but never stop it.

const EPS := 0.0001
const NONE: Array[Vector3] = []

var steering: ChaseSteering


func before_each() -> void:
	# speed 5 m/s, hold 1.1 m, arrive band 0.5 m, spacing 1.2 m, push weight 0.5
	steering = ChaseSteering.new(5.0, 1.1, 0.5, 1.2, 0.5)


func test_keeps_its_tunables() -> void:
	assert_eq(steering.speed, 5.0)
	assert_eq(steering.hold_distance, 1.1)
	assert_eq(steering.arrive_band, 0.5)
	assert_eq(steering.spacing, 1.2)
	assert_eq(steering.separation_weight, 0.5)


func test_far_target_is_chased_at_full_speed_straight_at_it() -> void:
	var v := steering.chase(Vector3(1, 2, 3), Vector3(1, 2, -17))
	assert_almost_eq(v, Vector3(0, 0, -5), Vector3.ONE * EPS)


func test_chase_is_full_3d() -> void:
	var v := steering.chase(Vector3.ZERO, Vector3(10, 10, 10))
	assert_almost_eq(v, Vector3.ONE.normalized() * 5.0, Vector3.ONE * EPS, "climbs and dives: no gravity, no floor")


func test_holds_still_within_the_hold_distance() -> void:
	assert_eq(steering.chase(Vector3.ZERO, Vector3(0, 0, -1.1)), Vector3.ZERO)
	assert_eq(steering.chase(Vector3.ZERO, Vector3(0, 0.5, 0)), Vector3.ZERO)
	assert_eq(steering.chase(Vector3.ZERO, Vector3.ZERO), Vector3.ZERO, "on the target: no direction, no NaN")


func test_eases_in_across_the_arrive_band() -> void:
	var halfway := steering.chase(Vector3.ZERO, Vector3(0, 0, -1.35))
	assert_almost_eq(halfway, Vector3(0, 0, -2.5), Vector3.ONE * EPS, "half the band: half speed")
	var edge := steering.chase(Vector3.ZERO, Vector3(0, 0, -1.6))
	assert_almost_eq(edge, Vector3(0, 0, -5), Vector3.ONE * EPS, "full speed from the band's outer edge")


func test_zero_arrive_band_is_full_speed_up_to_the_hold() -> void:
	steering.arrive_band = 0.0
	assert_almost_eq(steering.chase(Vector3.ZERO, Vector3(0, 0, -1.2)), Vector3(0, 0, -5), Vector3.ONE * EPS)


func test_zero_hold_distance_stops_on_the_target_without_nan() -> void:
	steering.hold_distance = 0.0
	assert_eq(steering.chase(Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)


func test_no_neighbours_no_push() -> void:
	assert_eq(steering.separation(Vector3.ZERO, NONE), Vector3.ZERO)


func test_neighbour_beyond_spacing_does_not_push() -> void:
	var far: Array[Vector3] = [Vector3(1.2, 0, 0), Vector3(0, 5, 0)]
	assert_eq(steering.separation(Vector3.ZERO, far), Vector3.ZERO)


func test_close_neighbour_pushes_straight_away_harder_when_closer() -> void:
	var near: Array[Vector3] = [Vector3(0.3, 0, 0)]
	var nearer: Array[Vector3] = [Vector3(0.1, 0, 0)]
	var push := steering.separation(Vector3.ZERO, near)
	assert_almost_eq(push, Vector3(-0.75, 0, 0), Vector3.ONE * EPS, "1 - 0.3 / 1.2 along the away direction")
	assert_gt(steering.separation(Vector3.ZERO, nearer).length(), push.length())


func test_push_is_capped_at_unit_length_in_a_crowd() -> void:
	var crowd: Array[Vector3] = [Vector3(0.1, 0, 0), Vector3(0.1, 0.01, 0), Vector3(0.1, 0, 0.01)]
	assert_almost_eq(steering.separation(Vector3.ZERO, crowd).length(), 1.0, EPS)


func test_coincident_neighbour_is_ignored_not_nan() -> void:
	var same: Array[Vector3] = [Vector3(2, 2, 2)]
	assert_eq(steering.separation(Vector3(2, 2, 2), same), Vector3.ZERO)


func test_velocity_is_the_chase_when_alone() -> void:
	var v := steering.velocity(Vector3.ZERO, Vector3(0, 0, -10), NONE)
	assert_almost_eq(v, Vector3(0, 0, -5), Vector3.ONE * EPS)


func test_velocity_never_exceeds_speed() -> void:
	var beside: Array[Vector3] = [Vector3(0.05, 0, 0)]
	var v := steering.velocity(Vector3.ZERO, Vector3(0, 0, -10), beside)
	assert_lte(v.length(), 5.0 + EPS)
	assert_lt(v.x, 0.0, "veers away from the neighbour")


func test_a_neighbour_dead_ahead_slows_but_never_stops_the_chase() -> void:
	# The worst case: a neighbour almost on top of it, exactly between it and the target.
	var ahead: Array[Vector3] = [Vector3(0, 0, -0.0002)]
	var v := steering.velocity(Vector3.ZERO, Vector3(0, 0, -10), ahead)
	assert_lte(v.z, -5.0 * 0.5 + EPS, "still closes at speed * (1 - separation_weight)")


func test_held_in_a_crowd_it_drifts_apart_only() -> void:
	var beside: Array[Vector3] = [Vector3(0.6, 0, -1.0)]
	var v := steering.velocity(Vector3(0, 0, -1.0), Vector3.ZERO, beside)
	assert_almost_eq(v, Vector3(-1.25, 0, 0), Vector3.ONE * EPS, "inside the hold: only the push, at weight * speed * strength")


# --- round a wall in the way ----------------------------------------------------------------

const WALL := Vector3(0, 0, 1)  ## outward normal of a wall that stops a swim along -z


func test_head_on_to_a_wall_it_goes_along_it_at_full_steering_speed_the_way_it_already_drifts() -> void:
	var v := steering.round_wall(Vector3(0, 0, -5), Vector3(0.1, 0, -3), WALL)
	assert_almost_eq(v, Vector3(5, 0, 0), Vector3.ONE * EPS)


func test_it_keeps_that_way_even_when_the_target_pulls_it_back() -> void:
	var v := steering.round_wall(Vector3(-1, 0, -4), Vector3(2, 0, 0), WALL)
	assert_almost_eq(v, Vector3(sqrt(17.0), 0, 0), Vector3.ONE * EPS, "or it would hang where the two cancel")


func test_dead_still_against_a_wall_it_still_picks_a_way() -> void:
	for normal: Vector3 in [Vector3.BACK, Vector3.UP, Vector3.RIGHT, Vector3.ONE.normalized()]:
		var v := steering.round_wall(-normal * 5.0, Vector3.ZERO, normal)
		assert_almost_eq(v.length(), 5.0, EPS, "wall facing %s" % normal)
		assert_almost_eq(v.dot(normal), 0.0, EPS, "wall facing %s" % normal)


func test_a_slanted_approach_picks_the_way_it_slants() -> void:
	var v := steering.round_wall(Vector3(-3, 0, -4), Vector3.ZERO, WALL)
	assert_almost_eq(v, Vector3(-5, 0, 0), Vector3.ONE * EPS)


func test_it_goes_round_level_and_never_up_or_down() -> void:
	# The pillars stand upright: one that climbs instead comes back down once the target is far below it.
	var drifting := steering.round_wall(Vector3(0, 0, -5), Vector3(0.5, 3, 0), WALL)
	assert_almost_eq(drifting, Vector3(5, 0, 0), Vector3.ONE * EPS, "the level part of its drift")
	for drift: Vector3 in [Vector3.ZERO, Vector3(0, 3, 0)]:
		var v := steering.round_wall(Vector3(0, 3, -4), drift, WALL)
		assert_almost_eq(absf(v.x), 5.0, EPS, "drift %s" % drift)


func test_along_a_leaning_wall_it_still_stays_on_the_wall() -> void:
	var leaning := Vector3(1, 1, 1).normalized()
	var v := steering.round_wall(-leaning * 5.0, Vector3(2, 0, -0.5), leaning)
	assert_almost_eq(v.dot(leaning), 0.0, EPS)
	assert_almost_eq(v.length(), 5.0, EPS)


func test_at_a_shallow_angle_it_goes_along_the_wall_no_slower() -> void:
	var v := steering.round_wall(Vector3(4, 0, -3), Vector3(-1, 0, 0), WALL)
	assert_almost_eq(v, Vector3(5, 0, 0), Vector3.ONE * EPS)


func test_a_wall_beside_or_behind_leaves_the_steering_alone() -> void:
	for steer: Vector3 in [Vector3(4, 0, 3), Vector3(5, 0, 0), Vector3(0, 0, 5), Vector3.ZERO]:
		assert_eq(steering.round_wall(steer, Vector3(-1, 0, 0), WALL), steer)
