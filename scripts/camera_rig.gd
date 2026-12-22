class_name CameraRig
extends Node3D
## The over-the-shoulder camera. The player places it once per rendered frame with advance().
## This node is the pivot: it trails the head and holds the look. The Camera3D below it adds the
## shoulder and arm offset, and the kick and roll that only the picture shows, never the aim.

const CHEST := Vector3(0.0, 0.5, 0.0)  ## the wall sweeps start here, clear inside the player's own capsule
const HEAD := Vector3(0.0, 0.8, 0.0)  ## where the pivot rests
const SHOULDER := 0.55  ## m to the right of the pivot
const ARM := 2.6  ## m behind the shoulder
const BALL_RADIUS := 0.25  ## m the camera keeps from walls; its near-plane corners are 0.22 m out
const SPARE := 0.01  ## m; see _sweep
const STEP := 0.2  ## m between the checks of a sweep; under BALL_RADIUS, so none can pass through a wall
const HALVINGS := 6  ## of the step that met a wall: stops within 4 mm of it
const WALL_MASK := 1  ## the arena; enemies never move the camera
const AIM_MASK := 0xFFFFFFFF  ## the crosshair also lands on enemies
const AIM_DISTANCE := 500.0  ## m to the far point used when nothing is under the crosshair
const KICK_ANGLE := deg_to_rad(1.8)  ## rad up per shot
const MAX_KICK := deg_to_rad(6.0)

var yaw := 0.0
var pitch := 0.0
var follow := CameraFollow.new()
var feel := MotionFeel.new()
var aim_ignores: Array[RID] = []  ## bodies the crosshair ray passes through: the player's own

var _recoil := Recoil.new(KICK_ANGLE, MAX_KICK)
var _ball := SphereShape3D.new()

@onready var _camera: Camera3D = $Camera3D


## Takes effect in the next frame drawn; until then a shot still goes where the last one pointed.
func set_look(new_yaw: float, new_pitch: float) -> void:
	yaw = new_yaw
	pitch = new_pitch


func kick() -> void:
	_recoil.kick()


## Drops the trail: the next frame has the pivot on a body at `body`.
func snap(body: Vector3) -> void:
	follow.snap(body + HEAD)


## Places the camera for a frame that draws the player's body at `body`.
func advance(body: Vector3, velocity: Vector3, delta: float) -> void:
	var look := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	var head := _sweep(body + CHEST, body + HEAD, 3)
	var trail := follow.step(head, delta)
	var pivot := _sweep(head, trail, 2)
	if pivot != trail:
		follow.snap(pivot)
	var shoulder := _sweep(pivot, pivot + look.x * SHOULDER, 1)
	var eye := _sweep(shoulder, shoulder + look.z * ARM, 0)
	feel.tick(velocity * look, delta)  # vector * basis: into view space
	_recoil.tick(delta)
	global_transform = Transform3D(look, pivot)
	_camera.position = (eye - pivot) * look
	_camera.rotation = Vector3(_recoil.offset, 0.0, -feel.roll)  # a negative z turn tips the top to the right
	_camera.fov = feel.fov


func view_origin() -> Vector3:
	return _camera.global_position


## Without the kick; the roll is about this axis, so it is the screen centre at rest.
func view_forward() -> Vector3:
	return -global_basis.z


func crosshair_point() -> Vector3:
	var from := view_origin()
	var to := from + view_forward() * AIM_DISTANCE
	var query := PhysicsRayQueryParameters3D.create(from, to, AIM_MASK, aim_ignores)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return to if hit.is_empty() else hit.position


## How far toward `to` the ball gets before a wall. It goes in short steps and checks each one: one long
## cast can miss a wall it grazes, and ignores any wall it starts on. So every leg starts where the last
## was found clear, and its ball is SPARE smaller, to run along the wall that stopped the last.
func _sweep(from: Vector3, to: Vector3, legs_after: int) -> Vector3:
	_ball.radius = BALL_RADIUS + SPARE * legs_after
	var steps := ceili(from.distance_to(to) / STEP)
	var clear := 0.0
	for i in steps:
		var next := (i + 1.0) / steps
		if _hits_wall(from.lerp(to, next)):
			for halving in HALVINGS:
				var middle := (clear + next) / 2.0
				if _hits_wall(from.lerp(to, middle)):
					next = middle
				else:
					clear = middle
			return from.lerp(to, clear)
		clear = next
	return to


func _hits_wall(at: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _ball
	query.transform.origin = at
	query.collision_mask = WALL_MASK
	return not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
