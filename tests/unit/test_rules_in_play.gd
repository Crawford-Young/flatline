extends GutTest
## main.tscn under each rule set: today's play as they always have, the other two heal tissue at a clearing and
## send the next wave on a timer, and the third marks the tissue being bitten.

const MAIN := preload("res://scenes/main.tscn")
const WINDOW := Vector2i(1280, 720)

var main: Node3D
var healed: Array[int] = []


func after_each() -> void:
	RuleSet.chosen = RuleSet.TODAY


func _play(rules: String) -> void:
	FirstRun.over = true  # test_opening_guide has the first run
	RuleSet.chosen = rules
	main = MAIN.instantiate()
	var window := SubViewport.new()
	window.size = WINDOW
	add_child_autofree(window)
	window.add_child(main)
	main.set_physics_process(false)
	healed.clear()
	main.tissue_healed.connect(func(unit: int) -> void: healed.append(unit))


func _tissue(unit: int) -> Tissue:
	return main.get_node("Tissue/Tissue%d" % unit)


## The whole first wave has come out, and its last bacterium dies.
func _clear_a_wave() -> void:
	main.wave_director.tick(1000.0)
	for i in main.wave_director.enemies_alive:
		main.wave_director.notify_enemy_killed()


## Three dead and one hurt.
func _hurt_tissue() -> void:
	for unit in [2, 5, 7]:
		_tissue(unit).apply_damage(150.0)
	_tissue(9).apply_damage(40.0)


func test_today_nothing_heals_no_timer_runs_and_nothing_is_marked() -> void:
	_play("now")
	_hurt_tissue()
	_clear_a_wave()
	assert_eq(healed, [] as Array[int])
	assert_eq(main.tissue_field.living_indices().size(), 9)
	assert_eq(main.tissue_field.health_of(9).current, 110.0)
	assert_eq(main.wave_director.wave_limit, 0.0)
	assert_null(main.get_node_or_null("BiteMarks"))


func test_today_a_wave_left_alive_brings_no_other() -> void:
	_play("now")
	main.wave_director.tick(1000.0)
	for i in 100:
		main.wave_director.tick(100.0)
	assert_eq(main.wave_number(), 1)


func test_clearing_a_wave_heals_the_worst_hurt_and_shows_it() -> void:
	for rules: String in ["heal", "mark"]:
		_play(rules)
		var alive: Vector3 = _tissue(2).get_node("Visual").scale
		_hurt_tissue()
		_clear_a_wave()
		assert_eq(healed.size(), RuleSet.SETS[rules].heals)
		for unit in healed:
			assert_has([2, 5, 7], unit, "dead ones first")
			assert_eq(main.tissue_field.health_of(unit).current, 150.0)
			assert_eq(_tissue(unit).get_node("Visual").scale, alive, "it stands up again")


func test_nothing_heals_after_the_run_has_ended() -> void:
	_play("heal")
	_hurt_tissue()
	main.run_state.end(RunState.EndReason.HYPOXIA)
	_clear_a_wave()
	assert_eq(healed, [] as Array[int])


func test_a_clearing_with_no_tissue_hurt_heals_nothing() -> void:
	_play("heal")
	_clear_a_wave()
	assert_eq(healed, [] as Array[int])


func test_the_next_wave_comes_on_the_timer() -> void:
	_play("heal")
	main.wave_director.tick(1000.0)
	main.wave_director.tick(RuleSet.SETS.heal.wave_limit)
	assert_eq(main.wave_number(), 2)
	assert_eq(healed, [] as Array[int], "without a clearing nothing heals")


func test_only_the_third_marks_bites() -> void:
	_play("heal")
	assert_null(main.get_node_or_null("BiteMarks"))
	_play("mark")
	assert_not_null(main.get_node_or_null("BiteMarks"))


func _marks() -> BiteMarks:
	return main.get_node("BiteMarks")


## Turns the camera itself: the rig would take frames to follow.
func _look_at(place: Vector3) -> Camera3D:
	var camera := Camera3D.new()
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # like the game's own
	main.add_child(camera)
	camera.look_at_from_position(Vector3.ZERO, place, Vector3.UP if absf(place.normalized().y) < 0.9 else Vector3.RIGHT)
	camera.make_current()
	return camera


func test_a_bitten_unit_in_view_gets_a_ring_round_it() -> void:
	_play("mark")
	_look_at(_tissue(3).global_position)
	assert_eq(_marks().marks(), [] as Array[Dictionary])
	_tissue(3).apply_damage(10.0)
	var marks := _marks().marks()
	assert_eq(marks.size(), 1)
	assert_eq(marks[0].unit, 3)
	assert_almost_eq(marks[0].at, Vector2(WINDOW) / 2.0, Vector2.ONE)
	assert_between(marks[0].ring, BiteMarks.RING_MIN, 100.0)


func test_a_bitten_unit_out_of_view_gets_an_arrow_on_its_side() -> void:
	_play("mark")
	var place := _tissue(3).global_position
	for turn: float in [100.0, -100.0]:
		var camera := _look_at(place)
		camera.rotate_object_local(Vector3.UP, deg_to_rad(turn))
		_tissue(3).apply_damage(10.0)
		var mark := _marks().marks()[0]
		assert_false(mark.has("ring"))
		assert_almost_eq(mark.turn, Vector2(signf(turn), 0.0), Vector2.ONE * 0.01, "turned left, it lies to the right")
		assert_almost_eq(mark.at, Vector2(WINDOW) / 2.0 + mark.turn * BiteMarks.ARROW_REACH * WINDOW.y, Vector2.ONE)


func test_an_arrow_points_down_to_what_lies_below() -> void:
	_play("mark")
	for turn: float in [100.0, -100.0]:
		var camera := _look_at(_tissue(3).global_position)
		camera.rotate_object_local(Vector3.RIGHT, deg_to_rad(turn))
		_tissue(3).apply_damage(10.0)
		assert_almost_eq(_marks().marks()[0].turn, Vector2(0.0, signf(turn)), Vector2.ONE * 0.01, "turned up, it lies below")


func test_a_mark_goes_when_the_biting_stops_or_the_unit_dies() -> void:
	_play("mark")
	_look_at(_tissue(3).global_position)
	_tissue(3).apply_damage(10.0)
	_marks()._physics_process(BiteWatch.HOLD + 0.1)
	assert_eq(_marks().marks(), [] as Array[Dictionary])
	_tissue(3).apply_damage(10.0)
	_tissue(3).apply_damage(150.0)
	assert_eq(_marks().marks(), [] as Array[Dictionary])


func test_the_marks_lie_under_the_hud_and_ignore_the_mouse() -> void:
	_play("mark")
	assert_lt(_marks().layer, (main.get_node("RunHud") as CanvasLayer).layer)
	assert_eq((_marks().get_node("Canvas") as Control).mouse_filter, Control.MOUSE_FILTER_IGNORE)


func _rule_label() -> RuleLabel:
	var shown := RuleLabel.new()
	shown.watch(main)
	main.get_parent().add_child(shown)
	return shown


func test_the_label_names_todays_rules_and_nothing_else() -> void:
	_play("now")
	assert_eq(_rule_label().label.text, "Rules: Today's rules")


func test_the_label_counts_down_and_tells_of_a_healing_for_a_while() -> void:
	_play("heal")
	var shown := _rule_label()
	assert_eq(shown.label.text, "Rules: Healing\nNext wave in 2 s")
	_hurt_tissue()
	_clear_a_wave()
	shown._process(0.0)
	assert_eq(shown.label.text, "Rules: Healing\nNext wave in 4 s\nAll bacteria dead: %d tissue units healed"
		% RuleSet.SETS.heal.heals)
	shown._process(RuleLabel.NOTICE_TIME)
	assert_eq(shown.label.text, "Rules: Healing\nNext wave in 4 s")
	main.run_state.end(RunState.EndReason.HYPOXIA)
	shown._process(0.0)
	assert_eq(shown.label.text, "Rules: Healing")
