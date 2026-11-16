extends GutTest
## RunHud: health and oxygen (number and bar), dash stamina pips, wave and elapsed time. It shows exactly what it is
## fed, stays legible over the dark chamber, keeps clear of the crosshair and never eats a click.
## Scene test: smoke-level plus presence; there is no coverage gate on visual scenes.

const RUN_HUD_PATH := "res://scenes/run_hud.tscn"
const CROSSHAIR_REACH := 16.0  ## px round the screen centre: the crosshair (9) and the hit marker (15)

var hud: CanvasLayer


func before_each() -> void:
	hud = (load(RUN_HUD_PATH) as PackedScene).instantiate()
	add_child_autofree(hud)


func _row(row_name: String) -> Control:
	return hud.get_node_or_null("Panel/Rows/" + row_name)


func _label(row_name: String) -> Label:
	return _row(row_name) as Label


func _bar(row_name: String) -> ProgressBar:
	return _row(row_name) as ProgressBar


func test_every_readout_is_there_and_shown() -> void:
	for row_name in ["Health", "Oxygen", "Stamina/Dash", "Ammo/Title", "Ammo/Count", "Wave", "Time"]:
		assert_not_null(_label(row_name), "%s is a label" % row_name)
		if _label(row_name) != null:
			assert_true(_label(row_name).is_visible_in_tree(), "%s is shown" % row_name)
	for row_name in ["HealthBar", "OxygenBar"]:
		assert_not_null(_bar(row_name), "%s is a bar" % row_name)
		if _bar(row_name) != null:
			assert_true(_bar(row_name).is_visible_in_tree(), "%s is shown" % row_name)


func test_shows_the_state_it_is_fed() -> void:
	hud.show_run(73.0, 100.0, 42.5, 100.0, 3, 75.25, 2, 3)
	assert_eq(_label("Health").text, "Health 73")
	assert_eq(_label("Oxygen").text, "Oxygen 43")
	assert_eq(_label("Wave").text, "Wave 3")
	assert_eq(_label("Time").text, "Time 1:15.2")


func test_bars_fill_with_their_share() -> void:
	hud.show_run(73.0, 100.0, 42.5, 100.0, 3, 75.25, 2, 3)
	assert_almost_eq(_bar("HealthBar").get_as_ratio(), 0.73, 0.001)
	assert_almost_eq(_bar("OxygenBar").get_as_ratio(), 0.425, 0.001)
	hud.show_run(30.0, 60.0, 100.0, 100.0, 1, 0.0, 3, 3)
	assert_almost_eq(_bar("HealthBar").get_as_ratio(), 0.5, 0.001, "the bar follows the max it is given")
	assert_almost_eq(_bar("OxygenBar").get_as_ratio(), 1.0, 0.001)


func _pip(n: int) -> Control:
	return _row("Stamina/Pip%d" % n)


func test_three_stamina_pips_sit_under_oxygen_inside_the_panel() -> void:
	var row := _row("Stamina")
	assert_not_null(row, "the stamina row")
	if row == null:
		return
	assert_eq(row.get_index(), _row("OxygenBar").get_index() + 1, "next to health and oxygen")
	var panel := hud.get_node("Panel") as Control
	for n in [1, 2, 3]:
		var pip := _pip(n)
		assert_not_null(pip, "pip %d" % n)
		if pip == null:
			continue
		assert_true(pip.is_visible_in_tree(), "pip %d is shown" % n)
		assert_true(panel.is_ancestor_of(pip), "pip %d draws after (over) the panel backdrop" % n)
		assert_gt(pip.custom_minimum_size.x, 0.0, "pip %d has a size" % n)
		assert_gt(pip.custom_minimum_size.y, 0.0, "pip %d has a size" % n)
	assert_null(_pip(4), "three pips, one per charge")


func test_one_pip_lights_per_charge() -> void:
	hud.show_run(100.0, 100.0, 100.0, 100.0, 1, 0.0, 3, 3)
	var lit := _pip(1).self_modulate
	hud.show_run(100.0, 100.0, 100.0, 100.0, 1, 0.0, 0, 3)
	var dim := _pip(1).self_modulate
	assert_gt(lit.get_luminance(), dim.get_luminance() + 0.3, "a full pip reads clearly brighter than an empty one")
	hud.show_run(100.0, 100.0, 100.0, 100.0, 1, 0.0, 2, 3)
	assert_eq(_pip(1).self_modulate, lit, "charge 1")
	assert_eq(_pip(2).self_modulate, lit, "charge 2")
	assert_eq(_pip(3).self_modulate, dim, "the spent charge")
	hud.show_run(100.0, 100.0, 100.0, 100.0, 1, 0.0, 0, 3)
	for n in [1, 2, 3]:
		assert_eq(_pip(n).self_modulate, dim, "pip %d empty" % n)


func test_pips_beyond_the_maximum_are_hidden() -> void:
	hud.show_run(100.0, 100.0, 100.0, 100.0, 1, 0.0, 1, 2)
	assert_true(_pip(2).visible)
	assert_false(_pip(3).visible, "a two-charge stamina shows two pips")


func test_numbers_read_as_text_without_a_percentage_overlay() -> void:
	for row_name in ["HealthBar", "OxygenBar"]:
		assert_false(_bar(row_name).show_percentage, "%s: the number is in the label above it" % row_name)


func test_text_is_light_with_a_dark_outline_on_a_dark_panel() -> void:
	for row_name in ["Health", "Oxygen", "Stamina/Dash", "Ammo/Title", "Ammo/Count", "Wave", "Time"]:
		var label := _label(row_name)
		assert_gt(label.get_theme_color("font_color").get_luminance(), 0.9, "%s is near-white" % row_name)
		assert_gt(label.get_theme_constant("outline_size"), 0, "%s has an outline" % row_name)
		assert_lt(label.get_theme_color("font_outline_color").get_luminance(), 0.1, "%s outline is dark" % row_name)
	var panel := hud.get_node("Panel") as PanelContainer
	var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
	assert_not_null(style, "the panel paints a flat backdrop")
	if style != null:
		assert_lt(style.bg_color.get_luminance(), 0.1, "the backdrop is dark")
		assert_gte(style.bg_color.a, 0.5, "and dense enough to read over a lit tissue dome")


func test_never_eats_a_click() -> void:
	var controls := hud.find_children("*", "Control", true, false)
	assert_gt(controls.size(), 0)
	for c in controls:
		assert_eq((c as Control).mouse_filter, Control.MOUSE_FILTER_IGNORE,
			"%s lets the click through to recapture the cursor" % c.name)


## Laid out in a viewport the size of the game window (the headless root viewport is 64 px).
func test_keeps_clear_of_the_crosshair() -> void:
	var window := SubViewport.new()
	window.size = Vector2i(ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))
	add_child_autofree(window)
	hud.reparent(window)
	hud.get_node("Panel").queue_sort()
	await wait_process_frames(2)  # containers lay out deferred
	var panel := hud.get_node("Panel") as Control
	assert_eq(panel.get_viewport_rect().size, Vector2(window.size), "laid out at the window size")
	var centre := panel.get_viewport_rect().size / 2.0
	var crosshair := Rect2(centre - Vector2.ONE * CROSSHAIR_REACH, Vector2.ONE * CROSSHAIR_REACH * 2.0)
	assert_gt(panel.get_global_rect().size.x, 0.0, "the panel has laid out")
	assert_false(panel.get_global_rect().intersects(crosshair), "the panel is off the screen centre")


func test_the_ammo_row_sits_under_the_dash_row_and_shows_rounds_or_the_reload() -> void:
	assert_eq(_row("Ammo").get_index(), _row("Stamina").get_index() + 1, "in the panel, under Dash")
	assert_eq(_label("Ammo/Title").text, "Ammo")
	var bar := _bar("Ammo/ReloadBar")
	hud.show_ammo(13, 20, false, 0.0)
	assert_eq(_label("Ammo/Count").text, "13 / 20")
	assert_false(bar.visible, "no reload bar between reloads")
	hud.show_ammo(0, 20, true, 0.25)
	assert_eq(_label("Ammo/Count").text, "Reloading")
	assert_true(bar.is_visible_in_tree(), "the reload shows its progress")
	assert_almost_eq(bar.get_as_ratio(), 0.25, 0.001)
	assert_false(bar.show_percentage)
	hud.show_ammo(20, 20, false, 0.0)
	assert_eq(_label("Ammo/Count").text, "20 / 20")
	assert_false(bar.visible)
