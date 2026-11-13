class_name EnemyTargeting
extends RefCounted
## Chooses what an enemy attacks.

## Returned by pick() when the player is the target; any other result is an index into tissue_positions.
const PLAYER := -1


## tissue_positions holds the positions of LIVING units only (parallel to TissueField.living_indices()).
static func pick(
	enemy_pos: Vector3, player_pos: Vector3, aggro_radius: float, tissue_positions: Array[Vector3]
) -> int:
	if enemy_pos.distance_squared_to(player_pos) <= aggro_radius * aggro_radius:
		return PLAYER
	var best := PLAYER
	var best_dist := INF
	for i in tissue_positions.size():
		var d := enemy_pos.distance_squared_to(tissue_positions[i])
		if d < best_dist:
			best_dist = d
			best = i
	return best
