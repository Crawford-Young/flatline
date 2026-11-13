extends GutTest
## SphereSpread: directions spread evenly over a whole sphere, so things placed along them cover
## every side of the chamber (top, bottom and all round) with no two crowded together.

const COUNT := 12
const ICOSAHEDRON_NEIGHBOUR_DEG := 63.43  ## nearest-neighbour angle of the ideal 12-point spread
const ICOSAHEDRON_COVER_DEG := 37.38  ## farthest any direction is from the ideal 12-point spread
const EPS := 0.0001


func _min_pair_angle(dirs: Array[Vector3]) -> float:
	var smallest := INF
	for i in dirs.size():
		for j in range(i + 1, dirs.size()):
			smallest = minf(smallest, dirs[i].angle_to(dirs[j]))
	return smallest


func _probe_directions(n: int) -> Array[Vector3]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var out: Array[Vector3] = []
	while out.size() < n:
		var p := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if p.length_squared() > 0.01 and p.length_squared() <= 1.0:
			out.append(p.normalized())
	return out


func test_gives_the_asked_count_of_unit_directions() -> void:
	var dirs := SphereSpread.directions(COUNT)
	assert_eq(dirs.size(), COUNT)
	for d in dirs:
		assert_almost_eq(d.length(), 1.0, EPS)


func test_no_count_gives_nothing() -> void:
	assert_eq(SphereSpread.directions(0).size(), 0)
	assert_eq(SphereSpread.directions(-3).size(), 0)


func test_no_two_directions_crowd_together() -> void:
	var smallest := rad_to_deg(_min_pair_angle(SphereSpread.directions(COUNT)))
	assert_gt(smallest, ICOSAHEDRON_NEIGHBOUR_DEG * 0.75, "nearest pair %.1f deg apart" % smallest)


func test_every_side_of_the_sphere_is_near_one() -> void:
	var dirs := SphereSpread.directions(COUNT)
	var worst := 0.0
	for probe in _probe_directions(2000):
		var nearest := INF
		for d in dirs:
			nearest = minf(nearest, probe.angle_to(d))
		worst = maxf(worst, nearest)
	assert_lt(rad_to_deg(worst), ICOSAHEDRON_COVER_DEG * 1.25, "no bare patch wider than %.1f deg" % rad_to_deg(worst))


func test_balanced_round_the_centre() -> void:
	var sum := Vector3.ZERO
	var above := 0
	var below := 0
	for d in SphereSpread.directions(COUNT):
		sum += d
		if d.y > 0.0:
			above += 1
		elif d.y < 0.0:
			below += 1
	assert_lt(sum.length() / COUNT, 0.05, "no side favoured")
	assert_eq(above, COUNT / 2)
	assert_eq(below, COUNT / 2)


func test_a_turn_rotates_the_whole_spread() -> void:
	var turn := Basis.from_euler(Vector3(0.3, 1.1, -0.4))
	var plain := SphereSpread.directions(COUNT)
	var turned := SphereSpread.directions(COUNT, turn)
	assert_eq(turned.size(), COUNT)
	for i in COUNT:
		assert_almost_eq(turned[i], turn * plain[i], Vector3.ONE * EPS)


func test_is_deterministic() -> void:
	assert_eq(SphereSpread.directions(COUNT), SphereSpread.directions(COUNT))
