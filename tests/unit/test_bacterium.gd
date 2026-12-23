extends GutTest
## Bacterium node wiring (smoke level; the steering, inertia and bite timing are pinned in
## test_chase_steering, test_enemy_motion and test_melee_attack). Hand-ticked tests assert velocities and bites, never positions: a
## hand-ticked move_and_slide does not move a body reliably. Tests that need motion run real physics.

const BACTERIUM := preload("res://scenes/bacterium.tscn")
const PROJECTILE := preload("res://scenes/projectile.tscn")
const DUMMY := preload("res://tests/unit/support/damage_dummy.gd")
const EPS := 0.0001
const ENEMY_LAYER := 1 << 2  ## physics layer 3, "enemy"
const WIND_UP_TICKS := 27  ## 0.45 s at 60 Hz
const CYCLE_TICKS := 81  ## 1.35 s at 60 Hz: wind-up plus recovery

var bacterium: Bacterium
var tick := 1.0 / 60.0


func before_each() -> void:
	for n in get_children():  # damage numbers from earlier tests live beside their bacterium
		if n is DamageNumber:
			n.free()
	tick = 1.0 / Engine.physics_ticks_per_second
	bacterium = _spawn(Vector3.ZERO)
	bacterium.set_physics_process(false)


func _spawn(at: Vector3) -> Bacterium:
	var b: Bacterium = BACTERIUM.instantiate()
	b.position = at
	add_child_autofree(b)
	return b


## A victim that is not in the tree, so it never collides with anything.
func _victim() -> Node:
	var v: Node = DUMMY.new()
	autofree(v)
	return v


func _ticks(b: Bacterium, n: int) -> void:
	for i in n:
		b._physics_process(tick)


## Like the owner each tick: a target `offset` from wherever the last tick's slide left it (a
## hand-ticked move_and_slide moves it by a delta the test does not control). The bite distance
## stays within one tick's slide of the offset's length.
func _ticks_toward(b: Bacterium, offset: Vector3, v: Object, n: int) -> void:
	for i in n:
		b.set_target(b.global_position + offset, v)
		b._physics_process(tick)


func _wall(at: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 10, 1)
	shape.shape = box
	wall.add_child(shape)
	wall.position = at
	add_child_autofree(wall)
	return wall


func _body_material(of: Node) -> StandardMaterial3D:
	return (of.get_node("Visual/Cell/Body") as MeshInstance3D).get_active_material(0) as StandardMaterial3D


func _colour_gap(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


## The average colour a textured surface shows, sampled at its vertices.
func _mean_colour(of: MeshInstance3D, material_name: String) -> Color:
	for i in of.mesh.get_surface_count():
		var material := of.mesh.surface_get_material(i) as StandardMaterial3D
		if material.resource_name == material_name:
			var image := material.albedo_texture.get_image()
			image.decompress()
			var uvs: PackedVector2Array = of.mesh.surface_get_arrays(i)[Mesh.ARRAY_TEX_UV]
			var sum := Color(0, 0, 0)
			for uv in uvs:
				sum += image.get_pixelv(Vector2i(uv * Vector2(image.get_size() - Vector2i.ONE)))
			return sum / uvs.size()
	fail_test("no material called " + material_name)
	return Color.BLACK


func test_the_parts_a_script_poses_every_frame_are_not_smoothed_again() -> void:
	assert_true(bacterium.is_physics_interpolated(), "its motion is")
	for part: String in ["Visual/Cell", "HealthBar"]:
		assert_false(bacterium.get_node(part).is_physics_interpolated(), part)


func test_ready_runs_clean_as_a_floating_body_on_the_enemy_layer() -> void:
	assert_true(bacterium is CharacterBody3D)
	assert_eq(bacterium.motion_mode, CharacterBody3D.MOTION_MODE_FLOATING, "free-swimming: no floor, no gravity")
	assert_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_3"), "enemy")
	assert_eq(bacterium.collision_layer, ENEMY_LAYER, "on the enemy layer only")
	assert_eq(bacterium.collision_mask, 1, "collides with the world only")
	var shapes := bacterium.find_children("*", "CollisionShape3D", true, false)
	assert_eq(shapes.size(), 1)
	var sphere := (shapes[0] as CollisionShape3D).shape as SphereShape3D
	assert_not_null(sphere)
	assert_almost_eq(sphere.radius, 0.5, 0.001, "1 m across")
	assert_push_warning_count(0)


func test_starting_values_are_the_named_constants() -> void:
	assert_eq(Bacterium.SPEED, 3.5)
	assert_eq(Bacterium.ACCELERATION, 9.0)
	assert_eq(Bacterium.MAX_HEALTH, 60.0)
	assert_eq(Bacterium.ATTACK_DAMAGE, 10.0)
	assert_eq(Bacterium.ATTACK_WIND_UP, 0.45)
	assert_eq(Bacterium.ATTACK_RECOVERY, 0.9)
	assert_almost_eq(Bacterium.ATTACK_INTERVAL, 1.35, 0.000001, "one bite cycle: wind-up plus recovery")
	assert_eq(Bacterium.ATTACK_REACH, 1.5)
	assert_eq(Bacterium.KNOCKBACK_SPEED, 4.0)
	assert_eq(Bacterium.STAGGER_TIME, 0.2)
	assert_eq(Bacterium.WIND_UP_SWELL, 0.3)
	assert_eq(bacterium.health.max_health, Bacterium.MAX_HEALTH)
	assert_eq(bacterium.health.current, Bacterium.MAX_HEALTH)
	assert_eq(bacterium.attack.damage, Bacterium.ATTACK_DAMAGE)
	assert_eq(bacterium.attack.wind_up, Bacterium.ATTACK_WIND_UP)
	assert_eq(bacterium.attack.recovery, Bacterium.ATTACK_RECOVERY)
	assert_eq(bacterium.attack.reach, Bacterium.ATTACK_REACH)
	assert_eq(bacterium.motion.acceleration, Bacterium.ACCELERATION)
	assert_eq(bacterium.motion.knockback_speed, Bacterium.KNOCKBACK_SPEED)
	assert_eq(bacterium.motion.stagger_time, Bacterium.STAGGER_TIME)
	assert_eq(bacterium.steering.speed, Bacterium.SPEED)
	assert_eq(bacterium.steering.hold_distance, Bacterium.HOLD_DISTANCE)
	assert_eq(bacterium.steering.arrive_band, Bacterium.ARRIVE_BAND)
	assert_eq(bacterium.steering.spacing, Bacterium.SPACING)
	assert_eq(bacterium.steering.separation_weight, Bacterium.SEPARATION_WEIGHT)
	assert_lt(Bacterium.SPEED, SwimMotion.new().max_speed, "the player can outswim it")


func test_five_weapon_shots_kill_it() -> void:
	var shot := Weapon.new().damage
	assert_eq(ceili(Bacterium.MAX_HEALTH / shot), 5)


func test_a_crowd_held_round_its_target_stays_in_reach() -> void:
	# Held at the hold distance, the strongest push (weight * speed) balances the arrive ramp
	# (speed per arrive_band) at hold + band * weight from the target: that must still be in reach.
	assert_lt(Bacterium.SEPARATION_WEIGHT, 1.0, "a crowd can slow a chase but never stop it")
	assert_lt(Bacterium.HOLD_DISTANCE + Bacterium.ARRIVE_BAND * Bacterium.SEPARATION_WEIGHT, Bacterium.ATTACK_REACH)
	assert_gt(Bacterium.HOLD_DISTANCE, 0.9, "holds clear of a 0.4 m-radius player capsule side-on")


func test_arriving_at_cruise_it_brakes_to_a_stop_clear_of_the_target_and_in_reach() -> void:
	# Its inertia carries it past the arrive band's start: the stop must still clear a 0.4 m capsule
	# (0.5 + 0.4 = 0.9 m centre to centre) and leave the target in reach.
	var steering := ChaseSteering.new(Bacterium.SPEED, Bacterium.HOLD_DISTANCE, Bacterium.ARRIVE_BAND,
			Bacterium.SPACING, Bacterium.SEPARATION_WEIGHT)
	var motion := EnemyMotion.new(Bacterium.ACCELERATION, Bacterium.KNOCKBACK_SPEED, Bacterium.STAGGER_TIME)
	var none: Array[Vector3] = []
	var at := Vector3(0, 0, 10)
	var v := Vector3(0, 0, -Bacterium.SPEED)
	for i in 300:
		v = motion.step(v, steering.velocity(at, Vector3.ZERO, none), tick)
		at += v * tick
	assert_almost_eq(v, Vector3.ZERO, Vector3.ONE * EPS, "at rest")
	assert_between(at.length(), 0.9, Bacterium.ATTACK_REACH)


func test_a_dash_out_of_reach_as_the_wind_up_starts_dodges_the_bite() -> void:
	var dash := Dash.new()
	assert_lt(dash.duration, Bacterium.ATTACK_WIND_UP, "the dash is over before the jaws close")
	# Worst case: it chases at full speed through the whole wind-up, from the hold distance.
	var dash_distance := 4.2  # Dash: 14 ticks at 18 m/s
	var gap := Bacterium.HOLD_DISTANCE + dash_distance - Bacterium.SPEED * Bacterium.ATTACK_WIND_UP
	assert_gt(gap, Bacterium.ATTACK_REACH)


func test_body_is_about_a_metre_and_reads_apart_from_walls_player_and_tissue() -> void:
	var mesh := bacterium.get_node("Visual/Cell/Body") as MeshInstance3D
	var longest := mesh.get_aabb().size[mesh.get_aabb().get_longest_axis_index()]
	assert_between(longest, 0.8, 1.3, "roughly 1 m across")
	var albedo := _body_material(bacterium).albedo_color
	var arena: Node = load("res://scenes/lung_arena.tscn").instantiate()
	var wall := (arena.get_node("Sac/Chamber") as CSGSphere3D).material as ShaderMaterial
	assert_gt(_colour_gap(albedo, wall.get_shader_parameter("base_color")), 0.35, "not the pink wall")
	assert_gt(_colour_gap(albedo, wall.get_shader_parameter("line_color")), 0.35, "not the wall grid")
	arena.free()
	var player: Node = load("res://scenes/player.tscn").instantiate()
	var knight := player.get_node("Body/Knight/LeukocyteKnight/Skeleton3D/Body") as MeshInstance3D
	assert_gt(_colour_gap(albedo, _mean_colour(knight, "ivory_armour")), 0.35, "not the white player")
	player.free()
	var tissue: Node = load("res://scenes/tissue.tscn").instantiate()
	var dome := (tissue.get_node("Visual") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
	assert_gt(_colour_gap(albedo, dome.albedo_color), 0.35, "not the red tissue it eats")
	tissue.free()


func test_idle_without_a_target() -> void:
	_ticks(bacterium, 30)
	assert_eq(bacterium.velocity, Vector3.ZERO, "no target, no drift and no gravity")


func test_swims_straight_at_a_far_target_gathering_speed_to_cruise_in_3d() -> void:
	var goal := Vector3(0, 1200, -900)
	bacterium.set_target(goal, _victim())
	_ticks(bacterium, 1)
	assert_almost_eq(bacterium.velocity.length(), Bacterium.ACCELERATION * tick, 0.001, "no instant top speed")
	_ticks(bacterium, ceili(Bacterium.SPEED / Bacterium.ACCELERATION / tick))
	assert_almost_eq(bacterium.velocity.length(), Bacterium.SPEED, 0.001, "at cruise in 0.39 s")
	assert_lt(bacterium.velocity.normalized().angle_to(goal - bacterium.global_position), deg_to_rad(1.0))
	assert_gt(bacterium.velocity.y, 0.0, "climbs")


func test_velocity_eases_toward_the_steering_velocity_with_its_neighbours() -> void:
	var other := Vector3(0.4, 0, 0)
	var goal := Vector3(0, 0, -10)
	var crowd: Array[Vector3] = [bacterium.global_position, other]  # itself included, as main sends it
	bacterium.set_target(goal, null, crowd)
	# Read before the tick: the steering sees where it starts, whatever move_and_slide does after.
	var neighbours: Array[Vector3] = [other]
	var steer := bacterium.steering.velocity(bacterium.global_position, goal, neighbours)
	_ticks(bacterium, 1)
	var expected := Vector3.ZERO.move_toward(steer, Bacterium.ACCELERATION * tick)
	assert_almost_eq(bacterium.velocity, expected, Vector3.ONE * 0.001)
	assert_lt(bacterium.velocity.x, 0.0, "eases away from the neighbour")


func test_a_new_target_replaces_the_old_and_clear_lets_it_coast_to_a_stop() -> void:
	bacterium.set_target(Vector3(0, 0, -10), null)
	bacterium.set_target(Vector3(1000, 0, 0), null)  # far: hand-ticked slides move it unpredictably
	_ticks(bacterium, 30)
	assert_almost_eq(bacterium.velocity, Vector3(Bacterium.SPEED, 0, 0), Vector3.ONE * 0.001)
	bacterium.clear_target()
	_ticks(bacterium, 1)
	assert_almost_eq(bacterium.velocity.x, Bacterium.SPEED - Bacterium.ACCELERATION * tick, 0.001, "brakes, no snap")
	_ticks(bacterium, 30)
	assert_eq(bacterium.velocity, Vector3.ZERO)


func test_carries_its_heading_into_a_turn() -> void:
	bacterium.set_target(Vector3(1000, 0, 0), null)
	_ticks(bacterium, 30)
	bacterium.set_target(Vector3(0, 0, -1000), null)
	_ticks(bacterium, 12)
	assert_gt(bacterium.velocity.x, 0.0, "still sliding right 0.2 s into a right-angle turn")
	assert_lt(bacterium.velocity.z, 0.0, "already bending toward the new target")


func test_faces_where_it_swims() -> void:
	bacterium.set_target(Vector3(10, 0, 0), null)
	_ticks(bacterium, 1)
	var visual: Node3D = bacterium.get_node("Visual")
	assert_lt((-visual.global_basis.z).angle_to(Vector3.RIGHT), deg_to_rad(1.0))
	bacterium.set_target(Vector3(0, 30, 0), null)
	_ticks(bacterium, 1)
	assert_lt((-visual.global_basis.z).angle_to(bacterium.velocity), deg_to_rad(1.0), "straight up works too")


func test_attacked_names_the_victim_even_when_the_bite_clears_the_target() -> void:
	# The killing bite on the player ends the run, and the run end clears every target mid-bite.
	var victim := _victim()
	victim.on_damage = bacterium.clear_target
	watch_signals(bacterium)
	bacterium.set_target(Vector3(0, 0, -1.0), victim)
	_ticks(bacterium, 1 + WIND_UP_TICKS)
	assert_eq(get_signal_parameters(bacterium, "attacked"), [victim, Bacterium.ATTACK_DAMAGE])


func test_winds_up_in_reach_and_bites_once_per_cycle() -> void:
	var victim := _victim()
	watch_signals(bacterium)
	bacterium.set_target(Vector3(0, 0, -1.0), victim)
	_ticks(bacterium, WIND_UP_TICKS)
	assert_true(bacterium.attack.is_winding_up())
	assert_eq(victim.received.size(), 0, "no bite on arrival: it winds up first")
	_ticks(bacterium, 1)
	assert_eq(victim.received, [Bacterium.ATTACK_DAMAGE] as Array[float], "lands 0.45 s after the wind-up starts")
	assert_signal_emit_count(bacterium, "attacked", 1)
	assert_eq(get_signal_parameters(bacterium, "attacked"), [victim, Bacterium.ATTACK_DAMAGE])
	_ticks(bacterium, CYCLE_TICKS - 1)
	assert_eq(victim.received.size(), 1, "recovers, then winds up again")
	_ticks(bacterium, 1)
	assert_eq(victim.received.size(), 2, "again one 1.35 s cycle later")


func test_a_victim_that_leaves_reach_during_the_wind_up_is_missed() -> void:
	var victim := _victim()
	watch_signals(bacterium)
	_ticks_toward(bacterium, Vector3(0, 0, -1.0), victim, 10)
	assert_true(bacterium.attack.is_winding_up())
	_ticks_toward(bacterium, Vector3(0, 0, -1.0 - 4.2), victim, WIND_UP_TICKS - 9)  # one dash away
	assert_false(bacterium.attack.is_winding_up(), "the wind-up ended in a whiff")
	assert_eq(victim.received.size(), 0)
	assert_signal_emit_count(bacterium, "attacked", 0, "a whiff is not an attack")
	_ticks_toward(bacterium, Vector3(0, 0, -1.0), victim, CYCLE_TICKS - 1)
	assert_eq(victim.received.size(), 0, "recovering from the whiff")
	_ticks_toward(bacterium, Vector3(0, 0, -1.0), victim, 1)
	assert_eq(victim.received.size(), 1, "back in reach, it bites one cycle after the whiff")


func test_never_bites_a_victim_out_of_reach() -> void:
	var victim := _victim()
	bacterium.set_target(Vector3(0, 0, -10), victim)
	_ticks(bacterium, 10)
	assert_eq(victim.received.size(), 0)


func test_a_target_without_a_victim_or_with_a_freed_one_is_harmless() -> void:
	bacterium.set_target(Vector3(0, 0, -1.0), null)
	_ticks(bacterium, 1)
	var victim := DUMMY.new()
	bacterium.set_target(Vector3(0, 0, -1.0), victim)
	victim.free()
	watch_signals(bacterium)
	_ticks(bacterium, 120)
	assert_signal_emit_count(bacterium, "attacked", 0)


func test_never_damages_other_bacteria() -> void:
	var other := _spawn(Vector3(0.1, 0, 0))
	other.set_physics_process(false)
	var victim := _victim()
	bacterium.set_target(Vector3(0, 0, -1.0), victim)
	other.set_target(Vector3(0, 0, -1.0), victim)
	_ticks(bacterium, 1 + WIND_UP_TICKS + 2 * CYCLE_TICKS)
	_ticks(other, 1 + WIND_UP_TICKS + 2 * CYCLE_TICKS)
	assert_eq(victim.received.size(), 6, "both bite their victim three times each")
	assert_eq(bacterium.health.current, Bacterium.MAX_HEALTH)
	assert_eq(other.health.current, Bacterium.MAX_HEALTH)


func test_a_hit_flashes_and_swells_it_then_it_settles() -> void:
	var cell: Node3D = bacterium.get_node("Visual/Cell")
	var material := _body_material(bacterium)
	assert_almost_eq(cell.scale, Vector3.ONE, Vector3.ONE * EPS, "at rest")
	assert_eq(material.emission_energy_multiplier, 0.0, "not glowing at rest")
	bacterium.apply_damage(10.0)
	assert_eq(bacterium.health.current, Bacterium.MAX_HEALTH - 10.0)
	assert_gt(cell.scale.x, 1.05, "swells on the hit")
	assert_gt(material.emission_energy_multiplier, 0.5, "flashes on the hit")
	await wait_seconds(0.6)
	assert_almost_eq(cell.scale, Vector3.ONE, Vector3.ONE * EPS, "settles back")
	assert_eq(material.emission_energy_multiplier, 0.0, "stops glowing")


func test_the_wind_up_swells_it_and_shifts_it_to_a_warning_colour() -> void:
	var cell: Node3D = bacterium.get_node("Visual/Cell")
	var material := _body_material(bacterium)
	var rest := material.albedo_color
	assert_gt(_colour_gap(Bacterium.WARNING_COLOR, rest), 0.35, "the warning reads apart from its body")
	assert_gt(_colour_gap(Bacterium.WARNING_COLOR, Bacterium.FLASH_COLOR), 0.35, "and from the hit flash")
	assert_eq(material.emission, Bacterium.FLASH_COLOR, "the hit flash is the scene's emission colour")
	bacterium.set_target(Vector3(0, 0, -1.0), _victim())
	_ticks(bacterium, 1 + 13)  # 13 of the 27 wind-up ticks
	bacterium._process(0.0)
	assert_between(cell.scale.x, 1.1, 1.2, "half way: half the swell")
	assert_gt(_colour_gap(material.albedo_color, rest), 0.1, "shifting toward the warning colour")
	assert_gt(material.emission_energy_multiplier, 0.0, "glowing")
	assert_eq(material.emission, Bacterium.WARNING_COLOR, "in the warning colour, not the flash")
	_ticks(bacterium, 13)  # 26 of 27: the last tick before the jaws close
	bacterium._process(0.0)
	assert_almost_eq(cell.scale.x, 1.0 + Bacterium.WIND_UP_SWELL, 0.02, "about 1.3x as the jaws close")
	assert_lt(_colour_gap(material.albedo_color, Bacterium.WARNING_COLOR), 0.05)
	_ticks(bacterium, 1)
	bacterium._process(0.0)
	assert_almost_eq(cell.scale, Vector3.ONE, Vector3.ONE * EPS, "the bite releases it")
	assert_eq(material.albedo_color, rest)
	assert_eq(material.emission_energy_multiplier, 0.0)


func test_a_hit_cancels_the_wind_up_but_not_the_recovery() -> void:
	var victim := _victim()
	bacterium.set_target(Vector3(0, 0, -1.0), victim)
	_ticks(bacterium, 10)
	assert_true(bacterium.attack.is_winding_up())
	bacterium.apply_damage(10.0, Vector3.FORWARD)
	assert_false(bacterium.attack.is_winding_up(), "the shot breaks the wind-up")
	bacterium._process(0.0)
	assert_eq(_body_material(bacterium).emission, Bacterium.FLASH_COLOR, "it flashes white, not the warning")
	_ticks(bacterium, CYCLE_TICKS - 1)
	assert_eq(victim.received.size(), 0, "0.9 s recovery from the hit, then a fresh wind-up")
	_ticks(bacterium, 1)
	assert_eq(victim.received.size(), 1)


func test_a_hit_knocks_it_back_along_the_shot_and_staggers_its_steering() -> void:
	bacterium.set_target(Vector3(1000, 0, 0), null)
	bacterium.apply_damage(10.0, Vector3(0, 0, -3))
	assert_almost_eq(bacterium.velocity, Vector3(0, 0, -Bacterium.KNOCKBACK_SPEED), Vector3.ONE * EPS)
	_ticks(bacterium, 12)
	assert_almost_eq(bacterium.velocity.x, 0.0, EPS, "no steering for 0.2 s")
	assert_almost_eq(bacterium.velocity.z, -Bacterium.KNOCKBACK_SPEED + Bacterium.ACCELERATION * 0.2, 0.001,
			"the inertia brakes the knockback")
	_ticks(bacterium, 1)
	assert_gt(bacterium.velocity.x, 0.0, "back on the chase")


func test_a_hit_without_a_direction_still_staggers() -> void:
	bacterium.set_target(Vector3(1000, 0, 0), null)
	bacterium.apply_damage(10.0)
	assert_eq(bacterium.velocity, Vector3.ZERO, "no impulse")
	_ticks(bacterium, 12)
	assert_eq(bacterium.velocity, Vector3.ZERO, "held")


func test_each_bacterium_reacts_alone() -> void:
	var other := _spawn(Vector3(5, 0, 0))
	bacterium.apply_damage(10.0)
	assert_ne(_body_material(bacterium), _body_material(other), "each owns its material")
	assert_eq(_body_material(other).emission_energy_multiplier, 0.0, "the other stays dark")


func test_the_killing_blow_reports_it_once_and_frees_it() -> void:
	watch_signals(bacterium)
	for i in 5:
		bacterium.apply_damage(10.0)
	assert_signal_emit_count(bacterium, "died", 0, "alive on 10 hp")
	assert_false(bacterium.is_queued_for_deletion())
	bacterium.apply_damage(10.0)
	assert_signal_emit_count(bacterium, "died", 1)
	assert_eq(get_signal_parameters(bacterium, "died"), [bacterium], "carries itself")
	assert_true(bacterium.is_queued_for_deletion())
	bacterium.apply_damage(10.0)
	assert_signal_emit_count(bacterium, "died", 1, "only once")


func test_a_dead_bacterium_never_bites() -> void:
	var victim := _victim()
	bacterium.set_target(Vector3(0, 0, -1.0), victim)
	bacterium.apply_damage(Bacterium.MAX_HEALTH)
	_ticks(bacterium, 120)
	assert_eq(victim.received.size(), 0)


func test_a_shot_damages_it() -> void:
	bacterium.position = Vector3(0, 0, -6)
	await wait_physics_frames(2)
	var shot: Node3D = PROJECTILE.instantiate()
	shot.setup(Vector3.ZERO, Vector3.FORWARD, 40.0, 10.0, RID())
	add_child_autoqfree(shot)
	var reported := []
	var knocked := []
	shot.damaged.connect(func(collider: Object, amount: float) -> void:
		reported.append([collider, amount])
		knocked.append(bacterium.velocity))
	await wait_physics_frames(20)
	assert_eq(bacterium.health.current, Bacterium.MAX_HEALTH - 10.0)
	assert_eq(reported, [[bacterium, 10.0]], "the shot reports it, so the hit marker shows")
	assert_false(is_instance_valid(shot), "the shot stopped on it")
	assert_almost_eq(knocked[0], Vector3.FORWARD * Bacterium.KNOCKBACK_SPEED, Vector3.ONE * EPS,
			"knocked back along the shot's flight")


func test_chases_through_another_bacterium_in_its_way() -> void:
	# Real physics: bacteria do not collide with each other, so one in the way cannot block a chase.
	assert_eq(bacterium.collision_mask & ENEMY_LAYER, 0)
	var blocker := _spawn(Vector3(0, 0, -2))
	blocker.set_physics_process(false)
	var victim := _victim()
	bacterium.set_physics_process(true)
	bacterium.set_target(Vector3(0, 0, -6), victim)
	await wait_until(func() -> bool: return victim.received.size() > 0, 100.0)
	assert_eq(victim.received.size(), 1, "it got past and bit")


func test_stays_inside_world_geometry() -> void:
	_wall(Vector3(0, 0, -3))  # face at z -2.5
	var victim := _victim()
	await wait_physics_frames(2)
	bacterium.set_physics_process(true)
	bacterium.set_target(Vector3(0, 0, -6), victim)
	await wait_seconds(2.0)  # about 6.3 m of swimming from rest: far past the wall if it went through
	assert_gt(bacterium.global_position.z, -2.5, "stopped on the near side of the wall")
	assert_eq(victim.received.size(), 0, "never reached the far side")


func test_swims_round_an_obstacle_dead_ahead() -> void:
	# Head-on to a flat face it would otherwise press against it for good.
	var post := _wall(Vector3(0, 0, -2.5))
	((post.get_child(0) as CollisionShape3D).shape as BoxShape3D).size = Vector3(2, 10, 1)
	var victim := _victim()
	await wait_physics_frames(2)
	bacterium.set_physics_process(true)
	bacterium.set_target(Vector3(0, 0, -6), victim)
	await wait_until(func() -> bool: return victim.received.size() > 0, 10.0)
	assert_eq(victim.received.size(), 1, "it got round and bit")


func test_rounds_the_leaning_pillar_without_twitching() -> void:
	# Eight chases that shook back and forth on a pillar's edges, 834 times in all; one never got there.
	var arena: Node3D = (load("res://scenes/lung_arena.tscn") as PackedScene).instantiate()
	add_child_autofree(arena)
	await wait_physics_frames(3)
	var chases := [
		[Vector3(13.59907, 9.760432, -5.4315), Vector3(5.384262, 9.727517, -5.300498)],
		[Vector3(9.859173, 4.230648, -1.790335), Vector3(7.92692, 7.591322, -9.936893)],
		[Vector3(13.59998, 3.952372, -6.389858), Vector3(5.403902, 3.667257, -6.152632)],
		[Vector3(13.59956, 2.69079, -6.657652), Vector3(5.468339, -0.093706, -6.661416)],
		[Vector3(9.250819, -9.576254, -3.801502), Vector3(8.490961, -9.218038, -12.25608)],
		[Vector3(8.582592, 7.743207, -1.196939), Vector3(8.909949, 10.6146, -7.740398)],
		[Vector3(10.59579, -9.384603, -4.054542), Vector3(7.350228, -8.15405, -11.86841)],
		[Vector3(9.198559, 9.877046, -0.859675), Vector3(8.601337, 8.524592, -8.015)],
	]
	var chasers: Array[Bacterium] = []
	var was: Array[Vector3] = []
	var step: Array[Vector3] = []
	var turns := 0
	for chase: Array in chases:
		var b := _spawn(chase[0])
		b.set_target(chase[1], null)
		chasers.append(b)
		was.append(chase[0])
		step.append(Vector3.ZERO)
	for t in 360:  # 6 s; the slowest takes about 4
		await get_tree().physics_frame
		for i in chasers.size():
			var moved := chasers[i].global_position - was[i]
			if moved.length() > 0.005 and moved.dot(step[i]) < 0.0:
				turns += 1
			if moved.length() > 0.005:
				step[i] = moved
			was[i] = chasers[i].global_position
	for i in chasers.size():
		assert_lt(was[i].distance_to(chases[i][1]), Bacterium.ATTACK_REACH, "chase %d got there" % i)
	assert_lt(turns, 100, "reversals in all: they kept their way round")


func test_it_stops_pressing_on_a_wall_it_was_knocked_into() -> void:
	_wall(Vector3(0, 0, -3))
	bacterium.position = Vector3(0, 0, -1.6)
	await wait_physics_frames(2)
	bacterium.set_physics_process(true)
	bacterium.apply_damage(10.0, Vector3(1, 0, -2).normalized())
	await wait_until(bacterium.is_on_wall, 100.0)
	assert_true(bacterium.is_on_wall())
	assert_almost_eq(bacterium.velocity.z, 0.0, 0.01, "nothing left into the wall")
	assert_gt(bacterium.velocity.x, 0.5, "what runs along it carries on")


func test_a_wall_met_at_a_shallow_angle_does_not_slow_it() -> void:
	_wall(Vector3(0, 0, -1.02))  # its face touches the bacterium
	await wait_physics_frames(2)
	_ticks_toward(bacterium, Vector3(20, 0, -15), null, 60)
	assert_true(bacterium.is_on_wall(), "still on it")
	assert_almost_eq(bacterium.velocity, Vector3(Bacterium.SPEED, 0, 0), Vector3.ONE * 0.05)


func test_it_keeps_on_round_a_wall_for_a_moment_after_it_loses_touch() -> void:
	var wall := _wall(Vector3(0, 0, -1.02))  # its face touches the bacterium
	await wait_physics_frames(2)
	for i in 6:
		_ticks_toward(bacterium, Vector3(0, 0, -20), null, 1)
	assert_true(bacterium.is_on_wall(), "pressed on it")
	wall.free()
	await wait_physics_frames(2)
	var hold := roundi(Bacterium.WALL_TIME / tick)
	_ticks_toward(bacterium, Vector3(0, 0, -20), null, hold)
	assert_gt(absf(bacterium.velocity.x), 0.5, "still going round")
	assert_almost_eq(bacterium.velocity.z, 0.0, 0.01, "not yet at the target")
	_ticks_toward(bacterium, Vector3(0, 0, -20), null, 60)
	assert_almost_eq(bacterium.velocity, Vector3(0, 0, -Bacterium.SPEED), Vector3.ONE * 0.01, "then straight at it")


func test_a_knockback_never_drives_it_through_a_wall() -> void:
	_wall(Vector3(0, 0, -3))  # face at z -2.5; its 0.5 m sphere rests with its centre at -2.0
	bacterium.position = Vector3(0, 0, -1.6)
	await wait_physics_frames(2)
	bacterium.set_physics_process(true)
	bacterium.apply_damage(10.0, Vector3.FORWARD)
	bacterium.apply_damage(10.0, Vector3.FORWARD)  # two hits: 8 m/s into the wall
	await wait_seconds(1.0)
	assert_lt(bacterium.global_position.z, -1.7, "it was knocked toward the wall")
	assert_gt(bacterium.global_position.z, -2.05, "and stopped against its face")


func _numbers() -> Array:
	return get_children().filter(func(n: Node) -> bool: return n is DamageNumber and not n.is_queued_for_deletion())


func test_a_health_bar_rides_above_it_always_shown_and_follows_its_health() -> void:
	var bar: Node3D = bacterium.get_node_or_null("HealthBar")
	assert_true(bar is HealthBar, "a health bar")
	if not bar is HealthBar:
		return
	assert_true(bar.is_visible_in_tree(), "shown at full health")
	assert_gt(bar.position.y, 0.6, "above the body")
	var fill: MeshInstance3D = bar.get_node("Fill")
	var back: MeshInstance3D = bar.get_node("Back")
	assert_almost_eq(fill.scale.x, 1.0, EPS)
	for mesh: MeshInstance3D in [fill, back]:
		var m := mesh.get_active_material(0) as BaseMaterial3D
		assert_eq(m.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED, "%s reads in any light" % mesh.name)
	var fill_colour := (fill.get_active_material(0) as BaseMaterial3D).albedo_color
	var back_colour := (back.get_active_material(0) as BaseMaterial3D).albedo_color
	assert_gt(fill_colour.get_luminance(), back_colour.get_luminance() + 0.25, "a bright fill on a dark back")
	bacterium.apply_damage(12.0)
	assert_almost_eq(fill.scale.x, 0.8, EPS, "48 of 60")
	assert_almost_eq(fill.position.x, -0.1, EPS, "shrinks toward its left end")


func test_the_health_bar_faces_the_camera() -> void:
	var camera := Camera3D.new()
	add_child_autofree(camera)
	camera.global_transform = Transform3D(Basis.from_euler(Vector3(-0.3, 0.8, 0.0)), Vector3(4, 2, 6))
	camera.make_current()
	var bar: Node3D = bacterium.get_node("HealthBar")
	bar._process(0.0)
	assert_almost_eq(bar.global_basis.z, camera.global_basis.z, Vector3.ONE * EPS)


func test_each_damaging_hit_floats_its_amount_which_rises_and_fades() -> void:
	bacterium.apply_damage(12.0)
	var numbers := _numbers()
	assert_eq(numbers.size(), 1, "one number per hit")
	var number: DamageNumber = numbers[0]
	assert_eq(number.text, "12")
	assert_true(number.no_depth_test, "drawn over geometry")
	assert_eq(number.billboard, BaseMaterial3D.BILLBOARD_ENABLED, "faces the camera")
	var start := number.global_position
	assert_gt(start.y, bacterium.global_position.y + 0.5, "starts above the body")
	number._process(0.3)
	assert_gt(number.global_position.y, start.y + 0.5, "rising")
	assert_lt(number.modulate.a, 1.0, "fading")
	number._process(0.31)
	assert_true(number.is_queued_for_deletion(), "gone after 0.6 s")
	bacterium.apply_damage(0.0)
	assert_eq(_numbers().size(), 0, "no number for a hit that does no damage")


func test_the_killing_hit_floats_its_number_too() -> void:
	bacterium.apply_damage(Bacterium.MAX_HEALTH)
	assert_true(bacterium.is_queued_for_deletion())
	assert_eq(_numbers().size(), 1, "it outlives the bacterium")
