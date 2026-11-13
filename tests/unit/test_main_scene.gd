extends GutTest

const MAIN := preload("res://scenes/main.tscn")

var main: Node3D


func before_each() -> void:
	main = MAIN.instantiate()
	add_child_autofree(main)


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


func test_player_holds_still_inside_the_arena_without_input() -> void:
	var player: Player = main.get_node("Player")
	var start := player.global_position
	await wait_physics_frames(30)
	assert_almost_eq(player.global_position, start, Vector3.ONE * 0.001)
