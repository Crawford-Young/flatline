extends GutTest


func test_returns_requested_count() -> void:
	assert_eq(MoteField.scatter(250, 10.0, 7).size(), 250)


func test_every_point_lies_inside_the_radius() -> void:
	for p in MoteField.scatter(500, 12.0, 3):
		assert_lte(p.length(), 12.0)


func test_same_seed_gives_same_field() -> void:
	assert_eq(MoteField.scatter(64, 5.0, 42), MoteField.scatter(64, 5.0, 42))


func test_different_seeds_differ() -> void:
	assert_ne(MoteField.scatter(64, 5.0, 1), MoteField.scatter(64, 5.0, 2))


func test_fills_the_volume_not_just_the_centre() -> void:
	# Uniform in volume: about 1 - 0.5^3 = 87.5% of points sit in the outer half of the radius.
	var outer := 0
	var points := MoteField.scatter(2000, 10.0, 11)
	for p in points:
		if p.length() > 5.0:
			outer += 1
	assert_between(float(outer) / points.size(), 0.8, 0.95)


func test_zero_count_is_empty() -> void:
	assert_eq(MoteField.scatter(0, 10.0, 1).size(), 0)
