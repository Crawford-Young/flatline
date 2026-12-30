extends GutTest
## RunText: the words and numbers the run HUD and the end screen show.


func test_clock_is_minutes_seconds_and_tenths() -> void:
	assert_eq(RunText.clock(0.0), "0:00.0")
	assert_eq(RunText.clock(75.25), "1:15.2")
	assert_eq(RunText.clock(60.0), "1:00.0")
	assert_eq(RunText.clock(600.0), "10:00.0")


func test_clock_never_shows_a_tenth_not_yet_reached() -> void:
	assert_eq(RunText.clock(59.99), "0:59.9", "no rounding up into the next minute")
	assert_eq(RunText.clock(0.09), "0:00.0")


func test_clock_survives_float_drift_just_under_a_tenth() -> void:
	assert_eq(RunText.clock(2.3), "0:02.3", "2.3 * 10 is 22.999... in floats")
	var thirty_ticks := 0.0
	for i in 30:
		thirty_ticks += 1.0 / 60.0
	assert_eq(RunText.clock(thirty_ticks), "0:00.5")


func test_clock_counts_minutes_past_the_hour() -> void:
	assert_eq(RunText.clock(3599.9), "59:59.9")
	assert_eq(RunText.clock(3600.0), "60:00.0")


func test_clock_clamps_negative_time_to_zero() -> void:
	assert_eq(RunText.clock(-3.0), "0:00.0")


func test_points_round_up_so_zero_means_gone() -> void:
	assert_eq(RunText.points(100.0), "100")
	assert_eq(RunText.points(73.2), "74")
	assert_eq(RunText.points(0.01), "1", "a trace left still reads as some")
	assert_eq(RunText.points(0.0), "0")
	assert_eq(RunText.points(-5.0), "0")


func test_hud_lines() -> void:
	assert_eq(RunText.health(90.0), "Health 90")
	assert_eq(RunText.oxygen(42.5), "Oxygen 43")
	assert_eq(RunText.wave(3), "Wave 3")
	assert_eq(RunText.wave(0), "Wave 0", "before the first wave")
	assert_eq(RunText.time(75.25), "Time 1:15.2")


func test_ammo_is_rounds_left_of_the_magazine() -> void:
	assert_eq(RunText.ammo(13, 20, false), "13 / 20")
	assert_eq(RunText.ammo(0, 20, false), "0 / 20")


func test_ammo_names_a_running_reload_instead_of_the_rounds() -> void:
	assert_eq(RunText.ammo(0, 20, true), "Reloading")
	assert_eq(RunText.ammo(7, 20, true), "Reloading", "a manual reload with rounds left")


func test_end_reason_in_plain_words() -> void:
	assert_eq(RunText.end_reason(RunState.EndReason.PLAYER_DEAD), "You died")
	assert_eq(RunText.end_reason(RunState.EndReason.HYPOXIA), "You ran out of oxygen")
	assert_eq(RunText.end_reason(RunState.EndReason.NONE), "", "no reason while the run goes on")


func test_the_cause_in_plain_words() -> void:
	assert_eq(RunText.end_cause(RunState.EndReason.HYPOXIA, 0.756),
		"Bacteria ate 75% of the lung tissue, and the tissue makes your oxygen.")
	assert_eq(RunText.end_cause(RunState.EndReason.PLAYER_DEAD, 0.4), "Bacteria bit you until your health was gone.")
	assert_eq(RunText.end_cause(RunState.EndReason.PLAYER_DEAD, 1.0),
		"Bacteria ate all of the lung tissue, then came for you.")
	assert_eq(RunText.end_cause(RunState.EndReason.NONE, 0.5), "")


func test_one_thing_to_try_next_time() -> void:
	var hypoxia := RunState.EndReason.HYPOXIA
	var dead := RunState.EndReason.PLAYER_DEAD
	assert_string_contains(RunText.end_tip(hypoxia, 0.6, true, true), "tissue being eaten first")
	assert_string_contains(RunText.end_tip(hypoxia, 0.6, true, false), "dash (Left Shift)")
	assert_string_contains(RunText.end_tip(dead, 0.2, true, true), "amber")
	assert_eq(RunText.end_tip(dead, 1.0, true, true), RunText.end_tip(hypoxia, 1.0, true, true),
		"whoever lost all the tissue first lost the run there")
	for reason: RunState.EndReason in [hypoxia, dead]:
		assert_string_contains(RunText.end_tip(reason, 0.5, false, false), "left mouse", "who never shot starts there")
	assert_eq(RunText.end_tip(RunState.EndReason.NONE, 0.5, true, true), "")


func test_every_line_of_the_opening_has_words_and_names_its_key() -> void:
	for step: Opening.Step in Opening.SHOWN:
		assert_ne(RunText.opening(step), "", Opening.Step.find_key(step))
	assert_eq(RunText.opening(Opening.Step.NONE), "")
	for pair: Array in [[Opening.Step.SWIM, "W A S D"], [Opening.Step.SWIM, "Space"], [Opening.Step.SWIM, "Ctrl"],
			[Opening.Step.DASH, "Left Shift"], [Opening.Step.SHOOT, "left mouse"], [Opening.Step.RELOAD, "with R."]]:
		assert_string_contains(RunText.opening(pair[0]), pair[1])
	assert_string_contains(RunText.OPENING_SKIP, "H")


func test_the_opening_says_what_you_are_what_you_protect_and_why_oxygen_falls() -> void:
	assert_string_contains(RunText.opening(Opening.Step.GOAL), "You are a white blood cell")
	assert_string_contains(RunText.opening(Opening.Step.GOAL), "Keep the bacteria off the lung tissue")
	assert_string_contains(RunText.opening(Opening.Step.OXYGEN), "Your oxygen is falling: too much tissue has been eaten")


func test_the_first_bite_says_that_oxygen_ends_the_run() -> void:
	assert_string_contains(RunText.opening(Opening.Step.TISSUE), "Tissue makes your oxygen")
	assert_string_contains(RunText.opening(Opening.Step.TISSUE), "When the oxygen is gone, the run is over")
