extends GutTest
## SpawnPicker: where the next enemy appears. A candidate is free when it is far enough from the
## player and from every enemy already in the chamber; the search starts at a cursor and wraps.

const FAR := 10.0  ## min distance from the player in these tests
const GAP := 2.0  ## min distance from any occupied position in these tests

var candidates: Array[Vector3] = [
	Vector3(20, 0, 0), Vector3(0, 20, 0), Vector3(0, 0, 20), Vector3(-20, 0, 0),
]
var nobody: Array[Vector3] = []


func test_takes_the_cursor_candidate_when_it_is_free() -> void:
	assert_eq(SpawnPicker.pick(candidates, 0, Vector3.ZERO, FAR, nobody, GAP), 0)
	assert_eq(SpawnPicker.pick(candidates, 2, Vector3.ZERO, FAR, nobody, GAP), 2)


func test_skips_a_candidate_on_top_of_the_player() -> void:
	assert_eq(SpawnPicker.pick(candidates, 1, Vector3(0, 15, 0), FAR, nobody, GAP), 2)


func test_skips_a_candidate_another_enemy_still_occupies() -> void:
	var occupied: Array[Vector3] = [Vector3(0.5, 20, 0)]
	assert_eq(SpawnPicker.pick(candidates, 1, Vector3.ZERO, FAR, occupied, GAP), 2)


func test_an_enemy_that_has_swum_away_frees_the_point() -> void:
	var occupied: Array[Vector3] = [Vector3(0, 17, 0)]
	assert_eq(SpawnPicker.pick(candidates, 1, Vector3.ZERO, FAR, occupied, GAP), 1)


func test_the_minimum_distances_themselves_are_allowed() -> void:
	var occupied: Array[Vector3] = [Vector3(GAP, 20, 0)]
	assert_eq(SpawnPicker.pick(candidates, 1, Vector3(0, 20 - FAR, 0), FAR, occupied, GAP), 1)


func test_wraps_past_the_last_candidate() -> void:
	var player := Vector3(-20, 0, 0)
	assert_eq(SpawnPicker.pick(candidates, 3, player, FAR, nobody, GAP), 0)


func test_a_cursor_out_of_range_wraps_into_it() -> void:
	assert_eq(SpawnPicker.pick(candidates, 6, Vector3.ZERO, FAR, nobody, GAP), 2)
	assert_eq(SpawnPicker.pick(candidates, -1, Vector3.ZERO, FAR, nobody, GAP), 3)


func test_none_when_every_candidate_is_taken() -> void:
	var occupied: Array[Vector3] = candidates.duplicate()
	assert_eq(SpawnPicker.pick(candidates, 0, Vector3.ZERO, FAR, occupied, GAP), SpawnPicker.NONE)


func test_none_without_candidates() -> void:
	var empty: Array[Vector3] = []
	assert_eq(SpawnPicker.pick(empty, 0, Vector3.ZERO, FAR, nobody, GAP), SpawnPicker.NONE)
	assert_eq(SpawnPicker.NONE, -1)
