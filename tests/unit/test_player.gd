extends GutTest
## Player node wiring: input -> wish direction -> SwimMotion velocity, camera rig, and crosshair-aimed fire.
## The player's own physics callback is disabled and ticked by hand so each step is exact.

const PLAYER := preload("res://scenes/player.tscn")
const MOVE_ACTIONS: Array[StringName] = [
	&"swim_forward", &"swim_back", &"swim_left", &"swim_right", &"swim_up", &"swim_down", &"fire", &"dash"]
const EPS := 0.0001

var player: Player
var tick := 1.0 / 60.0


func before_each() -> void:
	tick = 1.0 / Engine.physics_ticks_per_second
	player = PLAYER.instantiate()
	add_child_autofree(player)
	player.set_physics_process(false)


func after_each() -> void:
	for action in MOVE_ACTIONS:
		Input.action_release(action)
	# Shots are spawned into the player's parent (this test); clear them so counts stay per-test.
	for child in get_children():
		if child.has_method("setup"):
			child.free()


func _ticks(n: int) -> void:
	for i in n:
		player._physics_process(tick)


func test_ready_runs_clean_with_a_current_camera() -> void:
	var camera: Camera3D = player.get_node("CameraPivot/SpringArm3D/Camera3D")
	assert_true(camera.current)
	assert_push_warning_count(0)


func test_crosshair_sits_at_screen_centre() -> void:
	var crosshair: Control = player.get_node("Hud/Crosshair")
	assert_eq(crosshair.anchor_left, 0.5)
	assert_eq(crosshair.anchor_right, 0.5)
	assert_eq(crosshair.anchor_top, 0.5)
	assert_eq(crosshair.anchor_bottom, 0.5)
	assert_eq(crosshair.mouse_filter, Control.MOUSE_FILTER_IGNORE)


func test_camera_is_over_the_right_shoulder_at_any_view() -> void:
	var camera: Camera3D = player.get_node("CameraPivot/SpringArm3D/Camera3D")
	for look in [Vector2(0.0, 0.0), Vector2(1.2, 0.0), Vector2(-2.5, 0.4), Vector2(3.0, -0.6)]:
		player.set_look(look.x, look.y)
		await wait_physics_frames(3)
		var local := camera.global_transform.affine_inverse() * player.global_position
		assert_lt(local.x, -0.3, "body is left of the view axis at yaw %s pitch %s" % [look.x, look.y])
		assert_lt(local.z, -1.5, "body is in front of the camera (camera behind) at yaw %s pitch %s" % [look.x, look.y])
		var from_body := camera.global_position - player.global_position
		var right := Basis.from_euler(Vector3(look.y, look.x, 0.0)).x
		assert_gt(from_body.dot(right), 0.3, "camera sits on the character's right at yaw %s pitch %s" % [look.x, look.y])


func test_body_projects_left_of_the_crosshair() -> void:
	await wait_physics_frames(3)
	var camera: Camera3D = player.get_node("CameraPivot/SpringArm3D/Camera3D")
	var width := camera.get_viewport().get_visible_rect().size.x
	var centre := width * 0.5
	player._update_aim()
	assert_lt(camera.unproject_position(player.global_position).x, centre - width * 0.1, "body left of the screen centre")
	var crosshair: Control = player.get_node("Hud/Crosshair")
	assert_eq(crosshair.anchor_left, 0.5, "crosshair stays centred")
	assert_almost_eq(camera.unproject_position(player.aim_point).x, centre, 1.0, "shots converge under the crosshair")


func test_shoulder_offset_shrinks_against_a_wall_on_the_right() -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 10.0, 10.0)
	shape.shape = box
	wall.add_child(shape)
	add_child_autofree(wall)
	wall.global_position = Vector3(0.6, 0.0, 0.0)  # face at x 0.5, inside the full 0.55 shoulder reach
	var arm: SpringArm3D = player.get_node("CameraPivot/SpringArm3D")
	var camera: Camera3D = player.get_node("CameraPivot/SpringArm3D/Camera3D")
	await wait_physics_frames(2)
	player.update_shoulder()
	assert_lt(arm.position.x, 0.3, "arm origin pulled back from the wall")
	assert_lt(arm.global_position.x, 0.5, "arm origin stays on the open side of the wall face")
	await wait_physics_frames(2)
	assert_lt(camera.global_position.x, 0.5, "camera cannot end up inside or beyond the wall")


func test_spring_arm_collides_with_world_but_not_the_player() -> void:
	var arm: SpringArm3D = player.get_node("CameraPivot/SpringArm3D")
	assert_true(arm.collision_mask & 1 != 0, "arm collides with the world layer")
	assert_eq(arm.collision_mask & player.collision_layer, 0, "arm ignores the player's own layer")


func test_no_gravity_without_input() -> void:
	var start := player.global_position
	_ticks(60)
	assert_almost_eq(player.global_position, start, Vector3.ONE * EPS)
	assert_eq(player.velocity, Vector3.ZERO)


func test_forward_swims_along_the_view() -> void:
	Input.action_press(&"swim_forward")
	_ticks(1)
	assert_almost_eq(player.wish_dir, Vector3(0, 0, -1), Vector3.ONE * EPS)
	var expected := SwimMotion.new().step(Vector3.ZERO, Vector3(0, 0, -1), tick)
	assert_almost_eq(player.velocity, expected, Vector3.ONE * EPS)


func test_forward_includes_pitch() -> void:
	player.set_look(0.0, 0.5)
	Input.action_press(&"swim_forward")
	_ticks(10)
	assert_gt(player.velocity.y, 0.0, "looking up, forward climbs")
	assert_lt(player.velocity.z, 0.0)


func test_back_reverses_forward() -> void:
	Input.action_press(&"swim_back")
	_ticks(1)
	assert_almost_eq(player.wish_dir, Vector3(0, 0, 1), Vector3.ONE * EPS)


func test_strafe_left_and_right() -> void:
	Input.action_press(&"swim_right")
	_ticks(1)
	assert_almost_eq(player.wish_dir, Vector3(1, 0, 0), Vector3.ONE * EPS)
	Input.action_release(&"swim_right")
	Input.action_press(&"swim_left")
	_ticks(1)
	assert_almost_eq(player.wish_dir, Vector3(-1, 0, 0), Vector3.ONE * EPS)


func test_up_and_down_are_world_vertical_whatever_the_view() -> void:
	player.set_look(1.0, -0.8)
	Input.action_press(&"swim_up")
	_ticks(1)
	assert_almost_eq(player.wish_dir, Vector3.UP, Vector3.ONE * EPS)
	Input.action_release(&"swim_up")
	Input.action_press(&"swim_down")
	_ticks(1)
	assert_almost_eq(player.wish_dir, Vector3.DOWN, Vector3.ONE * EPS)


func test_sustained_input_caps_at_max_speed() -> void:
	Input.action_press(&"swim_forward")
	_ticks(120)
	assert_almost_eq(player.velocity.length(), player.swim.max_speed, 0.001)


func test_release_brakes_to_a_stop() -> void:
	Input.action_press(&"swim_forward")
	_ticks(60)
	Input.action_release(&"swim_forward")
	_ticks(1)
	assert_eq(player.wish_dir, Vector3.ZERO)
	assert_lt(player.velocity.length(), player.swim.max_speed)
	_ticks(600)
	assert_lt(player.velocity.length(), 0.001)


func test_uses_logic_defaults_untuned() -> void:
	var swim := SwimMotion.new()
	var weapon := Weapon.new()
	assert_eq(player.swim.max_speed, swim.max_speed)
	assert_eq(player.swim.acceleration, swim.acceleration)
	assert_eq(player.swim.braking, swim.braking)
	assert_eq(player.weapon.fire_rate, weapon.fire_rate)
	assert_eq(player.weapon.damage, weapon.damage)
	assert_eq(player.weapon.projectile_speed, weapon.projectile_speed)


func test_set_look_rotates_the_camera_pivot() -> void:
	player.set_look(0.3, -0.2)
	var pivot: Node3D = player.get_node("CameraPivot")
	assert_almost_eq(pivot.rotation, Vector3(-0.2, 0.3, 0.0), Vector3.ONE * EPS)
	assert_eq(player.yaw, 0.3)
	assert_eq(player.pitch, -0.2)


func test_holding_fire_is_gated_by_the_weapon() -> void:
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	assert_signal_emit_count(player, "fired", 1, "first press fires at once")
	# A fresh Weapon ticked in lockstep says how many shots the gate allows over the same span.
	var reference := Weapon.new()
	var allowed := 0
	for i in 61:
		reference.tick(tick)
		if reference.try_fire():
			allowed += 1
	_ticks(60)
	assert_signal_emit_count(player, "fired", allowed)
	assert_between(allowed, 2, 7, "a held trigger fires repeatedly but no faster than fire_rate")


func test_shot_spawns_a_projectile_carrying_weapon_damage() -> void:
	Input.action_press(&"fire")
	_ticks(1)
	var shots := get_children().filter(func(n: Node) -> bool: return n.has_method("setup") and "damage" in n)
	assert_eq(shots.size(), 1)
	assert_eq(shots[0].damage, player.weapon.damage)
	assert_eq(shots[0].speed, player.weapon.projectile_speed)


func test_shot_aims_at_the_point_under_the_crosshair() -> void:
	# Wall straight ahead. The camera sits above the cell, so the crosshair point on the wall is
	# higher than the cell: a shot aimed there climbs slightly instead of flying along -Z.
	# It leaves from the muzzle (right of and ahead of the cell) toward that point.
	_wall_ahead()
	await wait_physics_frames(3)
	var camera: Camera3D = player.get_node("CameraPivot/SpringArm3D/Camera3D")
	var crosshair_point := Vector3(camera.global_position.x, camera.global_position.y, -20.0)
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	var params: Array = get_signal_parameters(player, "fired")
	var origin: Vector3 = params[0]
	var direction: Vector3 = params[1]
	assert_almost_eq(direction, (crosshair_point - origin).normalized(), Vector3.ONE * 0.001)
	assert_gt(direction.y, 0.01, "not along the body's facing")


func _wall_ahead() -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 40, 1)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 0, -20.5)
	add_child_autofree(wall)


func test_body_is_a_humanoid_stand_in_about_1_8_m_tall() -> void:
	var body: Node3D = player.get_node("Body")
	assert_true(body is Node3D and not body is MeshInstance3D, "Body is a plain pivot holding the figure")
	var capsule := (player.get_node("CollisionShape3D") as CollisionShape3D).shape as CapsuleShape3D
	assert_not_null(capsule)
	assert_almost_eq(capsule.radius, 0.4, 0.001)
	assert_almost_eq(capsule.height, 1.8, 0.001)
	var head: MeshInstance3D = player.get_node("Body/Head")
	var top := head.position.y + head.get_aabb().size.y / 2.0
	assert_almost_eq(top, 0.9, 0.01, "head top is half the capsule height above the origin")
	assert_not_null(player.get_node_or_null("Body/Torso"))
	assert_not_null(player.get_node_or_null("Body/LegLeft"))
	assert_not_null(player.get_node_or_null("Body/LegRight"))
	assert_not_null(player.get_node_or_null("Body/ArmLeft"))
	assert_not_null(player.get_node_or_null("Body/Core"))
	assert_not_null(player.get_node_or_null("Body/WeaponArm/Weapon"))


func test_visor_is_in_front_of_the_body_along_the_view_forward() -> void:
	var visor: Node3D = player.get_node("Body/Visor")
	for yaw in [0.0, 0.8, -2.2]:
		player.set_look(yaw, 0.0)
		var forward := SwimControls.wish_direction(yaw, 0.0, 1.0, 0.0, 0.0)
		var offset := visor.global_position - player.global_position
		assert_gt(offset.dot(forward), 0.15, "visor leads the body centre at yaw %s" % yaw)
		assert_almost_eq(offset.dot(forward.cross(Vector3.UP)), 0.0, 0.01, "and sits on the centreline")


func test_weapon_arm_points_at_the_wall_point_under_the_crosshair() -> void:
	_wall_ahead()
	await wait_physics_frames(3)
	var camera: Camera3D = player.get_node("CameraPivot/SpringArm3D/Camera3D")
	var crosshair_point := Vector3(camera.global_position.x, camera.global_position.y, -20.0)
	_ticks(1)
	assert_almost_eq(player.aim_point, crosshair_point, Vector3.ONE * 0.01)
	var arm: Node3D = player.get_node("Body/WeaponArm")
	var forward := -arm.global_basis.z
	var wanted := (crosshair_point - arm.global_position).normalized()
	assert_lt(forward.angle_to(wanted), deg_to_rad(1.0))


func test_weapon_arm_follows_the_aim_when_looking_up_and_around() -> void:
	_wall_ahead()
	await wait_physics_frames(3)
	player.set_look(0.0, 1.2)
	_ticks(1)
	var arm: Node3D = player.get_node("Body/WeaponArm")
	var wanted := SwimControls.arm_direction(arm.global_position, player.aim_point, -player.get_node("CameraPivot/SpringArm3D/Camera3D").global_basis.z)
	assert_lt((-arm.global_basis.z).angle_to(wanted), deg_to_rad(1.0))


func test_weapon_arm_points_along_the_view_when_the_aim_point_is_too_close() -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 40, 1)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 0, -1.0)  # camera is ~4 m behind: the hit sits ~0.5 m from the shoulder
	add_child_autofree(wall)
	await wait_physics_frames(3)
	_ticks(1)
	var arm: Node3D = player.get_node("Body/WeaponArm")
	assert_lt((arm.global_position - player.aim_point).length(), SwimControls.MIN_ARM_AIM_DISTANCE)
	assert_lt((-arm.global_basis.z).angle_to(Vector3(0, 0, -1)), deg_to_rad(1.0))


func test_muzzle_is_the_shot_origin_and_sits_at_the_weapon_tip() -> void:
	_wall_ahead()
	await wait_physics_frames(3)
	var muzzle: Marker3D = player.get_node("Body/WeaponArm/Muzzle")
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	var params: Array = get_signal_parameters(player, "fired")
	assert_almost_eq(params[0], muzzle.global_position, Vector3.ONE * 0.001)
	assert_gt((muzzle.global_position - player.global_position).length(), 0.6, "tip is well out from the body")
	var shots := get_children().filter(func(n: Node) -> bool: return n.has_method("setup") and "damage" in n)
	assert_almost_eq(shots[0].global_position, muzzle.global_position, Vector3.ONE * 0.001)


func test_dash_while_swimming_bursts_along_the_wish_direction() -> void:
	Input.action_press(&"swim_right")
	_ticks(30)
	watch_signals(player)
	var before := player.global_position
	Input.action_press(&"dash")
	_ticks(1)
	assert_signal_emit_count(player, "dashed", 1)
	var params: Array = get_signal_parameters(player, "dashed")
	assert_almost_eq(params[1], Vector3(1, 0, 0), Vector3.ONE * EPS)
	assert_almost_eq(params[0], before, Vector3.ONE * EPS, "origin is where the dash started")
	assert_almost_eq(player.velocity, Vector3(player.dash.speed, 0, 0), Vector3.ONE * EPS)


func test_dash_from_rest_goes_along_the_full_view_forward() -> void:
	player.set_look(0.7, 0.4)
	watch_signals(player)
	Input.action_press(&"dash")
	_ticks(1)
	var expected := SwimControls.wish_direction(0.7, 0.4, 1.0, 0.0, 0.0)
	assert_gt(expected.y, 0.1, "the view looks up")
	assert_almost_eq(get_signal_parameters(player, "dashed")[1], expected, Vector3.ONE * EPS)
	assert_almost_eq(player.velocity, expected * player.dash.speed, Vector3.ONE * EPS)


func test_dash_covers_speed_times_duration_then_returns_to_swimming() -> void:
	Input.action_press(&"swim_right")
	_ticks(30)
	Input.action_press(&"dash")
	# Hand-ticked move_and_slide uses the process delta, so integrate the velocity per tick instead.
	var travelled := 0.0
	for i in 9:
		_ticks(1)
		travelled += player.velocity.x * tick
	# 9 dash ticks at 24 m/s * 1/60 s = 3.6 m (the swim before it adds nothing: the dash overrides it).
	assert_almost_eq(travelled, 3.6, 0.001)
	_ticks(1)
	assert_almost_eq(player.velocity.length(), player.swim.max_speed, 0.001, "exit speed clamps back to max_speed")


func test_holding_dash_does_not_restart_it_and_a_press_in_cooldown_is_ignored() -> void:
	watch_signals(player)
	Input.action_press(&"dash")
	_ticks(60)
	assert_signal_emit_count(player, "dashed", 1, "a held key dashes once")
	Input.action_release(&"dash")
	_ticks(1)
	Input.action_press(&"dash")
	_ticks(1)
	assert_signal_emit_count(player, "dashed", 1, "press during cooldown does nothing")
	assert_lt(player.velocity.length(), player.dash.speed - 1.0)
	Input.action_release(&"dash")
	_ticks(60)
	Input.action_press(&"dash")
	_ticks(1)
	assert_signal_emit_count(player, "dashed", 2, "the next press after the cooldown dashes again")


func test_uses_dash_defaults_untuned() -> void:
	var dash := Dash.new()
	assert_eq(player.dash.speed, dash.speed)
	assert_eq(player.dash.duration, dash.duration)
	assert_eq(player.dash.cooldown, dash.cooldown)


func test_shot_with_nothing_under_the_crosshair_flies_along_the_view() -> void:
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	var direction: Vector3 = get_signal_parameters(player, "fired")[1]
	assert_almost_eq(direction, Vector3(0, 0, -1), Vector3.ONE * 0.01)
