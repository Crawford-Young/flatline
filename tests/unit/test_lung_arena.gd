extends GutTest
## The alveolar-sac greybox: enclosed, about 60 m across, a clear spawn, lit, with reference motes.

const ARENA := preload("res://scenes/lung_arena.tscn")
const WORLD_LAYER := 1
const MAX_WALL_DISTANCE := 45.0  ## no ray from spawn may travel further: the sac is closed
const PROBE_LENGTH := 200.0
const RAY_COUNT := 256

var arena: Node3D


func before_each() -> void:
	arena = ARENA.instantiate()
	add_child_autofree(arena)
	# CSG builds its collision deferred; give the physics space a few ticks to see it.
	await wait_physics_frames(4)


func _spawn() -> Vector3:
	return (arena.get_node("PlayerSpawn") as Marker3D).global_position


func _ray_distance(from: Vector3, direction: Vector3) -> float:
	var space := arena.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, from + direction * PROBE_LENGTH, WORLD_LAYER)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return INF
	return from.distance_to(hit.position)


## Evenly spread (Fibonacci sphere) directions. Deliberately NOT the 26 axis/diagonal lattice:
## those land exactly on the CSG sphere's ring/segment vertices, where a ray can slip between
## triangles without any hole being there.
func _directions() -> Array[Vector3]:
	var dirs: Array[Vector3] = []
	var golden_angle := PI * (3.0 - sqrt(5.0))
	for i in RAY_COUNT:
		var y := 1.0 - 2.0 * (i + 0.5) / RAY_COUNT
		var r := sqrt(1.0 - y * y)
		dirs.append(Vector3(cos(golden_angle * i) * r, y, sin(golden_angle * i) * r))
	return dirs


func test_ready_runs_clean() -> void:
	assert_not_null(arena.get_node_or_null("PlayerSpawn"))
	assert_push_warning_count(0)


func test_every_ray_from_spawn_hits_a_wall() -> void:
	var directions := _directions()
	assert_eq(directions.size(), RAY_COUNT)
	for dir in directions:
		var d := _ray_distance(_spawn(), dir)
		assert_lt(d, MAX_WALL_DISTANCE, "sac is closed toward %s (hit at %.1f m)" % [dir, d])


func test_rays_in_world_axis_planes_hit_the_wall() -> void:
	# The spawn view (yaw 0) and other axis-aligned aims lie in the world x=0 / z=0 planes. A CSG
	# sphere's meridian seams lie in such planes unless the chamber is rotated off-axis, and a ray
	# running along a seam slips between triangles: shots would vanish into the wall.
	var camera := _spawn() + Vector3(0, 0.8, 4.5)
	for deg in range(-80, 81, 5):
		var p := deg_to_rad(deg)
		for dir in [Vector3(0, sin(p), -cos(p)), Vector3(0, sin(p), cos(p)), Vector3(cos(p), sin(p), 0), Vector3(-cos(p), sin(p), 0)]:
			assert_lt(_ray_distance(camera, dir), MAX_WALL_DISTANCE, "axis-plane ray %s hits" % dir)


func test_chamber_is_about_sixty_metres_across() -> void:
	var across := _ray_distance(_spawn(), Vector3.RIGHT) + _ray_distance(_spawn(), Vector3.LEFT)
	assert_between(across, 50.0, 70.0)
	var tall := _ray_distance(_spawn(), Vector3.UP) + _ray_distance(_spawn(), Vector3.DOWN)
	assert_between(tall, 50.0, 70.0)


func test_spawn_is_clear_of_geometry() -> void:
	var sphere := SphereShape3D.new()
	sphere.radius = 1.5
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, _spawn())
	query.collision_mask = WORLD_LAYER
	assert_eq(arena.get_world_3d().direct_space_state.intersect_shape(query).size(), 0)


func test_has_cover_inside_the_chamber() -> void:
	# Pillars and blobs: rays from spawn that stop well short of the 30 m wall.
	var blocked := 0
	for i in 72:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 72.0)
		if _ray_distance(_spawn(), dir) < 20.0:
			blocked += 1
	assert_gt(blocked, 0, "some horizontal sight lines hit cover")


func test_motes_fill_the_chamber() -> void:
	var motes: MultiMeshInstance3D = arena.get_node("Motes")
	assert_gt(motes.multimesh.instance_count, 100)
	for i in motes.multimesh.instance_count:
		assert_lt(motes.multimesh.get_instance_transform(i).origin.length(), 30.0)


func test_is_lit() -> void:
	assert_not_null(arena.get_node_or_null("WorldEnvironment"))
	assert_gt(arena.find_children("*", "OmniLight3D").size(), 0)
