extends GutTest

const MAIN := preload("res://scenes/main.tscn")

var main: Node3D


func before_each() -> void:
	main = MAIN.instantiate()
	add_child_autofree(main)


func after_each() -> void:
	Input.action_release(&"fire")


func test_main_is_the_project_main_scene() -> void:
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), "res://scenes/main.tscn")


func test_ready_runs_clean_with_arena_and_player() -> void:
	assert_not_null(main.get_node_or_null("LungArena"))
	assert_true(main.get_node_or_null("Player") is Player)
	assert_push_warning_count(0)


func test_player_spawns_at_the_arena_spawn() -> void:
	var spawn: Marker3D = main.get_node("LungArena/PlayerSpawn")
	var player: Player = main.get_node("Player")
	assert_almost_eq(player.global_position, spawn.global_position, Vector3.ONE * 0.0001)


func test_player_capsule_spawns_clear_of_the_arena() -> void:
	var player: Player = main.get_node("Player")
	await wait_physics_frames(2)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = (player.get_node("CollisionShape3D") as CollisionShape3D).shape
	query.transform = player.global_transform
	query.collision_mask = 1
	query.exclude = [player.get_rid()]
	assert_eq(main.get_world_3d().direct_space_state.intersect_shape(query, 8).size(), 0, "no world geometry inside the capsule at spawn")


func _targets() -> Array[Node]:
	return main.find_children("*", "StaticBody3D", true, false).filter(
		func(n: Node) -> bool: return n.has_method("apply_damage"))


func _spawn_camera() -> Camera3D:
	return main.get_node("Player/CameraPivot/SpringArm3D/CameraMount/Camera3D")


func _first_hit(from: Vector3, to: Vector3) -> Dictionary:
	var player: Player = main.get_node("Player")
	var query := PhysicsRayQueryParameters3D.create(from, to, Player.AIM_MASK, [player.get_rid()])
	return main.get_world_3d().direct_space_state.intersect_ray(query)


func test_practice_targets_are_in_the_spawn_view_in_clear_sight() -> void:
	await wait_physics_frames(4)  # CSG collision is built deferred
	var targets := _targets()
	assert_gte(targets.size(), 3, "a few practice targets")
	var camera := _spawn_camera()
	for target: Node3D in targets:
		assert_true(camera.is_position_in_frustum(target.global_position), "%s is on screen at spawn" % target.name)
		var hit := _first_hit(camera.global_position, target.global_position)
		assert_eq(hit.get("collider"), target, "nothing hides %s from the spawn view" % target.name)


func test_practice_targets_spread_over_ranges_and_directions() -> void:
	await wait_physics_frames(2)
	var camera := _spawn_camera()
	var nearest := INF
	var farthest := 0.0
	var left := 0
	var right := 0
	for target: Node3D in _targets():
		var local := camera.global_transform.affine_inverse() * target.global_position
		nearest = minf(nearest, local.length())
		farthest = maxf(farthest, local.length())
		if local.x < -1.0:
			left += 1
		elif local.x > 1.0:
			right += 1
	assert_lt(nearest, 12.0, "one close target")
	assert_gt(farthest, 20.0, "one far target")
	assert_gt(left, 0, "some left of the crosshair")
	assert_gt(right, 0, "some right of the crosshair")


func test_practice_targets_block_shots_and_the_crosshair_ray() -> void:
	for target: CollisionObject3D in _targets():
		assert_ne(target.collision_layer & Player.AIM_MASK, 0, "%s stops the crosshair ray" % target.name)
		assert_eq(target.collision_layer, 1, "%s is static world geometry (layer 1)" % target.name)


func test_shooting_a_target_from_the_spawn_damages_it_and_shows_the_hit_marker() -> void:
	await wait_physics_frames(4)
	var player: Player = main.get_node("Player")
	var targets := _targets()
	assert_gt(targets.size(), 0)
	if targets.is_empty():
		return
	var target: Node3D = targets[0]
	var camera := _spawn_camera()
	# The camera sits off the pivot, so re-aim from where the look put it until it settles.
	for i in 4:
		var dir := (target.global_position - camera.global_position).normalized()
		player.set_look(atan2(-dir.x, -dir.z), asin(dir.y))
		await wait_physics_frames(2)
	assert_lt(player.aim_point.distance_to(target.global_position), 1.0, "the crosshair is on the target")
	var marker: Control = player.get_node("Hud/HitMarker")
	Input.action_press(&"fire")
	await wait_until(func() -> bool: return int(target.get("hits")) > 0, 3.0)
	Input.action_release(&"fire")
	assert_gt(int(target.get("hits")), 0, "the target took the shot")
	assert_true(is_instance_valid(target) and not target.is_queued_for_deletion(), "and is still there")
	assert_true(marker.visible, "the HUD confirmed the hit")


func test_player_holds_still_inside_the_arena_without_input() -> void:
	var player: Player = main.get_node("Player")
	var start := player.global_position
	await wait_physics_frames(30)
	assert_almost_eq(player.global_position, start, Vector3.ONE * 0.001)
