extends GutTest
## Bacterium node wiring (smoke level; the steering and bite timing are pinned in test_chase_steering
## and test_melee_attack). Hand-ticked tests assert velocities and bites, never positions: a
## hand-ticked move_and_slide does not move a body reliably. Tests that need motion run real physics.

const BACTERIUM := preload("res://scenes/bacterium.tscn")
const PROJECTILE := preload("res://scenes/projectile.tscn")
const DUMMY := preload("res://tests/unit/support/damage_dummy.gd")
const EPS := 0.0001

var bacterium: Bacterium
var tick := 1.0 / 60.0


func before_each() -> void:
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


func test_ready_runs_clean_as_a_floating_body_on_the_enemy_layer() -> void:
	assert_true(bacterium is CharacterBody3D)
	assert_eq(bacterium.motion_mode, CharacterBody3D.MOTION_MODE_FLOATING, "free-swimming: no floor, no gravity")
	assert_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_3"), "enemy")
	assert_eq(Bacterium.COLLISION_LAYER, 1 << 2, "physics layer 3")
	assert_eq(bacterium.collision_layer, Bacterium.COLLISION_LAYER, "on the enemy layer only")
	assert_eq(bacterium.collision_mask, 1, "collides with the world only")
	assert_true(bacterium.is_in_group(Bacterium.GROUP))
	var shapes := bacterium.find_children("*", "CollisionShape3D", true, false)
	assert_eq(shapes.size(), 1)
	var sphere := (shapes[0] as CollisionShape3D).shape as SphereShape3D
	assert_not_null(sphere)
	assert_almost_eq(sphere.radius, 0.5, 0.001, "1 m across")
	assert_push_warning_count(0)


func test_starting_values_are_the_named_constants() -> void:
	assert_eq(Bacterium.SPEED, 5.0)
	assert_eq(Bacterium.MAX_HEALTH, 30.0)
	assert_eq(Bacterium.ATTACK_DAMAGE, 10.0)
	assert_eq(Bacterium.ATTACK_INTERVAL, 1.0)
	assert_eq(Bacterium.ATTACK_REACH, 1.5)
	assert_eq(bacterium.health.max_health, Bacterium.MAX_HEALTH)
	assert_eq(bacterium.health.current, Bacterium.MAX_HEALTH)
	assert_eq(bacterium.attack.damage, Bacterium.ATTACK_DAMAGE)
	assert_eq(bacterium.attack.interval, Bacterium.ATTACK_INTERVAL)
	assert_eq(bacterium.attack.reach, Bacterium.ATTACK_REACH)
	assert_eq(bacterium.steering.speed, Bacterium.SPEED)
	assert_eq(bacterium.steering.hold_distance, Bacterium.HOLD_DISTANCE)
	assert_eq(bacterium.steering.arrive_band, Bacterium.ARRIVE_BAND)
	assert_eq(bacterium.steering.spacing, Bacterium.SPACING)
	assert_eq(bacterium.steering.separation_weight, Bacterium.SEPARATION_WEIGHT)
	assert_lt(Bacterium.SPEED, SwimMotion.new().max_speed, "the player can outswim it")


func test_three_weapon_shots_kill_it() -> void:
	var shot := Weapon.new().damage
	assert_eq(ceili(Bacterium.MAX_HEALTH / shot), 3)


func test_a_crowd_held_round_its_target_stays_in_reach() -> void:
	# Held at the hold distance, the strongest push (weight * speed) balances the arrive ramp
	# (speed per arrive_band) at hold + band * weight from the target: that must still be in reach.
	assert_lt(Bacterium.SEPARATION_WEIGHT, 1.0, "a crowd can slow a chase but never stop it")
	assert_lt(Bacterium.HOLD_DISTANCE + Bacterium.ARRIVE_BAND * Bacterium.SEPARATION_WEIGHT, Bacterium.ATTACK_REACH)
	assert_gt(Bacterium.HOLD_DISTANCE, 0.9, "holds clear of a 0.4 m-radius player capsule side-on")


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
	var player_body := (player.get_node("Body/Torso") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
	assert_gt(_colour_gap(albedo, player_body.albedo_color), 0.35, "not the white player")
	player.free()
	var tissue: Node = load("res://scenes/tissue.tscn").instantiate()
	var dome := (tissue.get_node("Visual") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
	assert_gt(_colour_gap(albedo, dome.albedo_color), 0.35, "not the red tissue it eats")
	tissue.free()


func test_idle_without_a_target() -> void:
	assert_false(bacterium.has_target())
	_ticks(bacterium, 30)
	assert_eq(bacterium.velocity, Vector3.ZERO, "no target, no drift and no gravity")


func test_swims_straight_at_a_far_target_at_its_speed_in_3d() -> void:
	var goal := Vector3(0, 12, -9)
	bacterium.set_target(goal, _victim())
	assert_true(bacterium.has_target())
	_ticks(bacterium, 1)
	assert_almost_eq(bacterium.velocity.length(), Bacterium.SPEED, 0.001)
	assert_lt(bacterium.velocity.normalized().angle_to(goal - bacterium.global_position), deg_to_rad(1.0))
	assert_gt(bacterium.velocity.y, 0.0, "climbs")


func test_velocity_is_the_steering_velocity_with_its_neighbours() -> void:
	var other := _spawn(Vector3(0.4, 0, 0))
	other.set_physics_process(false)
	var goal := Vector3(0, 0, -10)
	bacterium.set_target(goal, null)
	# Read before the tick: the steering sees where it starts, whatever move_and_slide does after.
	var neighbours: Array[Vector3] = [other.global_position]
	var expected := bacterium.steering.velocity(bacterium.global_position, goal, neighbours)
	_ticks(bacterium, 1)
	assert_almost_eq(bacterium.velocity, expected, Vector3.ONE * 0.01)
	assert_lt(bacterium.velocity.x, 0.0, "eases away from the neighbour")


func test_a_new_target_replaces_the_old_and_clear_stops_it() -> void:
	bacterium.set_target(Vector3(0, 0, -10), null)
	bacterium.set_target(Vector3(10, 0, 0), null)
	_ticks(bacterium, 1)
	assert_gt(bacterium.velocity.x, Bacterium.SPEED - 0.01)
	bacterium.clear_target()
	assert_false(bacterium.has_target())
	_ticks(bacterium, 1)
	assert_eq(bacterium.velocity, Vector3.ZERO)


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
	_ticks(bacterium, 1)
	assert_eq(get_signal_parameters(bacterium, "attacked"), [victim, Bacterium.ATTACK_DAMAGE])


func test_bites_a_victim_in_reach_once_per_interval() -> void:
	var victim := _victim()
	watch_signals(bacterium)
	bacterium.set_target(Vector3(0, 0, -1.0), victim)
	_ticks(bacterium, 1)
	assert_eq(victim.received, [Bacterium.ATTACK_DAMAGE] as Array[float], "the first bite lands on arrival")
	assert_signal_emit_count(bacterium, "attacked", 1)
	assert_eq(get_signal_parameters(bacterium, "attacked"), [victim, Bacterium.ATTACK_DAMAGE])
	_ticks(bacterium, 59)
	assert_eq(victim.received.size(), 1, "not again within the interval")
	_ticks(bacterium, 1)
	assert_eq(victim.received.size(), 2, "again one interval later")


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
	_ticks(bacterium, 121)
	_ticks(other, 121)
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


func test_each_bacterium_reacts_alone() -> void:
	var other := _spawn(Vector3(5, 0, 0))
	bacterium.apply_damage(10.0)
	assert_ne(_body_material(bacterium), _body_material(other), "each owns its material")
	assert_eq(_body_material(other).emission_energy_multiplier, 0.0, "the other stays dark")


func test_the_killing_blow_reports_it_once_and_frees_it() -> void:
	watch_signals(bacterium)
	bacterium.apply_damage(10.0)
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
	shot.damaged.connect(func(collider: Object, amount: float) -> void: reported.append([collider, amount]))
	await wait_physics_frames(20)
	assert_eq(bacterium.health.current, Bacterium.MAX_HEALTH - 10.0)
	assert_eq(reported, [[bacterium, 10.0]], "the shot reports it, so the hit marker shows")
	assert_false(is_instance_valid(shot), "the shot stopped on it")


func test_chases_through_another_bacterium_in_its_way() -> void:
	# Real physics: bacteria do not collide with each other, so one in the way cannot block a chase.
	assert_eq(bacterium.collision_mask & Bacterium.COLLISION_LAYER, 0)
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
	await wait_seconds(2.0)  # 10 m of swimming at 5 m/s: far past the wall if it went through
	assert_gt(bacterium.global_position.z, -2.5, "stopped on the near side of the wall")
	assert_eq(victim.received.size(), 0, "never reached the far side")
