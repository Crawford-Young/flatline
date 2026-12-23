extends GutTest
## Splitting a surface into solid convex pieces that reach across every seam in front.

const THICKNESS := 0.5
const TOLERANCE := 0.0001


## Two triangles forming a 1 m square on z = 0, facing +z (Godot winding: clockwise from the front).
func _square() -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0),
		Vector3(0, 0, 0), Vector3(1, 1, 0), Vector3(1, 0, 0)])


## The square's lower half plus a wall standing on the edge x = 0, facing +x: an inside corner.
func _corner() -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0),
		Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)])


func test_one_piece_per_triangle_with_six_points_in_front_and_three_behind() -> void:
	var pieces := WallShell.pieces(_square(), THICKNESS)
	assert_eq(pieces.size(), 2)
	for piece in pieces:
		assert_eq(piece.size(), 9)


func test_the_front_stays_in_the_triangle_plane_and_reaches_across_every_edge() -> void:
	var faces := _square()
	var pieces := WallShell.pieces(faces, THICKNESS)
	for i in pieces.size():
		_check_reach(faces, i, pieces[i].slice(0, 6), 0.0, WallShell.SEAM_OVERLAP)


func test_the_back_lies_a_thickness_behind_the_triangle() -> void:
	var faces := _square()
	var pieces := WallShell.pieces(faces, THICKNESS)
	for i in pieces.size():
		for k in 3:
			assert_almost_eq(pieces[i][6 + k], faces[i * 3 + k] + Vector3.FORWARD * THICKNESS, Vector3.ONE * TOLERANCE)


## Points come in pairs, one pair per edge: both lie on depth `z` and `reach` outside that edge.
func _check_reach(faces: PackedVector3Array, i: int, points: PackedVector3Array, z: float, reach: float) -> void:
	var middle := (faces[i * 3] + faces[i * 3 + 1] + faces[i * 3 + 2]) / 3.0
	for k in 3:
		var from := faces[i * 3 + k]
		var to := faces[i * 3 + (k + 1) % 3]
		var outward := (to - from).cross(Vector3.BACK).normalized()
		if outward.dot(middle - from) > 0.0:
			outward = -outward
		for point: Vector3 in [points[k * 2], points[k * 2 + 1]]:
			assert_almost_eq(point.z, z, TOLERANCE)
			assert_almost_eq((point - from).dot(outward), reach, TOLERANCE)


func test_an_inside_corner_is_filled_behind_its_edge() -> void:
	# Straight slabs would leave the diagonal behind the corner open; both pieces lean into it.
	for piece in WallShell.pieces(_corner(), THICKNESS):
		assert_lt(piece[6].x, 0.0)
		assert_lt(piece[6].z, 0.0)


func test_pieces_round_an_outside_corner_stick_out_too_little_to_stop_a_shot() -> void:
	# The square's lower half and a wall going back from its edge x = 0, as at a pillar's edges.
	var faces := PackedVector3Array([
		Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0),
		Vector3(0, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)])
	for piece in WallShell.pieces(faces, THICKNESS):
		for point in piece:
			assert_lt(maxf(point.z, -point.x), 0.0015, "%s is in open water" % point)


func test_a_triangle_without_area_makes_no_piece() -> void:
	var flat := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.RIGHT * 2.0])
	assert_eq(WallShell.pieces(flat, THICKNESS).size(), 0)
	assert_eq(WallShell.pieces(PackedVector3Array(), THICKNESS).size(), 0)
