class_name ChaseSteering
extends RefCounted
## Free-swimming chase in 3D (no gravity, no floor): heads straight for a target, easing in across
## an arrive band to hold at hold_distance, plus a push away from neighbours nearer than spacing so
## a crowd spreads round its target instead of stacking. The push is capped at separation_weight of
## the speed, so with a weight below 1 a crowd can slow a chase but never stop it.

## Closer than this (m) a direction is undefined: a neighbour is ignored. Also the slack on the
## hold boundary, so a target exactly hold_distance away (in float32 Vector3 maths) is held.
const MIN_DISTANCE := 0.0001
## Cosine of the angle to a wall's inward normal (45 degrees) under which a swim counts as head-on.
const HEAD_ON := 0.7071
## m/s along a wall below which it has no way of its own yet.
const MIN_DRIFT := 0.1

## Top speed (m/s).
var speed: float
## Distance from the target (m) it stops closing in at.
var hold_distance: float
## Distance beyond hold_distance (m) over which the closing speed ramps from 0 to speed.
var arrive_band: float
## Neighbours nearer than this (m) push it away, harder the closer they are.
var spacing: float
## Strongest push as a fraction of speed.
var separation_weight: float


func _init(top_speed: float, hold: float, band: float, neighbour_spacing: float, push_weight: float) -> void:
	speed = top_speed
	hold_distance = hold
	arrive_band = band
	spacing = neighbour_spacing
	separation_weight = push_weight


func chase(from: Vector3, target: Vector3) -> Vector3:
	var to := target - from
	var distance := to.length()
	if distance <= maxf(hold_distance, 0.0) + MIN_DISTANCE:
		return Vector3.ZERO
	var ramp := 1.0
	if arrive_band > 0.0:
		ramp = clampf((distance - hold_distance) / arrive_band, 0.0, 1.0)
	return to / distance * speed * ramp


## Sum of pushes straight away from each neighbour inside spacing, each scaled 1 at contact down
## to 0 at spacing; at most unit length.
func separation(from: Vector3, neighbours: Array[Vector3]) -> Vector3:
	var push := Vector3.ZERO
	for neighbour in neighbours:
		var away := from - neighbour
		var distance := away.length()
		if distance < MIN_DISTANCE or distance >= spacing:
			continue
		push += away / distance * (1.0 - distance / spacing)
	return push.limit_length(1.0)


func velocity(from: Vector3, target: Vector3, neighbours: Array[Vector3]) -> Vector3:
	var push := separation(from, neighbours) * speed * separation_weight
	return (chase(from, target) + push).limit_length(speed)


## The steering for something pressed against a wall with outward `normal`: along the wall at full
## steering speed. Swimming fairly straight into it, it keeps the way it already drifts: sliding
## toward the target alone would come to rest on the spot nearest to it. Only the level part of that way
## counts, since the pillars stand upright: up and down one there is no way round.
func round_wall(steer: Vector3, drift: Vector3, normal: Vector3) -> Vector3:
	var into := -steer.normalized().dot(normal)
	if into <= 0.0:
		return steer
	if into <= HEAD_ON:
		return steer.slide(normal).normalized() * steer.length()
	var level := Vector3(1.0, 0.0, 1.0)
	for way: Vector3 in [(drift.slide(normal) * level).slide(normal), (steer.slide(normal) * level).slide(normal)]:
		if way.length() > MIN_DRIFT:
			return way.normalized() * steer.length()
	return normal.cross(Vector3.RIGHT if absf(normal.y) > 0.9 else Vector3.UP).normalized() * steer.length()
