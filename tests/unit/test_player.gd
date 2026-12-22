extends GutTest
## Player node wiring: input -> wish direction -> SwimMotion velocity, camera rig, and crosshair-aimed fire.
## The player's own physics callback is disabled and ticked by hand so each step is exact.

const ENEMY_LAYER := 1 << 2  ## physics layer 3, "enemy"
const PLAYER := preload("res://scenes/player.tscn")
const MOVE_ACTIONS: Array[StringName] = [
	&"swim_forward", &"swim_back", &"swim_left", &"swim_right", &"swim_up", &"swim_down", &"fire", &"dash", &"reload"]
const EPS := 0.0001
const DUMMY := preload("res://tests/unit/support/damage_dummy.gd")
const BACTERIUM := preload("res://scenes/bacterium.tscn")
const MOUNT := "CameraPivot/SpringArm3D/CameraMount"
const CAMERA := "CameraPivot/SpringArm3D/CameraMount/Camera3D"
const FLASH := "Body/WeaponArm/Muzzle/MuzzleFlash"
const MARKER := "Hud/HitMarker"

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
	var camera: Camera3D = player.get_node(CAMERA)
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
	var camera: Camera3D = player.get_node(CAMERA)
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
	var camera: Camera3D = player.get_node(CAMERA)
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
	var camera: Camera3D = player.get_node(CAMERA)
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
	assert_eq(player.swim.overspeed_drag, swim.overspeed_drag)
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
	var mount: Node3D = player.get_node(MOUNT)  # the unkicked view: the aim reads it
	var crosshair_point := Vector3(mount.global_position.x, mount.global_position.y, -20.0)
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	var params: Array = get_signal_parameters(player, "fired")
	var origin: Vector3 = params[0]
	var direction: Vector3 = params[1]
	assert_almost_eq(direction, (crosshair_point - origin).normalized(), Vector3.ONE * 0.001)
	assert_gt(direction.y, 0.01, "not along the body's facing")


func test_a_bacterium_in_biting_contact_is_hit_when_the_crosshair_is_on_it() -> void:
	# At its hold distance a bacterium sits nearer than the muzzle tip, so a shot leaving the muzzle would
	# start behind it. Both points of the crosshair ray at that distance from the cell are tried.
	for look: Vector2 in [Vector2.ZERO, Vector2(2.0, 0.6), Vector2(-1.0, -0.6), Vector2(3.0, 1.2), Vector2(0.5, -1.2)]:
		for side: float in [-1.0, 1.0]:
			player.set_look(look.x, look.y)
			await wait_physics_frames(2)
			_ticks(1)
			var mount: Node3D = player.get_node(MOUNT)
			var from := mount.global_position
			var forward := -mount.global_basis.z
			var nearest := from + forward * (player.global_position - from).dot(forward)
			var gap := nearest.distance_to(player.global_position)
			assert_lt(gap, Bacterium.HOLD_DISTANCE, "the crosshair ray passes within biting contact")
			var target: Bacterium = BACTERIUM.instantiate()
			target.position = nearest + forward * side * sqrt(Bacterium.HOLD_DISTANCE ** 2 - gap ** 2)
			add_child(target)
			target.set_physics_process(false)
			await wait_physics_frames(2)
			Input.action_press(&"fire")
			_ticks(1)
			Input.action_release(&"fire")
			await wait_physics_frames(4)
			assert_eq(target.health.current, Bacterium.MAX_HEALTH - player.weapon.damage, "look %s, side %d" % [look, side])
			target.free()
			_ticks(30)  # the fire interval


func _wall_ahead(script: Script = null) -> StaticBody3D:
	var wall := StaticBody3D.new()
	if script:
		wall.set_script(script)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 40, 1)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 0, -20.5)
	add_child_autofree(wall)
	return wall


func _shots() -> Array:
	return get_children().filter(func(n: Node) -> bool: return n.has_method("setup") and "damage" in n)


func test_camera_rides_an_unkicked_mount_at_the_arm_end() -> void:
	var mount: Node3D = player.get_node_or_null(MOUNT)
	assert_not_null(mount, "the aim reference sits between the spring arm and the camera")
	if mount == null:
		return
	var camera: Camera3D = player.get_node(CAMERA)
	assert_eq(camera.get_parent(), mount)
	await wait_physics_frames(3)
	assert_almost_eq(camera.global_position, mount.global_position, Vector3.ONE * EPS, "same origin: the view did not move")
	assert_almost_eq(camera.global_basis.z, mount.global_basis.z, Vector3.ONE * EPS, "at rest the camera looks where the mount does")


func test_firing_kicks_the_view_up_without_moving_the_camera_or_the_look() -> void:
	player.set_look(0.4, 0.2)
	await wait_physics_frames(3)
	var mount: Node3D = player.get_node(MOUNT)
	var camera: Camera3D = player.get_node(CAMERA)
	var pivot: Node3D = player.get_node("CameraPivot")
	var pivot_rotation := pivot.rotation
	Input.action_press(&"fire")
	_ticks(1)
	var forward := -camera.global_basis.z
	var rest_forward := -mount.global_basis.z
	assert_gt(player.camera_kick.angle, 0.0, "the shot kicked")
	assert_almost_eq(forward.angle_to(rest_forward), player.camera_kick.angle, EPS, "the camera shows the kick")
	assert_gt(forward.dot(mount.global_basis.y), 0.0, "upward")
	assert_almost_eq(camera.global_position, mount.global_position, Vector3.ONE * EPS, "a pure rotation about the lens")
	assert_eq(player.yaw, 0.4, "yaw untouched by the kick")
	assert_eq(player.pitch, 0.2, "pitch untouched by the kick")
	assert_almost_eq(pivot.rotation, pivot_rotation, Vector3.ONE * EPS)


func test_kick_at_its_peak_leaves_aim_point_and_fire_direction_unkicked() -> void:
	_wall_ahead()
	player.set_look(0.3, 0.1)
	await wait_physics_frames(3)
	var arm: Node3D = player.get_node("Body/WeaponArm")
	var mount: Node3D = player.get_node(MOUNT)
	var camera: Camera3D = player.get_node(CAMERA)
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)  # first shot: the view was at rest when it was aimed
	var rest_aim := player.aim_point
	var rest_direction: Vector3 = get_signal_parameters(player, "fired", 0)[1]
	var rest_arm_forward := -arm.global_basis.z
	for i in 20:
		player.camera_kick.kick()
	player._process(0.0)  # show the peak on the camera without decaying it
	var peak := player.camera_kick.max_angle
	assert_gt(peak, 0.0)
	assert_almost_eq((-camera.global_basis.z).angle_to(-mount.global_basis.z), peak, EPS, "the camera is at the peak kick")
	player.weapon = Weapon.new()  # ready to fire again at once
	_ticks(1)
	assert_signal_emit_count(player, "fired", 2)
	assert_almost_eq(player.camera_kick.angle, peak, EPS, "still at the peak when the second shot was aimed")
	assert_almost_eq(player.aim_point, rest_aim, Vector3.ONE * EPS, "aim point ignores the kick")
	assert_almost_eq(get_signal_parameters(player, "fired", 1)[1], rest_direction, Vector3.ONE * EPS, "fire direction ignores the kick")
	assert_almost_eq(-arm.global_basis.z, rest_arm_forward, Vector3.ONE * EPS, "weapon arm ignores the kick")
	assert_eq(player.yaw, 0.3)
	assert_eq(player.pitch, 0.1)


func test_kick_recovers_to_rest() -> void:
	Input.action_press(&"fire")
	_ticks(1)
	Input.action_release(&"fire")
	assert_gt(player.camera_kick.angle, 0.0)
	await wait_seconds(1.0)
	var mount: Node3D = player.get_node(MOUNT)
	var camera: Camera3D = player.get_node(CAMERA)
	assert_eq(player.camera_kick.angle, 0.0, "back to rest")
	assert_almost_eq(camera.global_basis.z, mount.global_basis.z, Vector3.ONE * EPS, "the camera looks along the aim again")


func test_each_shot_flashes_the_muzzle_then_it_goes_out() -> void:
	var flash: Node3D = player.get_node_or_null(FLASH)
	assert_not_null(flash, "a muzzle flash at the weapon tip")
	if flash == null:
		return
	assert_false(flash.visible, "dark before the first shot")
	Input.action_press(&"fire")
	_ticks(1)
	Input.action_release(&"fire")
	assert_true(flash.visible, "lit on the shot")
	var muzzle: Marker3D = player.get_node("Body/WeaponArm/Muzzle")
	assert_lt(flash.global_position.distance_to(muzzle.global_position), 0.3, "at the muzzle")
	var lights := flash.find_children("*", "OmniLight3D", true, false)
	assert_eq(lights.size(), 1, "one short-range light")
	assert_gt((lights[0] as OmniLight3D).light_energy, 0.0)
	assert_false((lights[0] as OmniLight3D).shadow_enabled, "cheap: no shadow")
	var meshes := flash.find_children("*", "MeshInstance3D", true, false)
	assert_gt(meshes.size(), 0)
	for mesh: MeshInstance3D in meshes:
		var material := mesh.get_active_material(0) as BaseMaterial3D
		assert_eq(material.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED, "%s is unshaded" % mesh.name)
		assert_eq(mesh.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	await wait_seconds(0.5)
	assert_false(flash.visible, "short-lived")


func test_hit_marker_is_centred_hidden_and_ignores_the_mouse() -> void:
	var marker: Control = player.get_node_or_null(MARKER)
	assert_not_null(marker, "a hit marker on the HUD")
	if marker == null:
		return
	assert_false(marker.visible)
	assert_eq(marker.anchor_left, 0.5)
	assert_eq(marker.anchor_right, 0.5)
	assert_eq(marker.anchor_top, 0.5)
	assert_eq(marker.anchor_bottom, 0.5)
	assert_eq(marker.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_gt(marker.get_index(), player.get_node("Hud/Crosshair").get_index(), "drawn over the crosshair")


func test_hit_marker_shows_briefly_when_a_shot_damages_something() -> void:
	var dummy := _wall_ahead(DUMMY)
	await wait_physics_frames(3)
	var marker: Control = player.get_node_or_null(MARKER)
	assert_not_null(marker)
	if marker == null:
		return
	Input.action_press(&"fire")
	_ticks(1)
	Input.action_release(&"fire")
	assert_false(marker.visible, "the shot is still in flight")
	await wait_until(func() -> bool: return marker.visible, 3.0)
	assert_true(marker.visible, "a damaging hit shows the marker")
	assert_eq(dummy.received.size(), 1)
	await wait_seconds(1.0)
	assert_false(marker.visible, "and it clears again")


func test_hit_marker_stays_hidden_when_a_shot_hits_a_plain_wall() -> void:
	_wall_ahead()
	await wait_physics_frames(3)
	Input.action_press(&"fire")
	_ticks(1)
	Input.action_release(&"fire")
	var shots := _shots()  # captured as an Array: a lambda capturing the freed shot itself errors
	assert_eq(shots.size(), 1)
	await wait_until(func() -> bool: return not is_instance_valid(shots[0]), 3.0)
	assert_false(is_instance_valid(shots[0]), "the shot ended on the wall")
	var marker: Control = player.get_node_or_null(MARKER)
	assert_true(marker != null and not marker.visible, "no marker for a wall")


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
	assert_not_null(player.get_node_or_null("Body/WeaponArm/Kickback/Weapon"))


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
	var mount: Node3D = player.get_node(MOUNT)  # the unkicked view: the aim reads it
	var crosshair_point := Vector3(mount.global_position.x, mount.global_position.y, -20.0)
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
	var wanted := SwimControls.arm_direction(arm.global_position, player.aim_point, -(player.get_node(MOUNT) as Node3D).global_basis.z)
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


func test_dash_covers_about_four_metres_then_carries_its_speed_into_a_glide() -> void:
	Input.action_press(&"swim_right")
	_ticks(30)
	Input.action_press(&"dash")
	# Hand-ticked move_and_slide uses the process delta, so integrate the velocity per tick instead.
	var travelled := 0.0
	for i in 14:
		_ticks(1)
		travelled += player.velocity.x * tick
	# 0.22 s is 14 ticks at 60 Hz (13.2 rounded up): 14 * 18 m/s / 60 = 4.2 m.
	assert_almost_eq(travelled, 4.2, 0.001)
	_ticks(1)
	assert_almost_eq(player.velocity, Vector3(18.0 - 20.0 * tick, 0, 0), Vector3.ONE * 0.001,
		"the dash ends at its own speed and the overspeed drag starts bleeding it, no snap")
	_ticks(33)
	assert_almost_eq(player.velocity.length(), player.swim.max_speed, 0.001, "(18 - 7) / 20 = 0.55 s back to max_speed")


func test_release_after_a_dash_glides_to_a_stop() -> void:
	Input.action_press(&"dash")
	_ticks(14)
	Input.action_release(&"dash")
	_ticks(1)
	assert_gt(player.velocity.length(), player.swim.max_speed, "still carrying the dash")
	_ticks(120)
	assert_lt(player.velocity.length(), 0.001, "0.55 s of drag and 0.58 s of braking later it rests")


func test_holding_dash_does_not_restart_it_and_presses_need_the_gap_and_a_charge() -> void:
	watch_signals(player)
	Input.action_press(&"dash")
	_ticks(60)
	assert_signal_emit_count(player, "dashed", 1, "a held key dashes once")
	_press_dash()
	assert_signal_emit_count(player, "dashed", 2, "second charge")
	_press_dash()
	assert_signal_emit_count(player, "dashed", 2, "a press 2 ticks later is inside the 0.3 s gap")
	_ticks(20)
	_press_dash()
	assert_signal_emit_count(player, "dashed", 3, "third charge")
	assert_eq(player.dash.stamina.charges(), 0)
	_ticks(20)
	_press_dash()
	assert_signal_emit_count(player, "dashed", 3, "no charge, no dash")
	assert_lt(player.velocity.length(), player.dash.speed, "and the refused press adds no burst")
	_ticks(150)
	_press_dash()
	assert_signal_emit_count(player, "dashed", 4, "a charge is back 2.5 s after the first dash")


## Releases then presses the dash key, one tick each.
func _press_dash() -> void:
	Input.action_release(&"dash")
	_ticks(1)
	Input.action_press(&"dash")
	_ticks(1)


func test_uses_dash_defaults_untuned() -> void:
	var dash := Dash.new()
	assert_eq(player.dash.speed, dash.speed)
	assert_eq(player.dash.duration, dash.duration)
	assert_eq(player.dash.min_gap, dash.min_gap)
	assert_eq(player.dash.stamina.max_charges, dash.stamina.max_charges)
	assert_eq(player.dash.stamina.refill_time, dash.stamina.refill_time)


func test_shot_with_nothing_under_the_crosshair_flies_along_the_view() -> void:
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	var direction: Vector3 = get_signal_parameters(player, "fired")[1]
	assert_almost_eq(direction, Vector3(0, 0, -1), Vector3.ONE * 0.01)


func _still_bacterium(at: Vector3) -> Bacterium:
	var b: Bacterium = BACTERIUM.instantiate()
	b.position = at
	add_child_autofree(b)
	b.set_physics_process(false)
	return b


func test_starts_at_full_health() -> void:
	assert_eq(Player.MAX_HEALTH, 100.0)
	assert_eq(player.health.max_health, Player.MAX_HEALTH)
	assert_eq(player.health.current, Player.MAX_HEALTH)


func test_damage_lowers_health_without_dying() -> void:
	watch_signals(player)
	player.apply_damage(30.0)
	assert_eq(player.health.current, 70.0)
	assert_signal_emit_count(player, "died", 0)


func test_the_killing_blow_emits_died_once() -> void:
	watch_signals(player)
	player.apply_damage(60.0)
	player.apply_damage(60.0)
	assert_eq(player.health.current, 0.0)
	assert_signal_emit_count(player, "died", 1)
	player.apply_damage(10.0)
	assert_signal_emit_count(player, "died", 1, "only once")


func test_a_bacterium_in_reach_bites_the_player() -> void:
	var b := _still_bacterium(Vector3(0, 0, -1.0))
	b.set_target(player.global_position, player)
	for i in 1 + roundi(Bacterium.ATTACK_WIND_UP / tick):  # the tick it winds up, then the wind-up
		b._physics_process(tick)
	assert_eq(player.health.current, Player.MAX_HEALTH - Bacterium.ATTACK_DAMAGE)


func test_camera_arm_and_shoulder_ray_ignore_enemies() -> void:
	var arm: SpringArm3D = player.get_node("CameraPivot/SpringArm3D")
	assert_eq(arm.collision_mask & ENEMY_LAYER, 0, "the arm's mask leaves out the enemy layer")
	# One bacterium right on the camera line behind the shoulder, one just right of the pivot.
	_still_bacterium(Vector3(0.55, 0.8, 1.5))
	_still_bacterium(Vector3(0.6, 0.8, 0.0))
	await wait_physics_frames(3)
	player.update_shoulder()
	assert_almost_eq(arm.position.x, 0.55, 0.001, "the shoulder offset is not pulled in by an enemy")
	await wait_physics_frames(2)
	assert_almost_eq(arm.get_hit_length(), arm.spring_length, 0.01, "the arm does not shorten for an enemy")


## Where the pivot would sit with no lag: the scene's head-height point on the player.
func _rest_pivot() -> Vector3:
	return player.global_position + Vector3(0, 0.8, 0)


## Moves the player a fixed step per tick (no input), so the trail does not depend on the frame delta.
func _carry(step: Vector3, n: int) -> void:
	for i in n:
		player.global_position += step
		_ticks(1)


func test_camera_pivot_trails_the_player_then_settles_back() -> void:
	var pivot: Node3D = player.get_node("CameraPivot")
	_ticks(1)
	assert_almost_eq(pivot.global_position, _rest_pivot(), Vector3.ONE * EPS, "at rest the pivot is on the head")
	_carry(Vector3(0, 0, -0.1), 30)  # 6 m/s
	var lag := pivot.global_position - _rest_pivot()
	var k := exp(-tick / CameraFollow.TIME_CONSTANT)
	assert_almost_eq(lag.z, 0.1 * k / (1.0 - k), 0.01, "trails behind at the steady-state follow lag")
	assert_lt(lag.z, CameraFollow.MAX_TRAIL + EPS)
	_ticks(120)
	assert_almost_eq(pivot.global_position, _rest_pivot(), Vector3.ONE * 0.001, "catches up once the player stops")


func test_a_dash_cannot_outrun_the_camera() -> void:
	var pivot: Node3D = player.get_node("CameraPivot")
	_ticks(1)
	_carry(Vector3(0.3, 0, 0), 20)  # 18 m/s
	assert_almost_eq(pivot.global_position.distance_to(_rest_pivot()), CameraFollow.MAX_TRAIL, 0.0001, "held at the cap")
	assert_lt(pivot.global_position.x, _rest_pivot().x, "behind the dash")


func test_mouse_look_is_instant_while_the_pivot_trails() -> void:
	var pivot: Node3D = player.get_node("CameraPivot")
	_ticks(1)
	_carry(Vector3(0, 0, -0.1), 10)
	var trailed := pivot.global_position
	player.set_look(0.9, -0.3)
	assert_almost_eq(pivot.rotation, Vector3(-0.3, 0.9, 0.0), Vector3.ONE * EPS, "no lag on yaw or pitch")
	assert_almost_eq(pivot.global_position, trailed, Vector3.ONE * EPS, "turning does not move the pivot")
	_ticks(1)
	assert_almost_eq(pivot.rotation, Vector3(-0.3, 0.9, 0.0), Vector3.ONE * EPS, "the follow never rotates it")


func test_lagged_pivot_never_starts_inside_a_wall() -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10.0, 10.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	add_child_autofree(wall)
	wall.global_position = Vector3(0, 0, 0.7)  # face at z 0.6, inside the 0.7 m trail behind the head
	await wait_physics_frames(2)
	var pivot: Node3D = player.get_node("CameraPivot")
	player.camera_follow.snap(_rest_pivot() + Vector3(0, 0, 1.5))
	_ticks(1)
	assert_lt(pivot.global_position.z, 0.6 - 0.2, "pulled to the open side of the wall, with clearance")
	assert_gte(pivot.global_position.z, _rest_pivot().z - EPS, "never past the head")
	assert_almost_eq(player.camera_follow.position, pivot.global_position, Vector3.ONE * EPS, "the follow resumes from there")
	var camera: Camera3D = player.get_node(CAMERA)
	await wait_physics_frames(2)
	assert_lt(camera.global_position.z, 0.6, "the arm cannot carry the camera through the wall")


func test_fov_widens_with_speed_without_popping() -> void:
	var camera: Camera3D = player.get_node(CAMERA)
	_ticks(1)
	assert_almost_eq(camera.fov, MotionFeel.REST_FOV, EPS, "75 at rest")
	Input.action_press(&"swim_forward")
	_ticks(180)
	assert_almost_eq(camera.fov, MotionFeel.SWIM_FOV, 0.01, "79 at max swim speed")
	Input.action_press(&"dash")
	_ticks(1)
	assert_lt(camera.fov, MotionFeel.SWIM_FOV + 1.0, "eased: one tick into the dash is far from 87")
	_ticks(12)
	assert_gt(camera.fov, MotionFeel.SWIM_FOV + 2.0, "widening toward the dash fov")
	assert_lt(camera.fov, MotionFeel.DASH_FOV + EPS)
	assert_almost_eq(camera.fov, player.motion_feel.fov, EPS)


func test_strafe_rolls_only_the_rendering_camera_into_the_swim() -> void:
	var camera: Camera3D = player.get_node(CAMERA)
	var mount: Node3D = player.get_node(MOUNT)
	Input.action_press(&"swim_right")
	_ticks(120)
	var right := mount.global_basis.x
	assert_gt(camera.global_basis.y.dot(right), 0.0, "the camera's top tips into a rightward swim")
	assert_almost_eq(camera.global_basis.y.angle_to(mount.global_basis.y), MotionFeel.MAX_ROLL, 0.0005, "2 degrees")
	assert_almost_eq(camera.global_basis.z, mount.global_basis.z, Vector3.ONE * EPS, "a roll about the lens axis")
	assert_almost_eq(mount.global_basis.y, (player.get_node("CameraPivot") as Node3D).global_basis.y,
		Vector3.ONE * EPS, "the mount, and so the aim, stays level")
	Input.action_release(&"swim_right")
	Input.action_press(&"swim_left")
	_ticks(180)
	assert_lt(camera.global_basis.y.dot(right), 0.0, "and the other way for a leftward swim")


func test_body_banks_toward_its_velocity_and_levels_at_rest() -> void:
	var body: Node3D = player.get_node("Body")
	player.set_look(0.6, 0.0)
	var forward := SwimControls.wish_direction(0.6, 0.0, 1.0, 0.0, 0.0)
	var right := SwimControls.wish_direction(0.6, 0.0, 0.0, 1.0, 0.0)
	Input.action_press(&"swim_forward")
	_ticks(120)
	assert_almost_eq(body.global_basis.y.angle_to(Vector3.UP), MotionFeel.MAX_BANK, 0.001, "12 degrees at max speed")
	assert_gt(body.global_basis.y.dot(forward), 0.0, "leans forward into a forward swim")
	assert_almost_eq(body.global_basis.y.dot(right), 0.0, 0.001)
	Input.action_release(&"swim_forward")
	Input.action_press(&"swim_right")
	_ticks(180)
	assert_gt(body.global_basis.y.dot(right), 0.0, "leans right into a rightward swim")
	assert_almost_eq(body.global_basis.y.dot(forward), 0.0, 0.001)
	assert_almost_eq(body.rotation.y, 0.6, EPS, "the bank leaves the facing alone")
	Input.action_release(&"swim_right")
	_ticks(600)
	assert_eq(body.rotation.x, 0.0, "level at rest")
	assert_eq(body.rotation.z, 0.0, "level at rest")


func test_motion_feel_reads_the_movement_tunables() -> void:
	assert_eq(player.motion_feel.max_speed, player.swim.max_speed)
	assert_eq(player.motion_feel.dash_speed, player.dash.speed)


func test_shot_lands_under_the_rendered_crosshair_while_trailing_rolled_and_widened() -> void:
	_wall_ahead()
	player.set_look(0.15, 0.05)
	await wait_physics_frames(3)
	var camera: Camera3D = player.get_node(CAMERA)
	var pivot: Node3D = player.get_node("CameraPivot")
	Input.action_press(&"swim_forward")
	Input.action_press(&"swim_right")
	_ticks(1)
	_carry(Vector3(0.05, 0, -0.05), 15)  # the trail, on top of whatever the hand-ticked swim moves
	assert_gt(pivot.global_position.distance_to(_rest_pivot()), 0.2, "the pivot is trailing")
	assert_gt(player.motion_feel.roll, deg_to_rad(0.5), "the camera is rolled")
	assert_gt(camera.fov, MotionFeel.REST_FOV + 1.0, "the fov is widened")
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	var origin: Vector3 = get_signal_parameters(player, "fired")[0]
	var direction: Vector3 = get_signal_parameters(player, "fired")[1]
	player.camera_kick.angle = 0.0  # the kick is visual only by design: read the picture it tilts
	player._show_kick()
	var centre := camera.get_viewport().get_visible_rect().size * 0.5
	var ray_from := camera.project_ray_origin(centre)
	var ray_dir := camera.project_ray_normal(centre)
	var under_crosshair := ray_from + ray_dir * ((-20.0 - ray_from.z) / ray_dir.z)  # the wall face
	assert_almost_eq(player.aim_point, under_crosshair, Vector3.ONE * 0.001, "aim point is the rendered centre")
	assert_almost_eq(direction, (under_crosshair - origin).normalized(), Vector3.ONE * 0.0001, "the shot goes there")
	var muzzle: Marker3D = player.get_node("Body/WeaponArm/Muzzle")
	assert_almost_eq(origin, muzzle.global_position, Vector3.ONE * EPS, "from the banked muzzle")


func test_crosshair_ray_lands_on_an_enemy() -> void:
	assert_ne(Player.AIM_MASK & ENEMY_LAYER, 0)
	await wait_physics_frames(3)
	var mount: Node3D = player.get_node(MOUNT)
	_still_bacterium(Vector3(mount.global_position.x, mount.global_position.y, -10.0))
	await wait_physics_frames(2)
	_ticks(1)
	assert_almost_eq(player.aim_point.z, -9.5, 0.05, "on the bacterium's near surface, not the far point")


func test_each_shot_spends_a_round_and_the_emptying_shot_reloads_by_itself() -> void:
	player.weapon.magazine_size = 2
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	assert_eq(player.weapon.rounds_left(), 1)
	assert_signal_emit_count(player, "reload_started", 0)
	_ticks(roundi(player.weapon.fire_interval() / tick) + 1)
	assert_signal_emit_count(player, "fired", 2)
	assert_true(player.weapon.is_reloading())
	assert_eq(get_signal_parameters(player, "reload_started"), [false], "automatic")
	_ticks(30)
	assert_signal_emit_count(player, "fired", 2, "no shot while reloading")


func test_the_reload_key_reloads_a_partial_magazine_once_per_press() -> void:
	watch_signals(player)
	Input.action_press(&"reload")
	_ticks(1)
	assert_false(player.weapon.is_reloading(), "a full magazine does not reload")
	Input.action_release(&"reload")
	_ticks(1)
	player.weapon.try_fire()
	Input.action_press(&"reload")
	_ticks(1)
	assert_true(player.weapon.is_reloading())
	assert_eq(get_signal_parameters(player, "reload_started"), [true], "manual")
	_ticks(roundi(player.weapon.reload_time / tick) + 2)
	player.weapon.try_fire()
	_ticks(1)
	assert_signal_emit_count(player, "reload_started", 1, "a held key does not reload again")


func test_a_shot_snaps_the_arm_model_back_without_moving_the_muzzle_or_the_aim() -> void:
	_wall_ahead()
	await wait_physics_frames(3)
	var kickback: Node3D = player.get_node("Body/WeaponArm/Kickback")
	var arm: Node3D = player.get_node("Body/WeaponArm")
	var muzzle: Marker3D = player.get_node("Body/WeaponArm/Muzzle")
	assert_eq(kickback.position, Vector3.ZERO, "at rest")
	_ticks(1)
	var rest_muzzle := muzzle.global_position
	var rest_forward := -arm.global_basis.z
	var rest_aim := player.aim_point
	Input.action_press(&"fire")
	_ticks(1)
	assert_almost_eq(kickback.position.z, ArmKick.KICK_DISTANCE, EPS, "the model slid back along the arm")
	assert_almost_eq(muzzle.global_position, rest_muzzle, Vector3.ONE * EPS, "the shot origin did not move")
	assert_almost_eq(-arm.global_basis.z, rest_forward, Vector3.ONE * EPS, "nor the arm's aim")
	assert_almost_eq(player.aim_point, rest_aim, Vector3.ONE * EPS)
	Input.action_release(&"fire")
	await wait_seconds(1.0)
	assert_eq(kickback.position.z, 0.0, "it settles back")


func test_takes_the_shared_damage_contract_with_a_direction() -> void:
	player.apply_damage(30.0, Vector3.FORWARD)
	assert_eq(player.health.current, Player.MAX_HEALTH - 30.0)


func test_stop_ends_its_motion_and_its_response_to_input() -> void:
	player.set_physics_process(true)
	player.set_process_unhandled_input(true)
	player.velocity = Vector3(3, 0, 0)
	player.stop()
	assert_eq(player.velocity, Vector3.ZERO)
	assert_false(player.is_physics_processing())
	assert_false(player.is_processing_unhandled_input())
