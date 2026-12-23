extends GutTest
## How far gone the lung looks as the oxygen falls: the steps, their easing, and the drained colours.

const WALL := Color(0.62, 0.32, 0.36)

var hypoxia: Hypoxia


func before_each() -> void:
	hypoxia = Hypoxia.new()


func test_a_healthy_lung_shows_no_loss() -> void:
	assert_eq(hypoxia.loss, 0.0)
	assert_eq(Hypoxia.loss_at(Oxygen.MAX_LEVEL), 0.0)
	assert_eq(Hypoxia.loss_at(75.1), 0.0)


func test_each_level_takes_one_more_equal_step() -> void:
	assert_eq(Hypoxia.loss_at(75.0), 0.25)
	assert_eq(Hypoxia.loss_at(50.1), 0.25, "nothing changes between two levels")
	assert_eq(Hypoxia.loss_at(50.0), 0.5)
	assert_eq(Hypoxia.loss_at(25.0), 0.75)
	assert_eq(Hypoxia.loss_at(10.0), 1.0)
	assert_eq(Hypoxia.loss_at(0.0), 1.0)


func test_one_step_takes_the_step_time_to_show() -> void:
	hypoxia.tick(Hypoxia.STEP_TIME / 2.0, 75.0)
	assert_almost_eq(hypoxia.loss, 0.125, 0.0001)
	hypoxia.tick(Hypoxia.STEP_TIME / 2.0, 75.0)
	assert_almost_eq(hypoxia.loss, 0.25, 0.0001)
	hypoxia.tick(10.0, 75.0)
	assert_almost_eq(hypoxia.loss, 0.25, 0.0001, "and it holds there")


func test_it_eases_back_when_the_oxygen_recovers() -> void:
	hypoxia.tick(10.0, 0.0)
	assert_eq(hypoxia.loss, 1.0)
	hypoxia.tick(Hypoxia.STEP_TIME, 100.0)
	assert_almost_eq(hypoxia.loss, 0.75, 0.0001)


func test_a_negative_tick_changes_nothing() -> void:
	hypoxia.tick(-1.0, 0.0)
	assert_eq(hypoxia.loss, 0.0)


func test_a_colour_keeps_its_healthy_value_without_loss() -> void:
	assert_eq(Hypoxia.drained(WALL, 0.0), WALL)


func test_every_step_is_clearly_darker_and_greyer_than_the_one_before() -> void:
	for i in Hypoxia.STEP_LEVELS.size():
		var before := Hypoxia.drained(WALL, Hypoxia.loss_at(Hypoxia.STEP_LEVELS[i] + 0.1))
		var after := Hypoxia.drained(WALL, Hypoxia.loss_at(Hypoxia.STEP_LEVELS[i]))
		assert_lt(after.get_luminance(), before.get_luminance() * 0.95, "darker at %s" % Hypoxia.STEP_LEVELS[i])
		assert_lt(after.s, before.s * 0.85, "greyer at %s" % Hypoxia.STEP_LEVELS[i])


func test_the_dying_chamber_is_dim_but_not_black() -> void:
	var dying := Hypoxia.drained(WALL, 1.0)
	assert_between(dying.get_luminance() / WALL.get_luminance(), 0.3, 0.6, "the walls still show")
	assert_lt(dying.s, 0.1, "almost no colour left")
	assert_eq(Hypoxia.drained(Color(1, 0, 0, 0.5), 1.0).a, 0.5, "alpha is left alone")
