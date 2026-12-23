extends GutTest
## The knight on the player: which clips it plays, and the bones that follow the aim over them.
## The tip of the blaster is measured on the skinned mesh itself. Hand-ticked like test_player.

const PLAYER := preload("res://scenes/player.tscn")
const KNIGHT := "Body/Knight"
const SKELETON := KNIGHT + "/LeukocyteKnight/Skeleton3D"
const MESH := SKELETON + "/Body"
const CM := 0.01
const PITCHES: Array[float] = [-80.0, -40.0, 0.0, 40.0, 80.0]
const ACTIONS: Array[StringName] = [
	&"swim_forward", &"swim_back", &"swim_left", &"swim_right", &"swim_up", &"swim_down", &"fire", &"dash"]

var player: Player
var skeleton: Skeleton3D
var arm: Node3D
var muzzle: Node3D
var tick := 1.0 / 60.0
var tip: Dictionary  # {at, bones, weights} of the vertex furthest ahead


func before_all() -> void:
	var scene: Node = PLAYER.instantiate()
	tip = _furthest_ahead(scene.get_node(MESH))
	scene.free()


func before_each() -> void:
	tick = 1.0 / Engine.physics_ticks_per_second
	player = PLAYER.instantiate()
	add_child_autofree(player)
	player.set_physics_process(false)
	player.set_process(false)
	player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	skeleton = player.get_node(SKELETON)
	arm = player.get_node("Body/WeaponArm")
	muzzle = player.get_node("Body/WeaponArm/Muzzle")


func after_each() -> void:
	for action in ACTIONS:
		Input.action_release(action)
	for child in get_children():
		if child.has_method("setup"):
			child.free()


func _ticks(n: int) -> void:
	for i in n:
		player._physics_process(tick)
		player._process(tick)


func _furthest_ahead(mesh: MeshInstance3D) -> Dictionary:
	var best := {"at": Vector3.ZERO}
	for surface in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in points.size():
			if points[i].z < best.at.z:
				best = {"at": points[i], "bones": arrays[Mesh.ARRAY_BONES].slice(i * 4, i * 4 + 4),
					"weights": arrays[Mesh.ARRAY_WEIGHTS].slice(i * 4, i * 4 + 4)}
	return best


## Where the skin puts the blaster's end, in the world.
func _tip() -> Vector3:
	var skin := (player.get_node(MESH) as MeshInstance3D).skin
	var at := Vector3.ZERO
	for i in 4:
		var bind: int = tip.bones[i]
		var bone := skin.get_bind_bone(bind)
		if bone < 0:
			bone = skeleton.find_bone(skin.get_bind_name(bind))
		at += tip.weights[i] * (skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(bind) * tip.at)
	return skeleton.global_transform * at


func _bone(bone_name: String) -> Transform3D:
	return skeleton.get_bone_global_pose(skeleton.find_bone(bone_name))


func _rest(bone_name: String) -> Transform3D:
	return skeleton.get_bone_global_rest(skeleton.find_bone(bone_name))


## Where the chest and clavicle would have the right shoulder joint, in the world.
func _natural_joint() -> Vector3:
	return skeleton.global_transform * _bone("clavicle.R") * skeleton.get_bone_rest(skeleton.find_bone("upper_arm.R")).origin


func _weight(clip: StringName) -> float:
	return (player.get_node(KNIGHT) as Knight).blend.weights()[SwimBlend.CLIPS.find(clip)]


## Degrees a bone is tipped up from its rest, about the body's x axis.
func _tipped_up(bone_name: String) -> float:
	var turn := _bone(bone_name).basis * _rest(bone_name).basis.inverse()
	return rad_to_deg(asin(clampf((turn * Vector3.FORWARD).y, -1.0, 1.0)))


func test_the_model_has_every_clip_and_loops_it() -> void:
	var clips: AnimationPlayer = player.get_node(KNIGHT + "/AnimationPlayer")
	for clip in SwimBlend.CLIPS:
		assert_true(clips.has_animation(clip), clip)
		assert_eq(clips.get_animation(clip).loop_mode, Animation.LOOP_LINEAR, "%s loops" % clip)
	assert_eq(clips.get_animation_list().size(), SwimBlend.CLIPS.size(), "and nothing it does not play")


func test_no_clip_moves_the_aiming_arm() -> void:
	var clips: AnimationPlayer = player.get_node(KNIGHT + "/AnimationPlayer")
	for clip in SwimBlend.CLIPS:
		var animation := clips.get_animation(clip)
		for track in animation.get_track_count():
			var bone := String(animation.track_get_path(track)).get_slice(":", 1)
			assert_false(bone in ["upper_arm.R", "forearm.R", "hand.R"], "%s keys %s" % [clip, bone])


func test_the_blaster_ends_at_the_muzzle_in_every_aim_while_swimming() -> void:
	var worst := 0.0
	var tilt := 0.0
	var samples := 0
	for way: Array in [[], [&"swim_forward"], [&"swim_back", &"swim_left"], [&"swim_right"], [&"swim_up"], [&"swim_down", &"swim_right"]]:
		for action: StringName in way:
			Input.action_press(action)
		for pitch in PITCHES:
			player.set_look(0.7 * way.size() - 2.0, deg_to_rad(pitch))
			for i in 4:  # four places in the clips, whose clavicle moves
				_ticks(11)
				var gap := _tip().distance_to(muzzle.global_position)
				worst = maxf(worst, gap)
				tilt = maxf(tilt, player.get_node("Body").global_basis.y.angle_to(Vector3.UP))
				samples += 1
				assert_lt(gap, CM, "%s, pitch %s, sample %d" % [way, pitch, i])
		for action: StringName in way:
			Input.action_release(action)
	gut.p("%d samples, worst gap %.4f m, body tilted up to %.1f degrees" % [samples, worst, rad_to_deg(tilt)])
	assert_gt(tilt, deg_to_rad(11.5), "measured with the body leaning")


func test_the_blaster_ends_at_the_muzzle_in_a_dash_and_after_the_end() -> void:
	Input.action_press(&"swim_right")
	Input.action_press(&"dash")
	player.set_look(1.0, deg_to_rad(-40.0))
	for i in 30:
		_ticks(1)
		assert_lt(_tip().distance_to(muzzle.global_position), CM, "tick %d of the dash and its glide" % i)
	player.stop()
	for i in 30:
		player._process(tick)
		assert_lt(_tip().distance_to(muzzle.global_position), CM, "frame %d after the end" % i)


func test_a_shot_kicks_the_blaster_back_with_the_flash() -> void:
	player.set_look(0.4, deg_to_rad(20.0))
	_ticks(20)
	Input.action_press(&"fire")
	_ticks(1)
	Input.action_release(&"fire")
	var flash: Node3D = player.get_node("Body/WeaponArm/Muzzle/MuzzleFlash")
	var kick := flash.global_position.distance_to(muzzle.global_position)
	assert_gt(kick, 0.05, "kicked")
	var joint := skeleton.global_transform * _bone("upper_arm.R")
	var elbow := skeleton.global_transform * _bone("forearm.R").origin
	assert_between(joint.origin.distance_to(arm.global_position), kick * 0.1, kick * 0.5, "the shoulder gives a little")
	var along := joint.basis * skeleton.get_bone_rest(skeleton.find_bone("forearm.R")).origin
	assert_lt(rad_to_deg(along.angle_to(elbow - joint.origin)), 1.0, "and the upper arm still points at the elbow")
	for i in 20:
		assert_lt(_tip().distance_to(flash.global_position), CM, "tick %d" % i)
		assert_lt(_natural_joint().distance_to(arm.global_position), 0.001, "the arm kicks, the chest holds, tick %d" % i)
		_ticks(1)


func test_the_forearm_stays_under_the_blaster_even_aiming_straight_up_and_down() -> void:
	for pitch in [-85.0, -80.0, 0.0, 80.0, 85.0]:
		player.set_look(0.0, deg_to_rad(pitch))
		_ticks(1)
		var turn := skeleton.global_basis * _bone("forearm.R").basis * _rest("forearm.R").basis.inverse()
		var across := (player.get_node("Body") as Node3D).global_basis.x
		assert_gt((turn * Vector3.RIGHT).dot(across), 0.95, "pitch %s: no roll about the aim" % pitch)


func test_the_shoulder_stays_at_the_joint() -> void:
	Input.action_press(&"swim_forward")
	for pitch in PITCHES:
		player.set_look(0.0, deg_to_rad(pitch))
		_ticks(17)
		var joint := skeleton.global_transform * _bone("upper_arm.R").origin
		assert_lt(joint.distance_to(arm.global_position), 0.001, "pitch %s" % pitch)
		assert_lt(_natural_joint().distance_to(arm.global_position), 0.001,
			"pitch %s: the chest comes along, the arm is not pulled out of it" % pitch)


func test_head_and_chest_take_part_of_the_pitch() -> void:
	player.set_look(0.0, 0.0)
	_ticks(1)
	var head := _tipped_up("head")
	var chest := _tipped_up("chest")
	for pitch: float in [-80.0, 80.0]:
		player.set_look(0.0, deg_to_rad(pitch))
		_ticks(1)
		var head_turn := (_tipped_up("head") - head) / pitch
		var chest_turn := (_tipped_up("chest") - chest) / pitch
		assert_almost_eq(chest_turn, 0.25, 0.02, "the chest a little, pitch %s" % pitch)
		assert_almost_eq(head_turn, 0.6, 0.02, "the head more, pitch %s" % pitch)


func test_a_frame_of_no_time_does_not_add_to_the_pose() -> void:
	player.set_look(0.0, 1.0)
	_ticks(3)
	player.place(player.global_position)
	var before := _bone("head")
	for i in 5:
		player.place(player.global_position)
	assert_true(_bone("head").is_equal_approx(before))


## The clips key turns, not sizes, so a size written once stays: rounding must not pile up on it.
func test_a_long_run_does_not_bend_the_bones_out_of_shape() -> void:
	var sizes := range(skeleton.get_bone_count()).map(skeleton.get_bone_pose_scale)
	player.set_look(0.3, 0.9)
	for i in 6000:
		player._process(tick)
	for bone in skeleton.get_bone_count():
		assert_eq(skeleton.get_bone_pose_scale(bone), sizes[bone], skeleton.get_bone_name(bone))
	for bone_name in ["spine", "chest", "neck", "head"]:
		var bone := skeleton.find_bone(bone_name)
		assert_lt(skeleton.get_bone_pose_position(bone).distance_to(skeleton.get_bone_rest(bone).origin), 0.0001,
			"%s stays on its joint" % bone_name)


func test_the_legs_kick_and_the_kick_follows_the_velocity() -> void:
	_ticks(60)
	var idle: Basis = _bone("thigh.L").basis
	Input.action_press(&"swim_down")
	_ticks(60)
	assert_gt(rad_to_deg(idle.get_rotation_quaternion().angle_to(_bone("thigh.L").basis.get_rotation_quaternion())), 30.0,
		"down draws the knees up")
	var least := INF
	var most := -INF
	for i in 45:
		_ticks(1)
		var bend := _tipped_up("shin.L")
		least = minf(least, bend)
		most = maxf(most, bend)
	assert_gt(most - least, 10.0, "it kicks")


func test_the_legs_kick_as_fast_as_the_blend_says() -> void:
	Input.action_press(&"swim_forward")
	_ticks(180)
	var start := _bone("foot.L").origin
	var one_kick := roundi(1.0 / SwimBlend.TOP_TEMPO / tick)
	_ticks(one_kick / 2)
	assert_gt(_bone("foot.L").origin.distance_to(start), 0.1, "half a kick on, the foot is elsewhere")
	_ticks(one_kick - one_kick / 2)
	assert_lt(_bone("foot.L").origin.distance_to(start), 0.03, "a whole kick on, it is back")


## The body turns with the yaw but stays upright, so the legs go by where it moves, not by the view.
func test_the_clip_goes_by_the_way_the_body_faces_not_by_the_pitch() -> void:
	for look: Array in [
			[0.0, &"swim_forward", &"swim_forward"], [0.0, &"swim_right", &"swim_right"],
			[80.0, &"swim_forward", &"swim_up"], [80.0, &"swim_back", &"swim_down"], [80.0, &"swim_up", &"swim_up"],
			[-80.0, &"swim_forward", &"swim_down"], [-80.0, &"swim_back", &"swim_up"], [-80.0, &"swim_up", &"swim_up"]]:
		player.set_look(PI / 2.0, deg_to_rad(look[0]))
		Input.action_press(look[1])
		_ticks(120)
		assert_gt(_weight(look[2]), 0.95, "pitch %s, %s plays %s" % look)
		Input.action_release(look[1])


func test_a_dash_shows_the_dash_clip() -> void:
	Input.action_press(&"dash")
	_ticks(8)
	assert_gt(_weight(&"dash"), 0.85)


func test_a_change_of_swim_shows_in_the_same_frame() -> void:
	_ticks(60)
	var idle := _bone("thigh.L").basis.get_rotation_quaternion()
	player.velocity = Vector3.DOWN * player.swim.max_speed
	player._process(5.0)  # one frame, long enough for the whole ease
	assert_gt(rad_to_deg(idle.angle_to(_bone("thigh.L").basis.get_rotation_quaternion())), 30.0, "the knees are up at once")


## Else a diagonal mixes kicks that are out of step.
func test_the_swim_clips_stay_in_step_while_others_play() -> void:
	for action: StringName in [&"swim_left", &"swim_up", &"swim_forward"]:
		Input.action_press(action)
		_ticks(25)
		Input.action_release(action)
	var tree: AnimationTree = player.get_node(KNIGHT).find_children("*", "AnimationTree", true, false)[0]
	var at := func(clip: StringName) -> float: return tree.get("parameters/%s/current_position" % clip)
	assert_gt(at.call(&"swim_forward"), 0.0)
	for clip: StringName in [&"swim_back", &"swim_left", &"swim_right", &"swim_up", &"swim_down"]:
		assert_almost_eq(at.call(clip), at.call(&"swim_forward"), 0.001, clip)


## The engine's own frames, not ticks by hand: anything that moves the bones after pose() would show.
func test_the_aim_holds_in_the_running_game() -> void:
	player.set_look(0.4, deg_to_rad(70.0))
	Input.action_press(&"swim_right")
	player.set_physics_process(true)
	player.set_process(true)
	await wait_process_frames(5)
	for i in 10:
		await get_tree().process_frame
		assert_lt(_tip().distance_to(muzzle.global_position), CM, "frame %d" % i)
		assert_gt(_tipped_up("head"), 30.0, "frame %d, the head looks up" % i)


func test_the_end_eases_to_the_idle_even_from_a_dash() -> void:
	Input.action_press(&"swim_forward")
	_ticks(30)
	Input.action_press(&"dash")
	_ticks(5)
	assert_true(player.dash.is_active(), "it ends in the middle of the burst")
	player.stop()
	var before := _bone("foot.L").origin
	player._process(tick)
	assert_lt(_bone("foot.L").origin.distance_to(before), 0.15, "no snap")
	for i in 300:
		player._process(tick)
	var knight: Knight = player.get_node(KNIGHT)
	assert_eq(knight.blend.weights()[0], 1.0, "idle, and only idle")
	before = _bone("foot.L").origin
	for i in 45:
		player._process(tick)
	assert_gt(_bone("foot.L").origin.distance_to(before), 0.005, "and still alive")


func test_the_skeleton_is_drawn_where_the_body_is_without_a_ticks_lag() -> void:
	player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	for path in [KNIGHT, SKELETON, MESH]:
		assert_false((player.get_node(path) as Node3D).is_physics_interpolated(), "%s is placed every frame" % path)
	assert_eq(player.get_node(SKELETON).global_transform, (player.get_node("Body") as Node3D).global_transform)
