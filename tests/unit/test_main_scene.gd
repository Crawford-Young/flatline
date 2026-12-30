extends GutTest
## Main scene and its run loop. The loop rules themselves (waves, oxygen, targeting, the run's end)
## are pinned in their logic tests; these check main wires them up. Loop tests hand-tick main with
## its own physics processing off and never assert positions from hand ticks; placement tests read
## the real physics space after CSG collision is built.

const MAIN := preload("res://scenes/main.tscn")
const BACTERIUM := preload("res://scenes/bacterium.tscn")
const WORLD_LAYER := 1
const BACTERIUM_RADIUS := 0.5  ## bacterium.tscn collision sphere
const NEVER := 100000.0  ## s; an initial delay no test reaches

var main: Node3D
var tick := 1.0 / 60.0


func before_each() -> void:
	FirstRun.over = true  # test_opening_guide has the first run
	tick = 1.0 / Engine.physics_ticks_per_second
	main = MAIN.instantiate()
	add_child_autofree(main)


func after_each() -> void:
	Input.action_release(&"fire")
	Input.action_release(&"reload")


func _player() -> Player:
	return main.get_node("Player")


func _tissues() -> Array[Tissue]:
	var out: Array[Tissue] = []
	for n in main.get_node("Tissue").get_children():
		if n is Tissue:
			out.append(n)
	return out


func _bacteria() -> Array[Bacterium]:
	var out: Array[Bacterium] = []
	for n in main.get_node("Bacteria").get_children():
		if n is Bacterium and not n.is_queued_for_deletion():
			out.append(n)
	return out


## Hand-ticks the loop: main's own physics processing is off so only these ticks drive it.
func _hand_tick(n: int) -> void:
	main.set_physics_process(false)
	for i in n:
		main._physics_process(tick)


## Starts wave 1 at the next tick instead of after the initial delay.
func _start_waves_now() -> void:
	main.wave_director.initial_delay = 0.0
	main.wave_director.reset()


func _hold_waves() -> void:
	main.wave_director.initial_delay = NEVER
	main.wave_director.reset()


func _clear_of_world(at: Vector3, radius: float) -> bool:
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, at)
	query.collision_mask = WORLD_LAYER
	return main.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _world_ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_LAYER)
	return main.get_world_3d().direct_space_state.intersect_ray(query)


func test_the_run_starts_with_the_camera_already_on_the_player() -> void:
	var run := MAIN.instantiate()
	(run.get_node("LungArena/PlayerSpawn") as Marker3D).position = Vector3(3, 0, 0)  # not where the scene has the player
	add_child_autofree(run)
	var rig: CameraRig = run.get_node("Player/CameraPivot")
	assert_almost_eq(rig.global_position, Vector3(3, 0, 0) + CameraRig.HEAD, Vector3.ONE * 0.001, "no trail")


func test_main_is_the_project_main_scene() -> void:
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), "res://scenes/main.tscn")


func test_ready_runs_clean_with_arena_and_player() -> void:
	assert_not_null(main.get_node_or_null("LungArena"))
	assert_true(main.get_node_or_null("Player") is Player)
	assert_push_warning_count(0)


func test_player_spawns_at_the_arena_spawn() -> void:
	var spawn: Marker3D = main.get_node("LungArena/PlayerSpawn")
	assert_almost_eq(_player().global_position, spawn.global_position, Vector3.ONE * 0.0001)


func test_player_capsule_spawns_clear_of_the_arena() -> void:
	var player := _player()
	await wait_physics_frames(2)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = (player.get_node("CollisionShape3D") as CollisionShape3D).shape
	query.transform = player.global_transform
	query.collision_mask = 1
	query.exclude = [player.get_rid()]
	assert_eq(main.get_world_3d().direct_space_state.intersect_shape(query, 8).size(), 0, "no world geometry inside the capsule at spawn")


func test_player_holds_still_inside_the_arena_without_input() -> void:
	_hold_waves()
	var player := _player()
	var start := player.global_position
	await wait_physics_frames(30)
	assert_almost_eq(player.global_position, start, Vector3.ONE * 0.001)


# --- tissue ---------------------------------------------------------------------------------

func test_twelve_tissue_units_each_feed_one_unit_of_mains_field() -> void:
	var tissues := _tissues()
	assert_eq(tissues.size(), 12)
	assert_eq(main.tissue_field.unit_count(), 12)
	var seen := {}
	for t in tissues:
		assert_eq(t.field, main.tissue_field, "%s feeds main's field" % t.name)
		seen[t.index] = true
	assert_eq(seen.size(), 12, "one node per unit")


func test_tissue_is_spread_over_the_whole_wall() -> void:
	var centre: Vector3 = main.get_node("LungArena/PlayerSpawn").global_position
	var sum := Vector3.ZERO
	var nearest_pair := INF
	var tissues := _tissues()
	for t in tissues:
		var out := t.global_position - centre
		assert_between(out.length(), 28.0, 30.5, "%s is on the 30 m chamber wall" % t.name)
		sum += out.normalized()
		for other in tissues:
			if other != t:
				nearest_pair = minf(nearest_pair, out.angle_to(other.global_position - centre))
	assert_lt(sum.length() / tissues.size(), 0.1, "no side of the chamber favoured")
	assert_gt(rad_to_deg(nearest_pair), 40.0, "no two units crowded together")


func test_every_bite_point_is_open_chamber_space_a_bacterium_can_reach() -> void:
	await wait_physics_frames(4)  # CSG collision is built deferred
	var centre: Vector3 = main.get_node("LungArena/PlayerSpawn").global_position
	var tissues := _tissues()
	assert_eq(tissues.size(), 12, "checked every unit")
	for t in tissues:
		var bite := t.bite_point()
		assert_true(_clear_of_world(bite, BACTERIUM_RADIUS), "a bacterium fits at %s's bite point" % t.name)
		assert_true(_world_ray(centre, bite).is_empty(), "%s's bite point is in straight sight of the centre" % t.name)
		var outward := (bite - centre).normalized()
		var wall := _world_ray(bite, bite + outward * 5.0)
		assert_false(wall.is_empty(), "%s sits on a wall" % t.name)
		if not wall.is_empty():
			assert_lt(bite.distance_to(wall.position), Bacterium.ATTACK_REACH,
				"%s's bite point is just off the wall, not floating in a pocket" % t.name)
		assert_lt(bite.distance_to(t.global_position), Bacterium.ATTACK_REACH, "and is next to its dome")


func test_tissue_has_no_collision_so_spawn_rays_and_the_camera_are_unchanged() -> void:
	for t in _tissues():
		assert_eq(t.find_children("*", "CollisionObject3D", true, false).size(), 0, "%s has no body" % t.name)


# --- waves ----------------------------------------------------------------------------------

## Every point the loop spawns at: a wave of one per point, each bacterium killed where it appeared,
## so the spawn cursor walks the whole ring. Leaves the wave settings as it found them.
func _collect_spawn_points() -> Array[Vector3]:
	var director: WaveDirector = main.wave_director
	var base_count := director.base_count
	var interval := director.spawn_interval
	director.base_count = main.SPAWN_POINT_COUNT
	director.spawn_interval = tick
	_start_waves_now()
	var points: Array[Vector3] = []
	for i in main.SPAWN_POINT_COUNT * 2:
		_hand_tick(1)
		for b in _bacteria():
			points.append(b.position)
			b.apply_damage(Bacterium.MAX_HEALTH)
	director.base_count = base_count
	director.spawn_interval = interval
	return points


func test_spawn_points_are_open_space() -> void:
	await wait_physics_frames(4)
	var points := _collect_spawn_points()
	assert_eq(points.size(), main.SPAWN_POINT_COUNT)
	for i in points.size():
		for j in range(i + 1, points.size()):
			assert_gt(points[i].distance_to(points[j]), 1.0, "each spawn used its own point")
	for p in points:
		assert_true(_clear_of_world(p, BACTERIUM_RADIUS * 2.0), "spawn point %s is clear of geometry" % p)


func test_nothing_spawns_before_the_first_wave() -> void:
	_hand_tick(10)
	assert_eq(_bacteria().size(), 0)


func test_a_wave_spawns_bacteria_apart_and_away_from_the_player() -> void:
	var points := _collect_spawn_points()
	_start_waves_now()
	var wave_size: int = main.wave_director.enemies_in_wave(1)
	_hand_tick(ceili(main.wave_director.spawn_interval * (wave_size - 1) / tick) + 2)
	var bacteria := _bacteria()
	assert_eq(bacteria.size(), wave_size, "the whole first wave")
	assert_eq(main.wave_number(), 1)
	for i in bacteria.size():
		var b := bacteria[i]
		var on_a_point := false
		for p in points:
			on_a_point = on_a_point or b.global_position.distance_to(p) < 0.001
		assert_true(on_a_point, "%s appeared at a spawn point" % b.name)
		assert_gt(b.global_position.distance_to(_player().global_position), 8.0, "not on top of the player")
		for j in range(i + 1, bacteria.size()):
			assert_gt(b.global_position.distance_to(bacteria[j].global_position), 1.0, "never two at one point")


func test_a_spawn_waits_while_every_point_is_occupied() -> void:
	main.wave_director.base_count = main.SPAWN_POINT_COUNT + 1
	main.wave_director.spawn_interval = tick
	_start_waves_now()
	_hand_tick(main.SPAWN_POINT_COUNT * 2)  # bacteria are not ticked, so each stays on its point
	assert_eq(_bacteria().size(), main.SPAWN_POINT_COUNT, "the last one waits: every point is taken")
	_bacteria()[0].apply_damage(Bacterium.MAX_HEALTH)
	_hand_tick(1)
	assert_eq(_bacteria().size(), main.SPAWN_POINT_COUNT, "and spawns once a point frees")


func test_a_kill_counts_and_tells_the_wave_director() -> void:
	_start_waves_now()
	_hand_tick(1)
	var bacteria := _bacteria()
	assert_eq(bacteria.size(), 1)
	if bacteria.is_empty():
		return
	var alive_before: int = main.wave_director.enemies_alive
	bacteria[0].apply_damage(Bacterium.MAX_HEALTH)
	assert_eq(main.run_state.kills, 1)
	assert_eq(main.wave_director.enemies_alive, alive_before - 1)


# --- targeting ------------------------------------------------------------------------------

func test_a_far_bacterium_goes_for_the_nearest_living_tissue() -> void:
	_start_waves_now()
	_hand_tick(1)
	var b := _bacteria()[0]
	_hand_tick(1)
	assert_true(b.victim is Tissue, "outside aggro range it attacks tissue")
	var nearest := INF
	for t in _tissues():
		nearest = minf(nearest, b.global_position.distance_to(t.bite_point()))
	var victim := b.victim as Tissue
	assert_almost_eq(b.target_position, victim.bite_point(), Vector3.ONE * 0.0001, "it swims to the bite point")
	assert_almost_eq(b.global_position.distance_to(b.target_position), nearest, 0.0001, "of the nearest unit")


func test_a_bacterium_in_a_pocket_first_swims_back_into_the_chamber() -> void:
	# The straight way from a pocket to a tissue unit beside it runs through the wall.
	var pocket: Node3D = main.get_node("LungArena/Sac/PocketNorth")
	var chamber: Node3D = main.get_node("LungArena/Sac/Chamber")
	_start_waves_now()
	_hand_tick(1)
	var b := _bacteria()[0]
	b.global_position = pocket.global_position
	_hand_tick(1)
	assert_true(b.victim is Tissue)
	assert_eq(b.target_position, chamber.global_position)
	b.global_position = pocket.global_position.limit_length(29.5)
	_hand_tick(1)
	assert_eq(b.target_position, chamber.global_position, "the pocket's mouth still counts as the pocket")
	b.global_position = pocket.global_position.limit_length(28.8)
	_hand_tick(1)
	assert_eq(b.target_position, (b.victim as Tissue).bite_point(), "from inside every straight way is clear of the wall")


func test_a_bacterium_pushed_far_out_at_its_bite_point_stays_at_it() -> void:
	_start_waves_now()
	_hand_tick(1)
	var b := _bacteria()[0]
	for t in _tissues():
		var bite := t.bite_point()
		b.global_position = bite.normalized() * (main.CHAMBER_REACH + 0.3)
		_hand_tick(1)
		assert_eq(b.target_position, bite, "%s: the wall is not in its way there" % t.name)


func test_every_bite_point_is_inside_the_reach_a_pocket_starts_at() -> void:
	var centre: Vector3 = main.get_node("LungArena/Sac/Chamber").global_position
	for t in _tissues():
		assert_lt(t.bite_point().distance_to(centre), main.CHAMBER_REACH, "%s would never be reached" % t.name)


func test_a_bacterium_in_a_pocket_goes_straight_for_a_player_near_it() -> void:
	_start_waves_now()
	_hand_tick(1)
	var b := _bacteria()[0]
	b.global_position = (main.get_node("LungArena/Sac/PocketNorth") as Node3D).global_position
	_player().global_position = b.global_position + Vector3(0, 0, 3)
	_hand_tick(1)
	assert_eq(b.target_position, _player().global_position)


func test_bacteria_after_the_same_target_push_each_other_apart() -> void:
	main.wave_director.base_count = 2
	main.wave_director.spawn_interval = tick
	_start_waves_now()
	_hand_tick(3)
	var pair := _bacteria()
	assert_eq(pair.size(), 2)
	pair[1].global_position = pair[0].global_position + Vector3(0.4, 0, 0)
	_hand_tick(1)
	assert_eq(pair[0].target_position, pair[1].target_position, "both go for the same bite point")
	for b in pair:
		b._physics_process(tick)
	# Speeds, not distances: how far a hand-ticked body moves depends on the machine's frame time.
	assert_gt(pair[1].velocity.x - pair[0].velocity.x, 0.05, "main tells each where the other is")


func test_dead_tissue_is_never_a_target() -> void:
	_start_waves_now()
	_hand_tick(1)
	var b := _bacteria()[0]
	_hand_tick(1)
	var first := b.victim as Tissue
	first.apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	_hand_tick(1)
	assert_ne(b.victim, first, "it moves on from a dead unit")
	assert_gt((b.victim as Tissue).health_fraction(), 0.0)


func test_a_bacterium_in_aggro_range_goes_for_the_player() -> void:
	_start_waves_now()
	_hand_tick(1)
	var b := _bacteria()[0]
	var player := _player()
	player.global_position = b.global_position + Vector3(0, 0, main.AGGRO_RADIUS - 1.0)
	_hand_tick(1)
	assert_eq(b.victim, player)
	assert_almost_eq(b.target_position, player.global_position, Vector3.ONE * 0.0001)
	assert_eq(main.AGGRO_RADIUS, 8.0)


func test_with_all_tissue_dead_bacteria_hunt_the_player() -> void:
	_start_waves_now()
	_hand_tick(1)
	for t in _tissues():
		t.apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	_hand_tick(1)
	assert_eq(_bacteria()[0].victim, _player())


# --- oxygen and the run's end ---------------------------------------------------------------

func test_hud_accessors_read_the_loop() -> void:
	_hold_waves()
	_hand_tick(30)
	assert_almost_eq(main.elapsed_time(), 30 * tick, 0.0001)
	assert_eq(main.player_health(), Player.MAX_HEALTH)
	assert_eq(main.oxygen_level(), Oxygen.MAX_LEVEL)
	assert_eq(main.wave_number(), 0)
	_player().apply_damage(10.0)
	assert_eq(main.player_health(), Player.MAX_HEALTH - 10.0)
	assert_eq(main.dash_charges(), 3)
	assert_true(_player().dash.try_start(Vector3.RIGHT))
	assert_eq(main.dash_charges(), 2, "a dash spends a charge")


func test_oxygen_falls_as_tissue_dies() -> void:
	_hold_waves()
	var tissues := _tissues()
	for i in tissues.size() / 2:
		tissues[i].apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	_hand_tick(60)
	assert_lt(main.oxygen_level(), Oxygen.MAX_LEVEL, "half the tissue cannot keep the blood oxygenated")


func test_player_death_ends_the_run_once_with_the_survival_time() -> void:
	_start_waves_now()
	watch_signals(main)
	_hand_tick(30)
	_player().apply_damage(Player.MAX_HEALTH)
	assert_signal_emitted(main, "run_ended")
	var params: Array = get_signal_parameters(main, "run_ended")
	if params.size() == 2:
		assert_eq(params[0], RunState.EndReason.PLAYER_DEAD, "the reason")
		assert_almost_eq(float(params[1]), 30 * tick, 0.0001, "the survival time")
	assert_true(main.run_state.is_ended())
	main.oxygen.level = 0.0
	_hand_tick(5)
	assert_signal_emit_count(main, "run_ended", 1, "the first end wins")
	assert_eq(main.run_state.end_reason, RunState.EndReason.PLAYER_DEAD)
	assert_almost_eq(main.elapsed_time(), 30 * tick, 0.0001, "the clock stopped")


func test_hypoxia_ends_the_run() -> void:
	_hold_waves()
	watch_signals(main)
	for t in _tissues():
		t.apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	main.oxygen.level = 0.01
	_hand_tick(2)
	assert_signal_emitted(main, "run_ended")
	assert_eq(main.run_state.end_reason, RunState.EndReason.HYPOXIA)
	assert_signal_emit_count(main, "run_ended", 1)


func test_after_the_end_nothing_spawns_bites_or_moves() -> void:
	_start_waves_now()
	_hand_tick(1)
	var b := _bacteria()[0]
	_hand_tick(1)
	for i in 30:
		b._physics_process(tick)
	assert_gt(b.velocity.length(), 1.0, "chasing before the end")
	_player().velocity = Vector3(3, 0, 0)
	_player().apply_damage(Player.MAX_HEALTH)
	assert_null(b.victim, "bacteria stop attacking")
	assert_eq(_player().velocity, Vector3.ZERO)
	_hand_tick(ceili(main.wave_director.spawn_interval * 3 / tick))
	assert_eq(_bacteria().size(), 1, "spawning stopped")
	for i in 60:
		b._physics_process(tick)
	assert_null(b.victim, "and stay stopped")
	assert_eq(b.velocity, Vector3.ZERO, "coasted to a halt, chasing nothing")
	assert_false(_player().is_physics_processing(), "the player stops responding")
	assert_false(_player().is_processing_unhandled_input(), "to the mouse too")
	assert_false(main.get_tree().paused, "the tree keeps running for the ride probe")


# --- run HUD, end screen and restart --------------------------------------------------------

func _hud() -> CanvasLayer:
	return main.get_node_or_null("RunHud")


func _end_screen() -> CanvasLayer:
	return main.get_node_or_null("EndScreen")


func _hud_text(row_name: String) -> String:
	return (main.get_node("RunHud/Panel/Rows/" + row_name) as Label).text


func _end_text(label_name: String) -> String:
	return (main.get_node("EndScreen/Center/Panel/Rows/" + label_name) as Label).text


## Swaps the reload for a counter: a real reload under GUT would replace the test runner's scene.
func _count_reloads() -> Array[int]:
	var reloads: Array[int] = [0]
	main.reload_scene = func() -> void: reloads[0] += 1
	return reloads


func _press_r() -> void:
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_R
		key.pressed = pressed
		main.get_viewport().push_input(key)


func test_main_has_the_run_hud_and_the_end_screen() -> void:
	assert_true(_hud() is RunHud, "RunHud")
	assert_true(_end_screen() is EndScreen, "EndScreen")


func test_hud_and_end_screen_draw_above_the_chamber_and_the_end_screen_above_the_hud() -> void:
	var environment: Environment = (main.get_node("LungArena/WorldEnvironment") as WorldEnvironment).environment
	assert_ne(environment.background_mode, Environment.BG_CANVAS, "no canvas layer is painted as the 3D backdrop")
	var player_hud := main.get_node("Player/Hud") as CanvasLayer
	assert_gt(_hud().layer, 0, "the run HUD draws over the 3D view")
	assert_gt(_end_screen().layer, _hud().layer, "the end screen covers the run HUD")
	assert_gt(_end_screen().layer, player_hud.layer, "and the crosshair")


func test_hud_shows_the_loop_live() -> void:
	_start_waves_now()
	_hand_tick(30)
	_player().apply_damage(10.0)
	main.oxygen.level = 42.5
	await wait_process_frames(1)
	assert_true(_hud().visible)
	assert_eq(_hud_text("Health"), "Health 90")
	assert_eq(_hud_text("Oxygen"), "Oxygen 43")
	assert_eq(_hud_text("Wave"), "Wave 1")
	assert_eq(_hud_text("Time"), "Time 0:00.5")
	var health_bar := main.get_node("RunHud/Panel/Rows/HealthBar") as ProgressBar
	assert_almost_eq(health_bar.get_as_ratio(), 0.9, 0.001)
	_player().apply_damage(20.0)
	_hand_tick(30)
	await wait_process_frames(1)
	assert_eq(_hud_text("Health"), "Health 70", "it follows the next hit")
	assert_eq(_hud_text("Time"), "Time 0:01.0", "and the clock")


## Colours the arena shows now: wall, wall grid, pillar, backdrop and haze.
func _arena_colours(arena: Node) -> Array[Color]:
	var wall := (arena.get_node("Sac/Chamber") as CSGSphere3D).material as ShaderMaterial
	var cover := (arena.get_node("Sac/PillarA") as CSGCylinder3D).material as ShaderMaterial
	var environment := (arena.get_node("WorldEnvironment") as WorldEnvironment).environment
	return [wall.get_shader_parameter("base_color"), wall.get_shader_parameter("line_color"),
		cover.get_shader_parameter("base_color"), environment.background_color, environment.fog_light_color]


func _view_loss() -> float:
	return (main.get_node("HypoxiaView/Screen").material as ShaderMaterial).get_shader_parameter("loss")


func test_the_lung_and_the_view_stay_as_they_were_while_the_oxygen_is_high() -> void:
	_hold_waves()
	var healthy := _arena_colours(main.get_node("LungArena"))
	main.oxygen.level = 80.0
	main._process(10.0)
	assert_eq(_arena_colours(main.get_node("LungArena")), healthy)
	assert_false((main.get_node("HypoxiaView") as CanvasLayer).visible, "no pass over the healthy view")


func test_the_lung_and_the_view_die_with_the_oxygen() -> void:
	_hold_waves()
	var before := _arena_colours(main.get_node("LungArena"))
	for level: float in [50.0, 5.0]:
		main.oxygen.level = level
		main._process(10.0)
		var now := _arena_colours(main.get_node("LungArena"))
		for i in now.size():
			assert_lt(now[i].get_luminance(), before[i].get_luminance(), "colour %d darker at %s" % [i, level])
			assert_lt(now[i].s, before[i].s, "colour %d greyer at %s" % [i, level])
		assert_eq(_view_loss(), Hypoxia.loss_at(level))
		before = now
	assert_true((main.get_node("HypoxiaView") as CanvasLayer).visible)


## Light the material adds to its outline now, whatever the lamps do.
func _outline_light(shape: CSGPrimitive3D) -> float:
	var material := shape.get("material") as ShaderMaterial
	return _shader_number(material, "edge_glow") * _shader_number(material, "loss")


## What the shader works with: the material's own value, or the default in the shader's code.
func _shader_number(material: ShaderMaterial, parameter: String) -> float:
	var own: Variant = material.get_shader_parameter(parameter)
	if own != null:
		return own
	var default := RegEx.create_from_string("uniform float %s\\b[^=;]*= ([0-9.]+);" % parameter)
	var found := default.search(material.shader.code)
	assert_not_null(found, "the shader has %s" % parameter)
	return float(found.get_string(1)) if found else 0.0


## A dying lung is dark enough to swim into a pillar unseen. The walls around it get no such light.
func test_everything_standing_in_the_chamber_gets_a_faint_outline_as_the_lung_dies() -> void:
	_hold_waves()
	var cover: Array[Node] = []
	for shape in main.get_node("LungArena/Sac").get_children():
		if shape.name.begins_with("Pillar") or shape.name.begins_with("Blob"):
			cover.append(shape)
	assert_eq(cover.size(), 6)
	var chamber := main.get_node("LungArena/Sac/Chamber") as CSGPrimitive3D
	var before := {}
	main._process(10.0)
	for shape: CSGPrimitive3D in cover:
		before[shape] = _outline_light(shape)
		assert_eq(before[shape], 0.0, "%s, healthy" % shape.name)
	for level: float in [50.0, 5.0]:
		main.oxygen.level = level
		main._process(10.0)
		for shape: CSGPrimitive3D in cover:
			var light := _outline_light(shape)
			assert_gt(light, before[shape], "%s at %s" % [shape.name, level])
			assert_lt(light, 0.15, "%s stays faint" % shape.name)
			before[shape] = light
		assert_eq(_outline_light(chamber), 0.0, "the wall at %s" % level)


## Nothing is drawn headless, so this reads the line that draws it: an outline that is missing, lit in
## a healthy lung or spread over the whole pillar passes every other test.
func test_the_outline_is_drawn_from_the_loss_and_only_where_the_surface_turns_away() -> void:
	var cover := main.get_node("LungArena/Sac/PillarA").get("material") as ShaderMaterial
	var light := RegEx.create_from_string("(?m)^\\s*EMISSION = (.+);").search(cover.shader.code)
	assert_not_null(light, "the shader draws light of its own")
	if light:
		for part: String in ["loss *", "edge_glow *", "dot(NORMAL, VIEW)"]:
			assert_string_contains(light.get_string(1), part)


func test_a_fresh_arena_is_healthy_again_after_one_died() -> void:
	var healthy := _arena_colours(autofree(load("res://scenes/lung_arena.tscn").instantiate()))
	main.oxygen.level = 5.0
	main._process(10.0)
	assert_ne(_arena_colours(main.get_node("LungArena")), healthy)
	assert_eq(_arena_colours(autofree(load("res://scenes/lung_arena.tscn").instantiate())), healthy)


func test_failing_sight_covers_the_view_but_not_the_crosshair_the_hud_or_a_click() -> void:
	var view := main.get_node("HypoxiaView") as CanvasLayer
	var screen := view.get_node("Screen") as Control
	assert_lt(view.layer, (main.get_node("Player/Hud") as CanvasLayer).layer, "under the crosshair")
	assert_lt(view.layer, _hud().layer, "under the HUD")
	assert_lt(view.layer, _end_screen().layer, "under the end screen")
	view.show()
	assert_eq(screen.get_rect(), screen.get_viewport_rect(), "the whole view")
	assert_eq(screen.mouse_filter, Control.MOUSE_FILTER_IGNORE)


## The view pass keeps the middle of the screen in colour, so living things still read there.
func test_bacteria_and_tissue_read_apart_from_the_dying_wall() -> void:
	main.oxygen.level = 5.0
	main._process(10.0)
	var keep := 1.0 - float((main.get_node("HypoxiaView/Screen").material as ShaderMaterial).get_shader_parameter("centre_drain"))
	var walls := _arena_colours(main.get_node("LungArena")).slice(0, 3)
	var cell: Node = autofree(load("res://scenes/bacterium.tscn").instantiate())
	var body := (cell.get_node("Visual/Cell/Body") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
	for colour: Color in [body.albedo_color, Bacterium.WARNING_COLOR, Tissue.ALIVE_COLOR]:
		for wall: Color in walls:
			var gap := Vector3(colour.r - wall.r, colour.g - wall.g, colour.b - wall.b).length() * keep
			assert_gt(gap, 0.25, "%s against %s" % [colour, wall])


func test_tissue_reads_apart_from_its_wall_at_any_health_and_oxygen() -> void:
	var tissue := main.get_node("Tissue").get_child(0) as Tissue
	var shown := (tissue.get_node("Visual") as MeshInstance3D).material_override as StandardMaterial3D
	for health: int in [150, 75, 30, 5, 0]:
		tissue.apply_damage(tissue.health_fraction() * 150.0 - health)
		for level: float in [100.0, 70.0, 45.0, 20.0, 5.0]:
			main.oxygen.level = level
			main._process(10.0)
			var wall := _arena_colours(main.get_node("LungArena"))[0]
			var tint := shown.albedo_color
			var gap := Vector3(tint.r - wall.r, tint.g - wall.g, tint.b - wall.b).length()
			assert_gt(gap, 0.25, "%d health at %d oxygen" % [health, level])


func test_hud_shows_the_dash_charges_live() -> void:
	_hold_waves()
	var lit := (main.get_node("RunHud/Panel/Rows/Stamina/Pip1") as Control).self_modulate
	_player().dash.try_start(Vector3.RIGHT)
	await wait_process_frames(1)
	var pips := ["Pip1", "Pip2", "Pip3"].map(
		func(n: String) -> Color: return (main.get_node("RunHud/Panel/Rows/Stamina/" + n) as Control).self_modulate)
	assert_eq(pips[0], lit, "two charges left")
	assert_eq(pips[1], lit)
	assert_ne(pips[2], lit, "the spent one goes dark")


func test_end_screen_is_hidden_during_the_run() -> void:
	_hold_waves()
	_hand_tick(30)
	await wait_process_frames(1)
	assert_false(_end_screen().visible)


func test_death_shows_the_end_screen_with_the_survival_time() -> void:
	_hold_waves()
	_hand_tick(30)
	_player().apply_damage(Player.MAX_HEALTH)
	assert_true(_end_screen().visible)
	assert_eq(_end_text("Reason"), "You died")
	assert_eq(_end_text("Time"), "0:00.5")
	await wait_process_frames(1)
	assert_true(_hud().visible, "the run HUD keeps its final values under the end screen")
	assert_eq(_hud_text("Health"), "Health 0")


func test_hypoxia_shows_the_end_screen_with_the_reason() -> void:
	_hold_waves()
	for t in _tissues():
		t.apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	main.oxygen.level = 0.01
	_hand_tick(2)
	assert_true(_end_screen().visible)
	assert_eq(_end_text("Reason"), "You ran out of oxygen")
	assert_eq(_end_text("Cause"), RunText.end_cause(RunState.EndReason.HYPOXIA, 1.0))
	assert_eq(_end_text("Tip"), RunText.end_tip(RunState.EndReason.HYPOXIA, 1.0, false, false))


func test_the_end_screen_knows_what_the_player_did_and_lost() -> void:
	_hold_waves()
	_tissues()[0].apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	_player().fired.emit(Vector3.ZERO, Vector3.FORWARD)
	_player().dashed.emit(Vector3.ZERO, Vector3.FORWARD)
	main._end(RunState.EndReason.HYPOXIA)
	assert_eq(_end_text("Cause"), RunText.end_cause(RunState.EndReason.HYPOXIA, 1.0 / 12.0))
	assert_eq(_end_text("Tip"), RunText.end_tip(RunState.EndReason.HYPOXIA, 1.0 / 12.0, true, true))


func test_the_end_screen_tells_shooting_from_dashing() -> void:
	_hold_waves()
	_player().fired.emit(Vector3.ZERO, Vector3.FORWARD)
	main._end(RunState.EndReason.HYPOXIA)
	assert_eq(_end_text("Tip"), RunText.end_tip(RunState.EndReason.HYPOXIA, 0.0, true, false))


func test_restart_reloads_the_running_scene_by_default() -> void:
	assert_eq(main.reload_scene, Callable(main.get_tree(), &"reload_current_scene"),
		"main.tscn or the ride probe around it starts over as a fresh launch")


func test_the_restart_button_reloads_the_scene() -> void:
	var reloads := _count_reloads()
	_player().apply_damage(Player.MAX_HEALTH)
	_end_screen()._process(EndScreen.RESTART_DELAY)
	(main.get_node("EndScreen/Center/Panel/Rows/Restart") as Button).pressed.emit()
	assert_eq(reloads[0], 1)


func test_r_reloads_the_scene_after_the_end_only() -> void:
	var reloads := _count_reloads()
	_press_r()
	assert_eq(reloads[0], 0, "R does nothing mid-run")
	_player().apply_damage(Player.MAX_HEALTH)
	_press_r()
	assert_eq(reloads[0], 0, "a reload pressed as the run ends does not skip its result")
	_end_screen()._process(EndScreen.RESTART_DELAY)
	_press_r()
	assert_eq(reloads[0], 1)


# --- shooting -------------------------------------------------------------------------------

func _spawn_camera() -> Camera3D:
	return main.get_node("Player/CameraPivot/Camera3D")


func test_shooting_a_bacterium_from_the_spawn_damages_it_and_shows_the_hit_marker() -> void:
	_hold_waves()
	await wait_physics_frames(4)
	var player := _player()
	var camera := _spawn_camera()
	var target: Bacterium = BACTERIUM.instantiate()
	target.position = camera.global_position + Vector3(1.5, -0.5, -9.0)
	main.get_node("Bacteria").add_child(target)  # not spawned by the loop, so it is never steered
	await wait_physics_frames(2)
	var aim_query := PhysicsRayQueryParameters3D.create(camera.global_position, target.global_position,
		CameraRig.AIM_MASK, [player.get_rid()])
	assert_eq(main.get_world_3d().direct_space_state.intersect_ray(aim_query).get("collider"), target,
		"nothing hides it from the spawn view")
	# The camera sits off the pivot, so re-aim from where the look put it until it settles.
	for i in 4:
		var dir := (target.global_position - camera.global_position).normalized()
		player.set_look(atan2(-dir.x, -dir.z), asin(dir.y))
		await wait_physics_frames(2)
	assert_lt(player.aim_point.distance_to(target.global_position), 1.0, "the crosshair is on it")
	var marker: Control = player.get_node("Hud/HitMarker")
	Input.action_press(&"fire")
	await wait_until(func() -> bool: return target.health.current < Bacterium.MAX_HEALTH, 3.0)
	Input.action_release(&"fire")
	assert_lt(target.health.current, Bacterium.MAX_HEALTH, "the shot hurt it")
	assert_true(marker.visible, "the HUD confirmed the hit")


func test_shots_fired_from_the_ceiling_while_looking_down_hit() -> void:
	# Swim up until the ceiling stops the player, where the arm would reach through it, then shoot.
	_hold_waves()
	await wait_physics_frames(4)
	var player := _player()
	var rig: CameraRig = player.get_node("CameraPivot")
	var hits: Array[Object] = []
	main.child_entered_tree.connect(func(n: Node) -> void:
		if n is Projectile:
			(n as Projectile).damaged.connect(func(c: Object, _amount: float) -> void: hits.append(c)))
	var up := PhysicsTestMotionParameters3D.new()
	up.motion = Vector3.UP * 60.0
	for pitch: float in [-0.3, -0.8]:
		for step in 8:
			var spawn := (main.get_node("LungArena/PlayerSpawn") as Marker3D).global_position
			up.from = Transform3D(Basis.IDENTITY, spawn)
			var stop := PhysicsTestMotionResult3D.new()
			assert_true(PhysicsServer3D.body_test_motion(player.get_rid(), up, stop))
			player.set_look(TAU * step / 8.0, pitch)
			player.place(spawn + stop.get_travel())
			var at := "yaw %d pitch %.1f" % [step * 45, pitch]
			var wall := _world_ray(player.global_position, rig.view_origin())
			assert_true(wall.is_empty(), "%s: the camera is on the player's side of the wall" % at)
			var target: Bacterium = BACTERIUM.instantiate()
			main.add_child(target)
			target.set_physics_process(false)
			target.global_position = rig.view_origin() + rig.view_forward() * 8.0
			hits.clear()
			Input.action_press(&"fire")
			await wait_physics_frames(2)
			Input.action_release(&"fire")
			await wait_physics_frames(12)
			assert_true(target in hits, "%s: the shot reaches what the crosshair is on" % at)
			target.free()
			await wait_physics_frames(2)


func test_hud_shows_the_ammo_live() -> void:
	_hold_waves()
	await wait_process_frames(1)
	assert_eq(_hud_text("Ammo/Count"), "20 / 20")
	_player().weapon.try_fire()
	await wait_process_frames(1)
	assert_eq(_hud_text("Ammo/Count"), "19 / 20")
	_player().weapon.try_reload()
	await wait_process_frames(1)
	assert_eq(_hud_text("Ammo/Count"), "Reloading")


## A real R: the key event reaches the end screen and the reload action reads as held.
func _press_r_everywhere() -> void:
	Input.action_press(&"reload")
	_press_r()
	await wait_physics_frames(2)
	Input.action_release(&"reload")
	await wait_physics_frames(1)


func test_r_reloads_mid_run_and_restarts_after_the_end_never_both() -> void:
	_hold_waves()
	var reloads := _count_reloads()
	_player().weapon.try_fire()
	await _press_r_everywhere()
	assert_true(_player().weapon.is_reloading(), "mid-run R reloads")
	assert_eq(reloads[0], 0, "and never restarts")
	_player().apply_damage(Player.MAX_HEALTH)
	_end_screen()._process(EndScreen.RESTART_DELAY)
	_player().weapon = Weapon.new()
	_player().weapon.try_fire()
	await _press_r_everywhere()
	assert_eq(reloads[0], 1, "after the end R restarts")
	assert_false(_player().weapon.is_reloading(), "and the player, input off, does not reload")
