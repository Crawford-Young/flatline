extends GutTest

const P := EnemyTargeting.PLAYER


func test_player_within_aggro_is_chosen() -> void:
	var tissue: Array[Vector3] = [Vector3(1, 0, 0)]
	assert_eq(EnemyTargeting.pick(Vector3.ZERO, Vector3(0, 0, 3), 5.0, tissue), P)


func test_player_exactly_at_aggro_radius_is_chosen() -> void:
	var tissue: Array[Vector3] = [Vector3(1, 0, 0)]
	assert_eq(EnemyTargeting.pick(Vector3.ZERO, Vector3(0, 0, 5), 5.0, tissue), P)


func test_outside_aggro_picks_nearest_tissue() -> void:
	var tissue: Array[Vector3] = [Vector3(10, 0, 0), Vector3(2, 0, 0), Vector3(-5, 0, 0)]
	assert_eq(EnemyTargeting.pick(Vector3.ZERO, Vector3(0, 0, 50), 5.0, tissue), 1)


func test_tie_goes_to_lowest_index() -> void:
	var tissue: Array[Vector3] = [Vector3(9, 0, 0), Vector3(3, 0, 0), Vector3(-3, 0, 0)]
	assert_eq(EnemyTargeting.pick(Vector3.ZERO, Vector3(0, 0, 50), 5.0, tissue), 1)


func test_no_tissue_left_targets_player_even_far_away() -> void:
	var tissue: Array[Vector3] = []
	assert_eq(EnemyTargeting.pick(Vector3.ZERO, Vector3(0, 0, 500), 5.0, tissue), P)


func test_player_sentinel_is_not_a_valid_tissue_index() -> void:
	assert_lt(EnemyTargeting.PLAYER, 0)
