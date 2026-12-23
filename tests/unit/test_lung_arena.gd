extends GutTest
## The alveolar-sac greybox: enclosed, about 60 m across, a clear spawn, lit, with reference motes.

const ARENA := preload("res://scenes/lung_arena.tscn")
const PLAYER := preload("res://scenes/player.tscn")
const BACTERIUM := preload("res://scenes/bacterium.tscn")
const PROJECTILE := preload("res://scenes/projectile.tscn")
const WORLD_LAYER := 1  ## the drawn mesh, for bodies
const RAY_SHELL := 1 << 3  ## the convex pieces, for rays
const RAY_LAYERS := WORLD_LAYER | RAY_SHELL  ## the crosshair and shots check every layer
const MAX_WALL_DISTANCE := 45.0  ## no ray from spawn may travel further: the sac is closed
const PROBE_LENGTH := 200.0
const RAY_COUNT := 256

var arena: Node3D


func before_each() -> void:
	arena = ARENA.instantiate()
	add_child_autofree(arena)
	# The arena builds its collision deferred; give the physics space a few ticks to see it.
	await wait_physics_frames(4)


func _spawn() -> Vector3:
	return (arena.get_node("PlayerSpawn") as Marker3D).global_position


func _ray_distance(from: Vector3, direction: Vector3) -> float:
	var space := arena.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, from + direction * PROBE_LENGTH, RAY_LAYERS)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return INF
	return from.distance_to(hit.position)


## Evenly spread (Fibonacci sphere) directions.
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
	# The spawn view (yaw 0) and other axis-aligned aims lie in the world x=0 / z=0 planes. A sphere's
	# meridian seams lie in such planes too: a shot running along one must not vanish into the wall.
	var camera := _spawn() + Vector3(0, 0.8, 4.5)
	for deg in range(-80, 81, 5):
		var p := deg_to_rad(deg)
		for dir in [Vector3(0, sin(p), -cos(p)), Vector3(0, sin(p), cos(p)), Vector3(cos(p), sin(p), 0), Vector3(-cos(p), sin(p), 0)]:
			assert_lt(_ray_distance(camera, dir), MAX_WALL_DISTANCE, "axis-plane ray %s hits" % dir)


func test_no_ray_slips_through_a_seam_of_the_drawn_surface() -> void:
	# Rays aimed at every triangle corner and edge, from open spots in the chamber. One that slips
	# through crosses the rock and stops at the block's outside, if at all.
	var seams := {}
	var faces := _drawn().get_faces()
	for i in faces.size():
		var next := faces[i - 2 if i % 3 == 2 else i + 1]
		for point: Vector3 in [faces[i], (faces[i] + next) / 2.0, faces[i].lerp(next, 0.31)]:
			if not _is_outside(point):
				seams[point.snappedf(0.001)] = point
	assert_gt(seams.size(), 10000, "the seams of the chamber, pockets and cover")
	var space := arena.get_world_3d().direct_space_state
	for from: Vector3 in [_spawn(), Vector3(7.387, 8.436, -8.217), Vector3(3.381, 6.885, -5.776)]:
		var leaks: Array[Vector3] = []
		for point: Vector3 in seams.values():
			var to := from + from.direction_to(point) * PROBE_LENGTH
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, RAY_SHELL))
			if hit.is_empty() or _is_outside(hit.position):
				leaks.append(point)
		assert_eq(leaks.size(), 0, "rays from %s slip through at %s" % [from, leaks.slice(0, 3)])


func test_the_crosshair_stops_at_a_seam_that_leaks() -> void:
	var player: Player = PLAYER.instantiate()
	add_child_autofree(player)
	player.set_physics_process(false)
	player.set_process(false)
	var rig: CameraRig = player.get_node("CameraPivot")
	(rig.get_node("Camera3D") as Camera3D).position = Vector3.ZERO
	for corner in _leaking_corners(CameraRig.AIM_DISTANCE):
		rig.global_transform = Transform3D(Basis.looking_at(corner - _spawn()), _spawn())
		assert_almost_eq(_spawn().distance_to(rig.crosshair_point()), _spawn().distance_to(corner), 0.05,
			"toward %s" % corner)


func test_a_shot_stops_at_a_seam_that_leaks() -> void:
	var step := 45.0  # m flown in one tick: through the wall and into the rock behind it
	for corner in _leaking_corners(step):
		var shot: Node3D = PROJECTILE.instantiate()
		add_child_autofree(shot)
		shot.setup(_spawn(), _toward(corner), step * 60.0, 1.0, RID())
		shot._physics_process(1.0 / 60.0)
		assert_true(shot.is_queued_for_deletion(), "toward %s" % corner)


func test_leaning_on_a_pillar_a_shot_past_its_edge_lands() -> void:
	# Two spots against pillar A and turns that put the muzzle inside it, the crosshair just past its edge.
	var player: Player = PLAYER.instantiate()
	add_child_autofree(player)
	player.set_physics_process(false)
	player.set_process(false)
	var bacterium: Bacterium = BACTERIUM.instantiate()
	add_child_autofree(bacterium)
	bacterium.set_physics_process(false)
	for lean: Array in [[Vector3(8.794873, -0.305437, -4.978475), 55.0], [Vector3(7.800144, -0.249193, -5.350722), 25.0]]:
		for turn: float in [0.0, 2.5, 5.0]:
			player.set_look(deg_to_rad(lean[1] + turn), 0.0)
			player.place(lean[0])
			var rig: CameraRig = player.get_node("CameraPivot")
			bacterium.position = rig.view_origin() + rig.view_forward() * 8.0
			bacterium.health.current = bacterium.health.max_health
			await wait_physics_frames(2)
			player.place(lean[0])  # the arm comes round to it
			assert_almost_eq(player.aim_point.distance_to(bacterium.position), 0.5, 0.01, "the crosshair is on it")
			player._fire()
			await wait_physics_frames(8)
			assert_lt(bacterium.health.current, bacterium.health.max_health, "from %s, turned %s" % lean)


## Rounded the way a camera's basis rounds it: a seam only leaks along the exact line.
func _toward(corner: Vector3) -> Vector3:
	return -Basis.looking_at(corner - _spawn()).z


## Five corners of the drawn mesh that a ray of this length from the spawn slips through.
func _leaking_corners(length: float) -> Array[Vector3]:
	var space := arena.get_world_3d().direct_space_state
	var leaking: Array[Vector3] = []
	for corner in _drawn().get_faces():
		var to := _spawn() + _toward(corner) * length
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(_spawn(), to, WORLD_LAYER))
		if not corner in leaking and not _is_outside(corner) and (hit.is_empty() or _is_outside(hit.position)):
			leaking.append(corner)
			if leaking.size() == 5:
				break
	assert_eq(leaking.size(), 5, "corners that leak")
	return leaking


func test_the_solid_wall_is_where_the_drawn_wall_is() -> void:
	var drawn := _drawn().generate_triangle_mesh()
	for dir in _directions():
		var seen := drawn.intersect_ray(_spawn(), dir)
		assert_almost_eq(_ray_distance(_spawn(), dir), _spawn().distance_to(seen.position), 0.03, "toward %s" % dir)


func test_every_triangle_of_the_wall_has_a_solid_piece() -> void:
	var shell: StaticBody3D = arena.get_node("Shell")
	assert_eq(shell.get_shape_owners().size(), _drawn().get_faces().size() / 3)


func test_the_ray_shell_does_not_reach_into_open_water() -> void:
	# At a pocket's thin lip a piece can come out on the far side, where it would stop shots in mid-water.
	var drawn := _drawn().generate_triangle_mesh()
	var faces := _drawn().get_faces()
	var space := arena.get_world_3d().direct_space_state
	var clear := PhysicsShapeQueryParameters3D.new()
	clear.shape = SphereShape3D.new()
	(clear.shape as SphereShape3D).radius = 0.07
	clear.collision_mask = WORLD_LAYER
	var inside := PhysicsPointQueryParameters3D.new()
	inside.collision_mask = RAY_SHELL
	var checked := 0
	var stopped: Array[Vector3] = []
	for i in range(0, faces.size(), 3):
		var centre := (faces[i] + faces[i + 1] + faces[i + 2]) / 3.0
		var open_side := (faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i]).normalized()
		for start: Vector3 in [centre, faces[i].lerp(centre, 0.1), faces[i + 1].lerp(centre, 0.1), faces[i + 2].lerp(centre, 0.1)]:
			var point := start + open_side * 0.1
			clear.transform.origin = point
			if _is_outside(start) or not drawn.intersect_segment(start + open_side * 0.001, point).is_empty() \
					or not space.intersect_shape(clear, 1).is_empty():
				continue
			checked += 1
			inside.position = point
			if not space.intersect_point(inside, 1).is_empty():
				stopped.append(point)
	assert_gt(checked, 15000, "open spots 10 cm in front of the walls")
	assert_eq(stopped.size(), 0, "spots inside a piece: %s" % [stopped.slice(0, 3)])


# --- swimming along the walls ---

func test_swimmers_and_the_camera_do_not_check_the_ray_shell() -> void:
	assert_eq((arena.get_node("Shell") as StaticBody3D).collision_layer, RAY_SHELL)
	assert_eq(CameraRig.WALL_MASK, WORLD_LAYER, "nor do the camera's sweeps, or the view flickers along ceilings")
	for scene: PackedScene in [PLAYER, BACTERIUM]:
		var body: CharacterBody3D = autofree(scene.instantiate())
		assert_eq(body.collision_mask, WORLD_LAYER, "%s slides on the drawn mesh" % body.name)


func test_a_swimmer_pressed_along_a_wall_can_always_leave_it() -> void:
	# Start and swim direction of ten slides that jammed for good against the convex pieces: along
	# pillar C, a blob and pocket rims.
	var slides: Array[Array] = [
		[Vector3(7.21707, 26.62558, 7.55553), Vector3(-0.538653, 0.264983, 0.799773)],
		[Vector3(5.89469, -17.58632, 15.54103), Vector3(-0.322388, 0.858854, -0.398040)],
		[Vector3(-4.34703, -8.21226, 16.73381), Vector3(0.880933, -0.376722, -0.286422)],
		[Vector3(13.45267, -24.76002, -11.57602), Vector3(-0.838223, 0.029684, -0.544519)],
		[Vector3(0.49267, -27.85888, -6.15828), Vector3(0.665539, -0.084200, -0.741598)],
		[Vector3(20.23095, 9.58402, 17.64848), Vector3(0.388323, 0.915200, -0.107772)],
		[Vector3(0.83261, -27.57161, -7.42739), Vector3(0.896813, -0.436652, -0.071144)],
		[Vector3(22.83325, 1.87469, 16.93197), Vector3(0.891339, -0.174547, -0.418388)],
		[Vector3(12.14178, 25.66981, -2.85149), Vector3(-0.313426, 0.438351, 0.842385)],
		[Vector3(-4.28780, -9.07149, 18.51016), Vector3(0.832644, 0.209160, -0.512792)],
	]
	var directions := SphereSpread.directions(48, Basis.IDENTITY)
	var players: Array[Player] = []
	for slide in slides:
		var player: Player = PLAYER.instantiate()
		player.position = slide[0]
		add_child_autofree(player)
		player.set_physics_process(false)
		players.append(player)
	for t in 180:
		await get_tree().physics_frame
		for i in players.size():
			players[i].velocity = players[i].swim.step(players[i].velocity, slides[i][1], 1.0 / 60.0)
			players[i].move_and_slide()
	for player in players:
		var at := player.global_position
		var furthest := 0.0
		for direction in directions:
			player.global_position = at
			for i in 20:
				player.velocity = direction * player.swim.max_speed
				player.move_and_slide()
			furthest = maxf(furthest, player.global_position.distance_to(at))
		assert_gt(furthest, 1.0, "stuck at %s" % at)


func _drawn() -> ArrayMesh:
	return (arena.get_node("Sac") as CSGCombiner3D).bake_static_mesh()


## On or beyond the outer faces of the 100 m block the chamber is cut from.
func _is_outside(point: Vector3) -> bool:
	return point.abs()[point.abs().max_axis_index()] > 49.0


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
