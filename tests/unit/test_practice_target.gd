extends GutTest
## Practice target: static, takes any number of hits, reacts visibly to each and settles again.

const TARGET := preload("res://scenes/practice_target.tscn")
const PROJECTILE := preload("res://scenes/projectile.tscn")

var target: StaticBody3D


func before_each() -> void:
	target = TARGET.instantiate()
	add_child_autofree(target)


func _core_material(of: Node) -> StandardMaterial3D:
	return (of.get_node("Visual/Core") as MeshInstance3D).get_active_material(0) as StandardMaterial3D


func test_ready_runs_clean_as_a_static_world_body() -> void:
	assert_true(target is StaticBody3D)
	assert_eq(target.collision_layer, 1, "world layer: blocks shots, the crosshair ray, the camera arm and the player")
	assert_eq(target.collision_mask, 0, "static: it scans for nothing")
	assert_true(target.has_method("apply_damage"))
	var shapes := target.find_children("*", "CollisionShape3D", true, false)
	assert_eq(shapes.size(), 1)
	assert_not_null((shapes[0] as CollisionShape3D).shape)
	assert_push_warning_count(0)


func test_counts_every_hit_and_is_never_destroyed() -> void:
	for i in 50:
		target.apply_damage(10.0)
	assert_eq(target.get("hits"), 50)
	assert_almost_eq(float(target.get("damage_taken")), 500.0, 0.001)
	await wait_process_frames(2)
	assert_true(is_instance_valid(target) and not target.is_queued_for_deletion(), "still standing")
	assert_true(target.visible)


func test_a_hit_flashes_and_swells_it_then_it_settles() -> void:
	var visual: Node3D = target.get_node("Visual")
	var material := _core_material(target)
	assert_almost_eq(visual.scale, Vector3.ONE, Vector3.ONE * 0.0001, "at rest")
	assert_eq(material.emission_energy_multiplier, 0.0, "not glowing at rest")
	target.apply_damage(10.0)
	assert_gt(visual.scale.x, 1.05, "swells on the hit")
	assert_gt(material.emission_energy_multiplier, 0.5, "flashes on the hit")
	await wait_seconds(0.6)
	assert_almost_eq(visual.scale, Vector3.ONE, Vector3.ONE * 0.0001, "settles back")
	assert_eq(material.emission_energy_multiplier, 0.0, "stops glowing")


func test_the_swell_is_visual_only() -> void:
	var shape := (target.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D)
	var before := shape.global_transform
	target.apply_damage(10.0)
	assert_eq(shape.global_transform, before, "the collision shape does not grow")


func test_each_target_reacts_alone() -> void:
	var other: StaticBody3D = TARGET.instantiate()
	add_child_autofree(other)
	target.apply_damage(10.0)
	assert_ne(_core_material(target), _core_material(other), "each target owns its material")
	assert_eq(_core_material(other).emission_energy_multiplier, 0.0, "the other target stays dark")


func test_a_shot_damages_it() -> void:
	target.position = Vector3(0, 0, -6)
	await wait_physics_frames(2)
	var shot: Node3D = PROJECTILE.instantiate()
	shot.setup(Vector3.ZERO, Vector3.FORWARD, 40.0, 10.0, RID())
	add_child_autoqfree(shot)
	await wait_physics_frames(20)
	assert_eq(target.get("hits"), 1)
	assert_false(is_instance_valid(shot), "the shot stopped on it")
