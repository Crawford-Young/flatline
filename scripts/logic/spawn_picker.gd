class_name SpawnPicker
extends RefCounted
## Where the next enemy appears: the first candidate from `start` (wrapping) that is at least
## `min_player_distance` from the player and `min_separation` from every occupied position, so two
## enemies never appear stacked and none appears on top of the player.

const NONE := -1  ## returned when every candidate is taken


static func pick(
	candidates: Array[Vector3], start: int, player_pos: Vector3, min_player_distance: float,
	occupied: Array[Vector3], min_separation: float
) -> int:
	var n := candidates.size()
	for step in n:
		var i := posmod(start + step, n)
		if _is_free(candidates[i], player_pos, min_player_distance, occupied, min_separation):
			return i
	return NONE


static func _is_free(
	point: Vector3, player_pos: Vector3, min_player_distance: float,
	occupied: Array[Vector3], min_separation: float
) -> bool:
	if point.distance_to(player_pos) < min_player_distance:
		return false
	for other in occupied:
		if point.distance_to(other) < min_separation:
			return false
	return true
