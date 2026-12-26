extends GutTest
## Player node wiring: input -> wish direction -> SwimMotion velocity, the drawn pose, and crosshair-aimed fire.
## Its callbacks are off and run by hand, one physics tick then one frame, so each step is exact.

const PLAYER := preload("res://scenes/player.tscn")
const MOVE_ACTIONS: Array[StringName] = [
	&"swim_forward", &"swim_back", &"swim_left", &"swim_right", &"swim_up", &"swim_down", &"fire", &"dash", &"reload"]
const EPS := 0.0001
const DUMMY := preload("res://tests/unit/support/damage_dummy.gd")
const BACTERIUM := preload("res://scenes/bacterium.tscn")
const CAMERA := "CameraPivot/Camera3D"
const FLASH := "Body/WeaponArm/Muzzle/MuzzleFlash"
const MARKER := "Hud/HitMarker"

var player: Player
var rig: CameraRig
var tick := 1.0 / 60.0


func before_each() -> void:
	tick = 1.0 / Engine.physics_ticks_per_second
	player = PLAYER.instantiate()
	add_child_autofree(player)
	player.set_physics_process(false)
	player.set_process(false)
	# Hand ticks run between engine frames: draw the body where it is, not where the engine last smoothed it.
	player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	rig = player.get_node("CameraPivot")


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
		player._process(tick)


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


func test_body_projects_left_of_the_crosshair() -> void:
	await wait_physics_frames(3)
	var camera: Camera3D = player.get_node(CAMERA)
	var width := camera.get_viewport().get_visible_rect().size.x
	var centre := width * 0.5
	_ticks(1)
	assert_lt(camera.unproject_position(player.global_position).x, centre - width * 0.1, "body left of the screen centre")
	var crosshair: Control = player.get_node("Hud/Crosshair")
	assert_eq(crosshair.anchor_left, 0.5, "crosshair stays centred")
	assert_almost_eq(camera.unproject_position(player.aim_point).x, centre, 1.0, "shots converge under the crosshair")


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
	var crosshair_point := Vector3(rig.view_origin().x, rig.view_origin().y, -20.0)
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
			var from := rig.view_origin()
			var forward := rig.view_forward()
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


func test_the_body_fills_the_capsule_from_soles_to_fin() -> void:
	var capsule := (player.get_node("CollisionShape3D") as CollisionShape3D).shape as CapsuleShape3D
	assert_not_null(capsule)
	assert_almost_eq(capsule.radius, 0.4, 0.001)
	assert_almost_eq(capsule.height, 1.8, 0.001)
	var mesh: MeshInstance3D = player.get_node("Body/Knight/LeukocyteKnight/Skeleton3D/Body")
	var box := mesh.mesh.get_aabb()
	assert_almost_eq(box.end.y, 0.9, 0.01, "the fin's tip is half the capsule height above the origin")
	assert_almost_eq(box.position.y, -0.9, 0.01, "and the soles half below it")
	assert_almost_eq(maxf(box.end.x, -box.position.x), capsule.radius, 0.01, "shoulders as wide as the capsule")


func test_the_body_faces_along_the_view() -> void:
	var skeleton: Skeleton3D = player.get_node("Body/Knight/LeukocyteKnight/Skeleton3D")
	var at := func(bone: String) -> Vector3:
		return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin
	for yaw in [0.0, 0.8, -2.2]:
		player.set_look(yaw, 0.0)
		_ticks(1)
		var forward := SwimControls.wish_direction(yaw, 0.0, 1.0, 0.0, 0.0)
		var from_fin: Vector3 = at.call("head") - at.call("back_fin")
		assert_gt(from_fin.dot(forward), 0.1, "the back fin is behind the head at yaw %s" % yaw)
		var across: Vector3 = at.call("upper_arm.R") - at.call("upper_arm.L")
		assert_almost_eq(across.normalized().dot(forward.cross(Vector3.UP)), 1.0, 0.02, "the blaster arm is on the right")


func test_weapon_arm_points_at_the_wall_point_under_the_crosshair() -> void:
	_wall_ahead()
	await wait_physics_frames(3)
	var crosshair_point := Vector3(rig.view_origin().x, rig.view_origin().y, -20.0)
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
	var wanted := SwimControls.arm_direction(arm.global_position, player.aim_point, rig.view_forward())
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
	_ticks(1)  # the arm comes round to the wall point
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	var params: Array = get_signal_parameters(player, "fired")
	assert_almost_eq(params[0], muzzle.global_position, Vector3.ONE * 0.001)
	assert_gt((muzzle.global_position - player.global_position).length(), 0.6, "tip is well out from the body")
	var shots := get_children().filter(func(n: Node) -> bool: return n.has_method("setup") and "damage" in n)
	assert_almost_eq(shots[0].global_position, muzzle.global_position, Vector3.ONE * 0.001)


func test_a_shot_at_a_wall_in_front_of_the_muzzle_tip_starts_on_the_near_side() -> void:
	var wall := _wall_ahead()
	wall.position.z = -1.0  # its face is 0.5 m ahead: the muzzle, 0.95 m out, is inside it
	await wait_physics_frames(3)
	watch_signals(player)
	Input.action_press(&"fire")
	_ticks(1)
	var params: Array = get_signal_parameters(player, "fired")
	var muzzle: Marker3D = player.get_node("Body/WeaponArm/Muzzle")
	assert_lt(muzzle.global_position.z, -0.5, "the muzzle tip is past the wall's face")
	assert_gt(params[0].z, -0.5)
	assert_lt(params[1].z, 0.0, "and the shot flies into the wall")


func test_a_shot_past_the_wall_the_muzzle_pokes_into_starts_on_the_crosshair_line_and_lands() -> void:
	# A ledge just under the crosshair line. It is two solids, one behind the other, as the arena's walls
	# are: a shot starting inside the first gets out of that one, and stops at the second.
	for layer: int in [1, 1 << 3]:
		var ledge: Array[StaticBody3D] = [
			_box(Vector3(4, 4, 0.6), Vector3(0, -1.4, -0.9), layer), _box(Vector3(4, 4, 6), Vector3(0, -1.4, -4.2), layer)]
		var target := _still_bacterium(Vector3(0.55, 0.8, -12))
		await wait_physics_frames(3)
		_ticks(30)  # the fire interval, and the arm comes round
		var muzzle: Marker3D = player.get_node("Body/WeaponArm/Muzzle")
		assert_between(muzzle.global_position.z, -1.2, -0.6, "the muzzle is inside the first solid")
		var shot := await _shoot()
		var eye := rig.view_origin()
		assert_almost_eq(shot[0], Vector3(eye.x, eye.y, muzzle.global_position.z), Vector3.ONE * 0.001, "level with the muzzle")
		assert_almost_eq(shot[1], rig.view_forward(), Vector3.ONE * 0.001)
		assert_eq(target.health.current, Bacterium.MAX_HEALTH - player.weapon.damage, "layer %d" % layer)
		target.free()
		for solid in ledge:
			solid.free()


func test_a_wall_between_the_body_and_the_shoulder_also_counts() -> void:
	player.collision_mask = 0  # or the capsule, wider than the shoulder, is pushed clear of it
	_box(Vector3(0.02, 4, 4), Vector3(0.2, 0, 0), 1)
	var target := _still_bacterium(Vector3(0, 0.8, -12))
	await wait_physics_frames(3)
	_ticks(1)
	target.position = rig.view_origin() + rig.view_forward() * 14.0
	await wait_physics_frames(2)
	assert_lt(rig.view_origin().x, 0.2, "the view stays on the body's side of the wall")
	assert_gt((player.get_node("Body/WeaponArm") as Node3D).global_position.x, 0.21, "the arm does not")
	var shot := await _shoot()
	assert_almost_eq(shot[0].x, rig.view_origin().x, 0.001)
	assert_eq(target.health.current, Bacterium.MAX_HEALTH - player.weapon.damage)


func test_only_a_wall_moves_the_start_of_a_shot() -> void:
	# A wall the arm reaches round without touching, and a bacterium against the arm.
	player.collision_mask = 0
	_box(Vector3(0.1, 0.1, 0.1), Vector3(0.12, 0.17, -0.35), 1)
	_still_bacterium(Vector3(0.45, 0.1, -0.5))
	await wait_physics_frames(3)
	_ticks(1)
	var muzzle: Marker3D = player.get_node("Body/WeaponArm/Muzzle")
	var space := player.get_world_3d().direct_space_state
	var straight := PhysicsRayQueryParameters3D.create(player.global_position, muzzle.global_position, 1)
	assert_false(space.intersect_ray(straight).is_empty(), "the wall is between the body and the muzzle")
	var arm: Node3D = player.get_node("Body/WeaponArm")
	var along := PhysicsRayQueryParameters3D.create(arm.global_position, muzzle.global_position, 1 << 2)
	assert_false(space.intersect_ray(along).is_empty(), "the bacterium is between the shoulder and the muzzle")
	var shot := await _shoot()
	assert_almost_eq(shot[0], muzzle.global_position, Vector3.ONE * 0.001)


## One shot, flown for long enough to land; returns its origin and direction.
func _shoot() -> Array:
	watch_signals(player)
	Input.action_press(&"fire")
	player._physics_process(tick)
	Input.action_release(&"fire")
	await wait_physics_frames(12)
	return get_signal_parameters(player, "fired")


func _box(size: Vector3, at: Vector3, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	body.position = at
	body.collision_layer = layer
	add_child_autofree(body)
	return body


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


## Moves the player a fixed step per tick (no input), so the trail does not depend on the frame delta.
func _carry(step: Vector3, n: int) -> void:
	for i in n:
		player.global_position += step
		_ticks(1)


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
	var tuned: Player = PLAYER.instantiate()
	tuned.swim.max_speed = 9.0  # not the defaults, which every script shares
	tuned.dash.speed = 25.0
	add_child_autofree(tuned)
	var feel := (tuned.get_node("CameraPivot") as CameraRig).feel
	assert_eq(feel.max_speed, 9.0)
	assert_eq(feel.dash_speed, 25.0)
	assert_eq((tuned.get_node("Body/Knight") as Knight).blend.max_speed, 9.0)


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


# --- the drawn pose and the aim ---

func test_set_look_reads_back_and_turns_the_view_in_the_next_frame() -> void:
	player.set_look(0.3, -0.2)
	assert_eq(player.yaw, 0.3)
	assert_eq(player.pitch, -0.2)
	player._process(0.0)
	assert_almost_eq(rig.view_forward(), SwimControls.wish_direction(0.3, -0.2, 1.0, 0.0, 0.0), Vector3.ONE * EPS)


func test_place_puts_the_whole_picture_at_the_new_spot_at_once() -> void:
	_carry(Vector3(0, 0, -0.1), 10)
	player.place(Vector3(50, 3, 0))
	assert_almost_eq(rig.global_position, Vector3(50, 3.8, 0), Vector3.ONE * EPS, "no trail from the old spot")
	assert_almost_eq((player.get_node("Body") as Node3D).global_position, Vector3(50, 3, 0), Vector3.ONE * EPS)


func test_a_shot_goes_where_the_last_drawn_crosshair_was() -> void:
	_wall_ahead()
	player.set_look(0.15, 0.05)
	await wait_physics_frames(3)
	Input.action_press(&"swim_forward")
	Input.action_press(&"swim_right")
	_ticks(1)
	_carry(Vector3(0.05, 0, -0.05), 15)  # the trail, on top of whatever the hand-ticked swim moves
	var camera: Camera3D = player.get_node(CAMERA)
	assert_gt(rig.global_position.distance_to(player.global_position + Vector3(0, 0.8, 0)), 0.2, "trailing")
	assert_gt(rig.feel.roll, deg_to_rad(0.5), "rolled")
	assert_gt(camera.fov, MotionFeel.REST_FOV + 1.0, "widened")
	var centre := camera.get_viewport().get_visible_rect().size * 0.5
	var ray_from := camera.project_ray_origin(centre)
	var ray_dir := camera.project_ray_normal(centre)
	var under_crosshair := ray_from + ray_dir * ((-20.0 - ray_from.z) / ray_dir.z)  # the wall face
	var drawn_muzzle := (player.get_node("Body/WeaponArm/Muzzle") as Node3D).global_position
	watch_signals(player)
	player.set_look(0.9, 0.4)  # a mouse move not drawn yet
	Input.action_press(&"fire")
	player._physics_process(tick)
	var origin: Vector3 = get_signal_parameters(player, "fired")[0]
	var direction: Vector3 = get_signal_parameters(player, "fired")[1]
	assert_almost_eq(origin, drawn_muzzle, Vector3.ONE * EPS, "from the banked muzzle as drawn")
	assert_almost_eq(player.aim_point, under_crosshair, Vector3.ONE * 0.001, "aim point is the rendered centre")
	assert_almost_eq(direction, (under_crosshair - origin).normalized(), Vector3.ONE * EPS, "the shot goes there")


func test_the_view_kick_never_reaches_the_aim_the_shot_or_the_arm() -> void:
	_wall_ahead()
	player.set_look(0.3, 0.1)
	await wait_physics_frames(3)
	var arm: Node3D = player.get_node("Body/WeaponArm")
	var camera: Camera3D = player.get_node(CAMERA)
	_ticks(1)
	watch_signals(player)
	Input.action_press(&"fire")
	player._physics_process(tick)  # the first shot: aimed with the view at rest
	var rest_aim := player.aim_point
	var rest_arm := -arm.global_basis.z
	player._process(0.0)
	assert_almost_eq((-camera.global_basis.z).angle_to(rig.view_forward()), CameraRig.KICK_ANGLE, EPS, "the shot kicked")
	for i in 20:
		rig.kick()
	player._process(0.0)  # show the peak without decaying it
	assert_almost_eq((-camera.global_basis.z).angle_to(rig.view_forward()), CameraRig.MAX_KICK, EPS, "at the peak")
	player.weapon = Weapon.new()  # ready to fire again at once
	player._physics_process(tick)
	assert_signal_emit_count(player, "fired", 2)
	assert_almost_eq(player.aim_point, rest_aim, Vector3.ONE * EPS)
	assert_almost_eq(get_signal_parameters(player, "fired", 1)[1], get_signal_parameters(player, "fired", 0)[1], Vector3.ONE * EPS)
	assert_almost_eq(-arm.global_basis.z, rest_arm, Vector3.ONE * EPS)
	assert_eq(Vector2(player.yaw, player.pitch), Vector2(0.3, 0.1))


func test_a_shot_snaps_the_flash_back_without_moving_the_muzzle_or_the_aim() -> void:
	_wall_ahead()
	await wait_physics_frames(3)
	var flash: Node3D = player.get_node(FLASH)
	var arm: Node3D = player.get_node("Body/WeaponArm")
	var muzzle: Marker3D = player.get_node("Body/WeaponArm/Muzzle")
	_ticks(1)
	assert_eq(flash.position, Vector3.ZERO, "at rest")
	var rest_muzzle := muzzle.global_position
	var rest_forward := -arm.global_basis.z
	var rest_aim := player.aim_point
	Input.action_press(&"fire")
	player._physics_process(tick)
	Input.action_release(&"fire")
	player._process(0.0)
	assert_almost_eq(flash.position.z, 0.12, EPS, "the flash slid back along the arm")
	assert_almost_eq(muzzle.global_position, rest_muzzle, Vector3.ONE * EPS, "the shot origin did not move")
	assert_almost_eq(-arm.global_basis.z, rest_forward, Vector3.ONE * EPS, "nor the arm's aim")
	assert_almost_eq(player.aim_point, rest_aim, Vector3.ONE * EPS)
	_ticks(60)
	assert_eq(flash.position.z, 0.0, "it settles back")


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


# --- the click that takes the cursor back ---

func _click() -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.action_press(&"fire")
	player._unhandled_input(click)  # headless the cursor always reads free, so every click takes it back


func test_the_click_that_recaptures_the_cursor_fires_only_after_a_new_press() -> void:
	watch_signals(player)
	_click()
	_ticks(30)
	assert_signal_emit_count(player, "fired", 0, "held: still the same click")
	Input.action_release(&"fire")
	_ticks(1)
	Input.action_press(&"fire")
	_ticks(1)
	assert_signal_emit_count(player, "fired", 1, "the next press fires")


## Sends the press or release as the engine does: the action's state first, then the event.
func _send(action: StringName, down: bool) -> void:
	if down:
		Input.action_press(action)
	else:
		Input.action_release(action)
	var event := InputEventAction.new()
	event.action = action
	event.pressed = down
	player._unhandled_input(event)


func _tap(action: StringName) -> void:
	_send(action, true)
	_send(action, false)


func test_the_click_that_brings_the_window_back_fires_only_after_a_new_press() -> void:
	watch_signals(player)
	player.notification(NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_send(&"fire", true)
	_ticks(30)
	assert_signal_emit_count(player, "fired", 0, "held: still the click that came back")
	_send(&"fire", false)
	_send(&"fire", true)
	_ticks(1)
	assert_signal_emit_count(player, "fired", 1, "the next press fires")


func test_the_click_that_brings_the_window_back_can_come_before_the_focus() -> void:
	watch_signals(player)
	player.notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_send(&"fire", true)
	_ticks(30)
	player.notification(NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_ticks(30)
	assert_signal_emit_count(player, "fired", 0)
	_send(&"fire", false)
	_send(&"fire", true)
	_ticks(1)
	assert_signal_emit_count(player, "fired", 1, "the next press fires")


func test_losing_the_window_ends_a_held_burst() -> void:
	watch_signals(player)
	_send(&"fire", true)
	_ticks(1)
	player.notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_ticks(60)
	assert_signal_emit_count(player, "fired", 1)


func test_a_quick_click_that_brings_the_window_back_does_not_fire() -> void:
	watch_signals(player)
	player.notification(NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_tap(&"fire")
	_ticks(30)
	assert_signal_emit_count(player, "fired", 0)


func test_a_press_well_after_the_window_came_back_fires() -> void:
	watch_signals(player)
	player.notification(NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_ticks(30)
	_send(&"fire", true)
	_ticks(1)
	assert_signal_emit_count(player, "fired", 1)


func test_freeing_the_cursor_ends_a_held_burst() -> void:
	watch_signals(player)
	_send(&"fire", true)
	_ticks(1)
	_send(&"release_mouse", true)
	_ticks(60)
	assert_signal_emit_count(player, "fired", 1, "the trigger is still down, the cursor is free")


func test_a_tap_shorter_than_a_frame_still_counts_once() -> void:
	watch_signals(player)
	_tap(&"fire")
	_ticks(20)
	assert_signal_emit_count(player, "fired", 1)
	_tap(&"dash")
	_ticks(30)
	assert_signal_emit_count(player, "dashed", 1)
	_tap(&"reload")
	_ticks(2)
	assert_signal_emit_count(player, "reload_started", 1)


func test_a_key_let_go_and_pressed_again_within_a_frame_is_a_new_press() -> void:
	watch_signals(player)
	_send(&"dash", true)
	_ticks(30)
	_send(&"dash", false)
	_send(&"dash", true)
	_ticks(30)
	assert_signal_emit_count(player, "dashed", 2)


func test_a_dash_key_held_since_the_run_before_does_not_dash() -> void:
	Input.action_press(&"dash")
	var next: Player = PLAYER.instantiate()
	add_child_autofree(next)
	next.set_physics_process(false)
	next.set_process(false)
	next._physics_process(tick)
	assert_eq(next.dash.stamina.charges(), next.dash.stamina.max_charges)


# --- drawn motion ---

func test_everything_moves_on_every_rendered_frame_between_physics_ticks() -> void:
	assert_true(ProjectSettings.get_setting("physics/common/physics_interpolation"))
	assert_eq(ProjectSettings.get_setting("physics/common/physics_jitter_fix"), 0.0, "it would bend the smoothing's clock")
	player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	player.set_physics_process(true)
	player.set_process(true)
	var bacterium: Bacterium = BACTERIUM.instantiate()
	bacterium.position = Vector3(30, 0, 0)
	add_child_autofree(bacterium)
	bacterium.set_target(Vector3(30, 0, -100), null)
	Input.action_press(&"swim_forward")
	var normal_rate := Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = 10  # many frames per tick
	await wait_seconds(0.5)
	var drawn: Array[Node3D] = [rig, player.get_node("Body"), bacterium.get_node("Visual/Cell/Body")]
	var last: Array[Vector3] = [Vector3.INF, Vector3.INF, Vector3.INF]
	var frozen := [0, 0, 0]
	var frames := 0
	var from_tick := Engine.get_physics_frames()
	while Engine.get_physics_frames() < from_tick + 4:
		await get_tree().process_frame
		frames += 1
		for i in drawn.size():
			var at := drawn[i].get_global_transform_interpolated().origin
			frozen[i] += int(at == last[i])
			last[i] = at
	Engine.physics_ticks_per_second = normal_rate
	assert_gt(frames, 12, "several frames per tick")
	assert_eq(frozen, [0, 0, 0], "frames without motion: camera, player, bacterium")


func test_place_does_not_smear_the_move_across_a_tick() -> void:
	player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	player.set_process(true)
	var normal_rate := Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = 10  # many frames per tick
	for i in 3:
		await get_tree().physics_frame
	player.place(Vector3(50, 3, 0))
	var elsewhere := 0
	var from_tick := Engine.get_physics_frames()
	while Engine.get_physics_frames() < from_tick + 2:
		await get_tree().process_frame
		elsewhere += int(not (player.get_node("Body") as Node3D).global_position.is_equal_approx(Vector3(50, 3, 0)))
	Engine.physics_ticks_per_second = normal_rate
	assert_eq(elsewhere, 0, "frames drawn anywhere else")
