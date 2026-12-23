extends GutTest
## SwimBlend: how much of each clip the player's body shows, read off the swim as the upright
## body sees it (x right, y up, -z the way it faces).

const TICK := 1.0 / 60.0
const EPS := 0.00001
const LONG := 5.0  ## s; every ease is over well before this

var blend: SwimBlend


func before_each() -> void:
	blend = SwimBlend.new()
	blend.max_speed = 5.0


func _swim(velocity: Vector3, seconds: float, dashing := false) -> void:
	for i in roundi(seconds / TICK):
		blend.tick(velocity, dashing, TICK)


func _weight(clip: StringName) -> float:
	return blend.weights()[SwimBlend.CLIPS.find(clip)]


func _total() -> float:
	var total := 0.0
	for weight in blend.weights():
		total += weight
	return total


func test_starts_idle() -> void:
	assert_eq(blend.weights().size(), SwimBlend.CLIPS.size(), "one weight per clip")
	assert_eq(_weight(&"idle"), 1.0)
	assert_eq(blend.tempo(), 1.0)


func test_top_speed_along_each_axis_shows_only_that_clip() -> void:
	var clips := {
		Vector3.FORWARD: &"swim_forward", Vector3.BACK: &"swim_back", Vector3.LEFT: &"swim_left",
		Vector3.RIGHT: &"swim_right", Vector3.UP: &"swim_up", Vector3.DOWN: &"swim_down"}
	for way: Vector3 in clips:
		_swim(way * 5.0, LONG)
		assert_almost_eq(_weight(clips[way]), 1.0, EPS, "%s along %s" % [clips[way], way])


func test_a_diagonal_mixes_its_clips_by_direction() -> void:
	_swim(Vector3(5.0, 0.0, -5.0), LONG)
	assert_almost_eq(_weight(&"swim_forward"), 0.5, EPS)
	assert_almost_eq(_weight(&"swim_right"), 0.5, EPS)
	_swim(Vector3(-5.0, 5.0, 5.0), LONG)
	assert_almost_eq(_weight(&"swim_back"), 1.0 / 3.0, EPS)
	assert_almost_eq(_weight(&"swim_left"), 1.0 / 3.0, EPS)
	assert_almost_eq(_weight(&"swim_up"), 1.0 / 3.0, EPS)
	_swim(Vector3(1.0, 0.0, -4.5), LONG)
	assert_gt(_weight(&"swim_forward"), 0.9, "mostly the way it goes")
	assert_gt(_weight(&"swim_right"), 0.0)


func test_a_slow_drift_keeps_part_of_the_idle() -> void:
	_swim(Vector3.FORWARD * 5.0 * SwimBlend.FULL_SWIM / 2.0, LONG)
	assert_almost_eq(_weight(&"swim_forward"), 0.5, EPS)
	assert_almost_eq(_weight(&"idle"), 0.5, EPS)
	_swim(Vector3.FORWARD * 5.0 * SwimBlend.FULL_SWIM, LONG)
	assert_almost_eq(_weight(&"idle"), 0.0, EPS, "a full kick from here up")


func test_a_dash_shows_the_dash_then_hands_back_to_the_swim() -> void:
	_swim(Vector3.LEFT * 18.0, 0.1, true)
	assert_gt(_weight(&"dash"), 0.8, "there early in the burst")
	_swim(Vector3.LEFT * 18.0, LONG, true)
	assert_almost_eq(_weight(&"dash"), 1.0, EPS)
	_swim(Vector3.LEFT * 5.0, 0.1)
	assert_between(_weight(&"dash"), 0.2, 0.7, "it lets go more slowly than it came")
	_swim(Vector3.LEFT * 5.0, LONG)
	assert_almost_eq(_weight(&"dash"), 0.0, EPS)
	assert_almost_eq(_weight(&"swim_left"), 1.0, EPS)


func test_stopping_eases_back_to_exactly_idle() -> void:
	_swim(Vector3(2.0, 3.0, -4.0), 1.0, true)
	_swim(Vector3.ZERO, TICK)
	assert_lt(_weight(&"idle"), 0.5, "not at once")
	_swim(Vector3.ZERO, LONG)
	assert_eq(_weight(&"idle"), 1.0)
	assert_eq(blend.tempo(), 1.0)


func test_a_flip_goes_through_the_idle_and_never_mixes_opposite_clips() -> void:
	_swim(Vector3.FORWARD * 5.0, LONG)
	var most_idle := 0.0
	for i in 120:
		blend.tick(Vector3.BACK * 5.0, false, TICK)
		assert_eq(minf(_weight(&"swim_forward"), _weight(&"swim_back")), 0.0, "tick %d: two opposite kicks would freeze the legs" % i)
		most_idle = maxf(most_idle, _weight(&"idle"))
	assert_gt(most_idle, 0.6)
	assert_almost_eq(_weight(&"swim_back"), 1.0, 0.001)


func test_weights_sum_to_one_and_never_pop() -> void:
	seed(3)
	var motion := SwimMotion.new()
	blend.max_speed = motion.max_speed
	var velocity := Vector3.ZERO
	var wish := Vector3.ZERO
	var before := blend.weights()
	var worst := {false: 0.0, true: 0.0}
	for i in 3000:
		if i % 25 == 0:
			wish = Vector3(randi_range(-1, 1), randi_range(-1, 1), randi_range(-1, 1))
		var dashing := i % 200 < 14
		velocity = wish.normalized() * 18.0 if dashing else motion.step(velocity, wish, TICK)
		blend.tick(velocity, dashing, TICK)
		var now := blend.weights()
		for k in now.size():
			worst[dashing] = maxf(worst[dashing], absf(now[k] - before[k]))
			if now[k] < 0.0 or now[k] > 1.0 + EPS:
				fail_test("%s is %f on tick %d" % [SwimBlend.CLIPS[k], now[k], i])
		if absf(_total() - 1.0) > EPS:
			fail_test("tick %d sums to %f" % [i, _total()])
		before = now
	gut.p("largest change of a weight in one tick: %s" % worst)
	assert_between(worst[false], 0.01, 0.25, "swimming")
	assert_between(worst[true], 0.01, 0.45, "a dash from rest is meant to be a snap, but takes several frames")


func test_the_kick_quickens_with_speed_up_to_the_top_speed() -> void:
	_swim(Vector3.FORWARD * 2.5, LONG)
	assert_almost_eq(blend.tempo(), (1.0 + SwimBlend.TOP_TEMPO) / 2.0, EPS, "halfway at half speed")
	_swim(Vector3.UP * 5.0, LONG)
	assert_almost_eq(blend.tempo(), SwimBlend.TOP_TEMPO, EPS)
	_swim(Vector3.UP * 18.0, LONG, true)
	assert_almost_eq(blend.tempo(), SwimBlend.TOP_TEMPO, EPS, "no faster in a dash")
	assert_gt(SwimBlend.TOP_TEMPO, 1.0)


func test_the_result_does_not_depend_on_the_frame_rate() -> void:
	var coarse := SwimBlend.new()
	coarse.max_speed = 5.0
	coarse.tick(Vector3(3.0, 0.0, -2.0), true, 0.2)
	for i in 20:
		blend.tick(Vector3(3.0, 0.0, -2.0), true, 0.01)
	for k in SwimBlend.CLIPS.size():
		assert_almost_eq(blend.weights()[k], coarse.weights()[k], 0.0001, SwimBlend.CLIPS[k])


func test_no_time_changes_nothing() -> void:
	blend.tick(Vector3.FORWARD * 5.0, true, 0.0)
	blend.tick(Vector3.FORWARD * 5.0, true, -1.0)
	assert_eq(_weight(&"idle"), 1.0)


func test_a_top_speed_of_zero_does_not_divide_by_zero() -> void:
	blend.max_speed = 0.0
	_swim(Vector3.FORWARD, LONG)
	assert_almost_eq(_weight(&"swim_forward"), 1.0, EPS)
	assert_almost_eq(_total(), 1.0, EPS)
