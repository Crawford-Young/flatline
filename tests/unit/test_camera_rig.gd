extends GutTest
## CameraRig: look, follow, wall sweeps, motion feel, kick and the crosshair ray. The player's own
## processing is off; each frame is one hand-made advance().

const PLAYER := preload("res://scenes/player.tscn")
const BACTERIUM := preload("res://scenes/bacterium.tscn")
const ARENA := preload("res://scenes/lung_arena.tscn")
const EPS := 0.0001
const HEAD := Vector3(0, 0.8, 0)  ## where the pivot rests on the body
const FRAME := 1.0 / 144.0
const NEAR_CORNER := 0.22  ## m from the lens to a near-plane corner at the dash FOV, 16:9

var player: Player
var rig: CameraRig
var camera: Camera3D
var _drawn: TriangleMesh  ## the arena's visible surface; see _build_arena
var _drawn_corners: PackedVector3Array  ## three per triangle of it


func before_each() -> void:
	player = PLAYER.instantiate()
	add_child_autofree(player)
	player.set_physics_process(false)
	player.set_process(false)
	rig = player.get_node("CameraPivot")
	camera = rig.get_node("Camera3D")


func _frames(n: int, body := Vector3.ZERO, velocity := Vector3.ZERO) -> void:
	for i in n:
		rig.advance(body, velocity, FRAME)


## Moves the body n frames at a steady velocity from the origin; returns where it ends.
func _swim(velocity: Vector3, n: int, delta := FRAME) -> Vector3:
	var body := Vector3.ZERO
	for i in n:
		body += velocity * delta
		rig.advance(body, velocity, delta)
	return body


func _wall(size: Vector3, at: Vector3, turn := 0.0) -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	wall.position = at
	wall.rotation.y = turn
	add_child_autofree(wall)


func _still_bacterium(at: Vector3) -> void:
	var b: Bacterium = BACTERIUM.instantiate()
	b.position = at
	add_child_autofree(b)
	b.set_physics_process(false)


# --- look and rest pose ---

func test_rests_over_the_right_shoulder_at_any_look() -> void:
	for look: Vector2 in [Vector2.ZERO, Vector2(1.2, 0.0), Vector2(-2.5, 0.4), Vector2(3.0, -0.6)]:
		rig.set_look(look.x, look.y)
		_frames(1)
		var view := Basis.from_euler(Vector3(look.y, look.x, 0.0))
		assert_almost_eq(rig.view_origin(), HEAD + view * Vector3(0.55, 0.0, 2.6), Vector3.ONE * EPS, "look %s" % look)
		assert_almost_eq(rig.view_forward(), -view.z, Vector3.ONE * EPS)
		assert_almost_eq(camera.global_position, rig.view_origin(), Vector3.ONE * EPS, "the camera is the view")


func test_a_look_shows_whole_in_the_next_frame() -> void:
	_swim(Vector3(0, 0, -6), 40)
	var trailed := rig.global_position
	rig.set_look(0.9, -0.3)
	rig.advance(Vector3(0, 0, -6) * 40 * FRAME, Vector3.ZERO, 0.0)
	assert_almost_eq(rig.global_rotation, Vector3(-0.3, 0.9, 0.0), Vector3.ONE * EPS, "no lag on yaw or pitch")
	assert_almost_eq(rig.global_position, trailed, Vector3.ONE * EPS, "turning does not move the pivot")


func test_it_is_placed_by_hand_so_the_engine_must_not_smooth_it_again() -> void:
	assert_true(rig.top_level)
	assert_false(rig.is_physics_interpolated())
	assert_false(camera.is_physics_interpolated())
	assert_true(camera.current)


# --- follow ---

func test_pivot_trails_the_body_then_settles_back() -> void:
	_frames(1)
	assert_almost_eq(rig.global_position, HEAD, Vector3.ONE * EPS, "at rest the pivot is on the head")
	var body := _swim(Vector3(0, 0, -6), 200)
	var lag := rig.global_position - body - HEAD
	var keep := exp(-FRAME / CameraFollow.TIME_CONSTANT)
	assert_almost_eq(lag, Vector3(0, 0, 6 * FRAME * keep / (1.0 - keep)), Vector3.ONE * 0.001, "the steady trail")
	_frames(300, body)
	assert_almost_eq(rig.global_position, body + HEAD, Vector3.ONE * 0.001, "catches up once the body stops")


func test_a_dash_is_held_at_the_longest_trail() -> void:
	_frames(1)
	var body := _swim(Vector3(18, 0, 0), 40)
	assert_almost_eq(rig.global_position - body - HEAD, Vector3(-CameraFollow.MAX_TRAIL, 0, 0), Vector3.ONE * EPS)


func test_snap_puts_the_pivot_on_the_body_without_a_trail() -> void:
	_frames(1)
	rig.snap(Vector3(40, 0, 0))
	_frames(1, Vector3(40, 0, 0))
	assert_almost_eq(rig.global_position, Vector3(40, 0, 0) + HEAD, Vector3.ONE * EPS)


# --- walls ---

func test_a_wall_on_the_right_pulls_the_shoulder_in() -> void:
	_wall(Vector3(0.2, 10, 10), Vector3(0.6, 0, 0))  # face at x 0.5
	await wait_physics_frames(2)
	_frames(1)
	assert_between(rig.view_origin().x, 0.15, 0.5 - NEAR_CORNER, "as far right as the ball fits")
	assert_almost_eq(rig.view_origin().z, 2.6, EPS, "the arm along the wall keeps its length")


func test_the_arm_runs_along_the_wall_that_stopped_the_shoulder_though_it_leans_in_a_little() -> void:
	_wall(Vector3(0.2, 10, 10), Vector3(0.6, 0, 0), -0.003)  # 8 mm nearer at the camera than at the shoulder
	await wait_physics_frames(2)
	_frames(1)
	assert_lt(rig.view_origin().x, 0.3, "the shoulder is stopped")
	assert_almost_eq(rig.view_origin().z, 2.6, EPS)


func test_a_wall_behind_shortens_the_arm() -> void:
	_wall(Vector3(10, 10, 0.2), Vector3(0, 0, 1.6))  # face at z 1.5
	await wait_physics_frames(2)
	_frames(1)
	assert_almost_eq(rig.view_origin().x, 0.55, EPS)
	assert_between(rig.view_origin().z, 1.2, 1.5 - NEAR_CORNER)


func test_a_wall_behind_stops_the_trail_and_the_follow_resumes_from_there() -> void:
	_wall(Vector3(10, 10, 0.2), Vector3(0, 0, 0.7))  # face at z 0.6, inside the 0.7 m trail
	await wait_physics_frames(2)
	rig.follow.snap(HEAD + Vector3(0, 0, 1.5))
	_frames(1)
	assert_between(rig.global_position.z, 0.2, 0.6 - NEAR_CORNER)
	assert_almost_eq(rig.follow.position, rig.global_position, Vector3.ONE * EPS)
	assert_lt(rig.view_origin().z, 0.6 - NEAR_CORNER, "the arm cannot carry the camera through")


func test_a_ceiling_on_the_head_keeps_the_camera_under_it_and_the_trail_alive() -> void:
	# The capsule's top touches it: the pivot's ball does not fit at head height.
	_wall(Vector3(40, 0.2, 40), Vector3(0, 1.001, 0))  # face at y 0.901
	await wait_physics_frames(2)
	_frames(1)
	assert_lt(rig.global_position.y, 0.901 - NEAR_CORNER)
	rig.set_look(0.0, -0.6)  # looking down lifts the camera into the ceiling
	var body := _swim(Vector3(0, 0, -6), 100)
	assert_lt(rig.view_origin().y, 0.901 - NEAR_CORNER)
	assert_gt(rig.global_position.z - body.z, 0.4, "swimming along it still trails")


func test_a_corner_that_stops_every_leg_keeps_the_camera_inside() -> void:
	# Walls touching the capsule on the right, behind and above, thin like the arena's walls.
	_wall(Vector3(0.05, 20, 20), Vector3(0.426, 0, 0))
	_wall(Vector3(20, 20, 0.05), Vector3(0, 0, 0.426))
	_wall(Vector3(20, 0.05, 20), Vector3(0, 0.926, 0))
	await wait_physics_frames(2)
	for yaw in range(-180, 180, 15):
		for pitch in range(-85, 86, 17):
			rig.set_look(deg_to_rad(yaw), deg_to_rad(pitch))
			rig.follow.snap(HEAD + Vector3(0.4, 0.4, 0.4))
			_frames(1)
			var eye := rig.view_origin()
			assert_lt(maxf(eye.x, eye.z), 0.401 - NEAR_CORNER, "yaw %d pitch %d" % [yaw, pitch])
			assert_lt(eye.y, 0.901 - NEAR_CORNER, "yaw %d pitch %d" % [yaw, pitch])


func test_the_camera_stays_in_open_water_against_every_kind_of_arena_wall() -> void:
	await _build_arena()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var space := player.get_world_3d().direct_space_state
	var capsule := PhysicsShapeQueryParameters3D.new()
	capsule.shape = (player.get_node("CollisionShape3D") as CollisionShape3D).shape
	capsule.collision_mask = 1
	var pressed := 0
	var bad: Array[String] = []
	while pressed < 400:
		var at := _random_direction(rng) * rng.randf_range(0.0, 30.0)
		capsule.transform.origin = at
		if not _in_open_water(at) or not space.intersect_shape(capsule, 1).is_empty():
			continue
		capsule.motion = _random_direction(rng) * 60.0
		var body := at + capsule.motion * space.cast_motion(capsule)[0]
		if not _in_open_water(body):
			continue  # this cast slipped out through a seam of the drawn mesh
		pressed += 1
		rig.set_look(rng.randf_range(-PI, PI), rng.randf_range(-1.48, 1.48))
		rig.follow.snap(body + HEAD + _random_direction(rng) * rng.randf_range(0.0, 0.7))
		rig.advance(body, Vector3.ZERO, 0.0)
		if not _camera_is_clear():
			bad.append("body %s eye %s" % [body, rig.view_origin()])
	assert_eq(bad.size(), 0, "of %d poses: %s" % [pressed, bad.slice(0, 3)])


## Random poses almost never find these: here one long cast grazes a wall, misses it and ends in rock.
func test_the_camera_stays_in_open_water_where_a_long_cast_misses_the_wall() -> void:
	await _build_arena()
	for pose: Array in [
			[Vector3(8.427361, -12.17932, -6.786869), 2.32543683, 1.09650707],
			[Vector3(7.850192, -15.18597, -7.549076), 1.06962395, -1.23657906],
			[Vector3(7.094109, 26.60513, -2.127685), 0.89933944, -1.18024659]]:
		var bad := 0
		for turn in range(-20, 21):
			rig.set_look(pose[1] + turn * Player.MOUSE_SENSITIVITY, pose[2])
			rig.snap(pose[0])
			rig.advance(pose[0], Vector3.ZERO, 0.0)
			bad += int(not _camera_is_clear())
		assert_eq(bad, 0, "looks of 41 with the camera in the wall, body at %s" % pose[0])


func test_the_open_water_check_can_tell_rock_from_water() -> void:
	await _build_arena()
	assert_true(_in_open_water(Vector3.ZERO), "the middle of the chamber")
	for direction: Vector3 in [Vector3.UP, Vector3(0.6, 0.0, 0.8), Vector3(-0.48, -0.6, 0.64)]:
		var hit := _drawn.intersect_ray(Vector3.ZERO, direction)
		for depth: float in [0.05, 1.0]:
			assert_true(_in_open_water(hit.position - direction * depth), "%s, %s m before the wall" % [direction, depth])
			assert_false(_in_open_water(hit.position + direction * depth), "%s, %s m into the wall" % [direction, depth])


func _build_arena() -> void:
	var arena: Node3D = ARENA.instantiate()
	add_child_autofree(arena)
	await wait_physics_frames(4)
	var mesh := (arena.get_node("Sac") as CSGCombiner3D).bake_static_mesh()
	_drawn = mesh.generate_triangle_mesh()
	_drawn_corners = mesh.get_faces()


func _random_direction(rng: RandomNumberGenerator) -> Vector3:
	return Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()


func _camera_is_clear() -> bool:
	var ball := PhysicsShapeQueryParameters3D.new()
	ball.shape = SphereShape3D.new()
	(ball.shape as SphereShape3D).radius = NEAR_CORNER
	ball.collision_mask = CameraRig.WALL_MASK
	ball.transform.origin = rig.view_origin()
	return _in_open_water(rig.view_origin()) and player.get_world_3d().direct_space_state.intersect_shape(ball, 1).is_empty()


## The drawn surface faces open water, so the nearest one seen from there faces the viewer. The hit's own
## normal always does: read the triangle's.
func _in_open_water(at: Vector3) -> bool:
	var ray := Vector3(0.36, 0.48, 0.8)
	var hit := _drawn.intersect_ray(at, ray)
	if hit.is_empty():
		return false
	var i: int = hit.face_index * 3
	return Plane(_drawn_corners[i], _drawn_corners[i + 1], _drawn_corners[i + 2]).normal.dot(ray) < 0.0


func test_enemies_do_not_move_the_camera() -> void:
	_still_bacterium(Vector3(0.55, 0.8, 1.5))  # on the arm
	_still_bacterium(Vector3(0.6, 0.8, 0.0))  # at the shoulder
	await wait_physics_frames(3)
	_frames(1)
	assert_almost_eq(rig.view_origin(), HEAD + Vector3(0.55, 0, 2.6), Vector3.ONE * EPS)


# --- motion feel and kick: the picture only, never the view the aim reads ---

func test_fov_widens_with_speed_without_popping() -> void:
	_frames(1)
	assert_almost_eq(camera.fov, 75.0, EPS)
	_swim(Vector3(0, 0, -7), 400)
	assert_almost_eq(camera.fov, 79.0, 0.01)
	_swim(Vector3(0, 0, -18), 2)
	assert_lt(camera.fov, 80.0, "eased: two frames into a dash is far from 87")
	_swim(Vector3(0, 0, -18), 400)
	assert_almost_eq(camera.fov, 87.0, 0.01)


func test_a_strafe_rolls_the_picture_about_the_lens() -> void:
	_swim(Vector3(7, 0, 0), 300)
	assert_gt(camera.global_basis.y.x, 0.0, "the top tips into a rightward swim")
	assert_almost_eq(camera.global_basis.y.angle_to(Vector3.UP), deg_to_rad(2.0), 0.0005)
	assert_almost_eq(-camera.global_basis.z, rig.view_forward(), Vector3.ONE * EPS)
	assert_almost_eq(rig.global_basis.y, Vector3.UP, Vector3.ONE * EPS, "the view stays level")
	_swim(Vector3(-7, 0, 0), 300)
	assert_lt(camera.global_basis.y.x, 0.0, "and the other way for a leftward swim")


func test_a_kick_tilts_the_picture_up_and_leaves_the_view_alone() -> void:
	rig.set_look(0.4, 0.2)
	_frames(1)
	var origin := rig.view_origin()
	var forward := rig.view_forward()
	rig.kick()
	rig.advance(Vector3.ZERO, Vector3.ZERO, 0.0)
	assert_almost_eq((-camera.global_basis.z).angle_to(forward), deg_to_rad(1.8), EPS)
	assert_gt((-camera.global_basis.z).dot(rig.global_basis.y), 0.0, "upward")
	for i in 20:
		rig.kick()
	rig.advance(Vector3.ZERO, Vector3.ZERO, 0.0)
	assert_almost_eq((-camera.global_basis.z).angle_to(forward), deg_to_rad(6.0), EPS, "capped")
	assert_almost_eq(rig.view_origin(), origin, Vector3.ONE * EPS)
	assert_almost_eq(rig.view_forward(), forward, Vector3.ONE * EPS)
	assert_eq(Vector2(rig.yaw, rig.pitch), Vector2(0.4, 0.2))
	_frames(roundi(1.0 / FRAME))
	assert_almost_eq(-camera.global_basis.z, forward, Vector3.ONE * EPS, "back on the aim within a second")


# --- crosshair ---

func test_the_crosshair_lands_on_an_enemy_but_never_on_the_player() -> void:
	await wait_physics_frames(2)
	rig.follow.snap(HEAD + Vector3(-0.55, 0, 0))  # trailing left puts the player's own capsule on the ray
	rig.advance(Vector3.ZERO, Vector3.ZERO, 0.0)
	assert_almost_eq(rig.crosshair_point(), rig.view_origin() + rig.view_forward() * CameraRig.AIM_DISTANCE,
		Vector3.ONE * 0.001, "nothing there: the far point")
	_still_bacterium(rig.view_origin() + rig.view_forward() * 10.0)
	await wait_physics_frames(2)
	assert_almost_eq(rig.crosshair_point().distance_to(rig.view_origin()), 9.5, 0.05, "on its near surface")
