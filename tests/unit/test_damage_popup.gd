extends GutTest
## DamagePopup: a floating damage number rises about 1 m (easing out) and fades over 0.6 s.

const EPS := 0.0001

var popup: DamagePopup


func before_each() -> void:
	popup = DamagePopup.new()


func test_starts_at_the_hit_fully_shown() -> void:
	assert_eq(DamagePopup.DURATION, 0.6)
	assert_eq(DamagePopup.RISE, 1.0)
	assert_eq(popup.height(), 0.0)
	assert_eq(popup.alpha(), 1.0)
	assert_false(popup.is_done())


func test_rises_fast_then_slows_while_it_fades() -> void:
	popup.tick(0.3)
	assert_almost_eq(popup.height(), 0.75, EPS, "half the time, three quarters of the rise")
	assert_almost_eq(popup.alpha(), 0.5, EPS)
	popup.tick(0.3)
	assert_almost_eq(popup.height(), 1.0, EPS)
	assert_eq(popup.alpha(), 0.0)
	assert_true(popup.is_done())
