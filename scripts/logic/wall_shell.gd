class_name WallShell
extends RefCounted
## Turns a triangle surface into solid convex pieces, one behind each triangle. A bare triangle mesh
## lets a ray that runs exactly along a shared edge slip through; here every piece reaches a little
## across its edges in front, so neighbours overlap at every seam.

## m each edge is pushed outward in its own plane, across the seam. At an outside corner that sticks out into
## open water and stops grazing shots, so no more than it takes: 0.0002 let some rays through again.
const SEAM_OVERLAP := 0.001
const MIN_DOUBLE_AREA := 0.000001  ## m^2 (twice the area) below this a triangle has no usable normal
const WELD := 0.001  ## m grid on which corners count as shared


## Hull points per triangle: both ends of each edge pushed outward (six), then the back corners (three),
## which neighbours share. `faces` holds three points per triangle, clockwise seen
## from the open side.
static func pieces(faces: PackedVector3Array, thickness: float) -> Array[PackedVector3Array]:
	var leans := _corner_normals(faces)
	var made: Array[PackedVector3Array] = []
	for i in range(0, faces.size(), 3):
		if _double_area_normal(faces, i).length() < MIN_DOUBLE_AREA:
			continue
		var normal := _double_area_normal(faces, i).normalized()
		var front := PackedVector3Array()
		var back := PackedVector3Array()
		for k in 3:
			var from := faces[i + k]
			var to := faces[i + (k + 1) % 3]
			var outward := normal.cross(to - from).normalized()
			for corner: Vector3 in [from, to]:
				front.append(corner + outward * SEAM_OVERLAP)
			back.append(from - leans[_key(from)].normalized() * thickness)
		made.append(front + back)
	return made


## Sum of the unit normals of the triangles meeting at each corner, each weighted by its angle there,
## so how a flat face happens to be cut up does not tilt the result.
static func _corner_normals(faces: PackedVector3Array) -> Dictionary[Vector3, Vector3]:
	var sums: Dictionary[Vector3, Vector3] = {}
	for i in range(0, faces.size(), 3):
		var normal := _double_area_normal(faces, i)
		if normal.length() < MIN_DOUBLE_AREA:
			continue
		for k in 3:
			var corner := faces[i + k]
			var angle := (faces[i + (k + 1) % 3] - corner).angle_to(faces[i + (k + 2) % 3] - corner)
			var key := _key(corner)
			sums[key] = sums.get(key, Vector3.ZERO) + normal.normalized() * angle
	return sums


## Points to the open side; its length is twice the triangle's area.
static func _double_area_normal(faces: PackedVector3Array, i: int) -> Vector3:
	return (faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i])


static func _key(point: Vector3) -> Vector3:
	return point.snappedf(WELD)
