class_name Player
extends CharacterBody3D
## The white blood cell. Reads input and the mouse look, builds the wish direction, and lets
## SwimMotion (or Dash while a dash is active) own the velocity; fires Weapon-gated projectiles at the point under the crosshair.

signal fired(origin: Vector3, direction: Vector3)
signal dashed(origin: Vector3, direction: Vector3)

const PROJECTILE := preload("res://scenes/projectile.tscn")
const MOUSE_SENSITIVITY := 0.0025  ## radians per pixel of mouse motion
const AIM_DISTANCE := 500.0  ## far point used when nothing is under the crosshair
const SHOULDER_CLEARANCE := 0.3  ## gap kept between the arm origin and a wall on the right (arm sphere radius 0.25)
const AIM_MASK := 0xFFFFFFFF  ## every layer: walls now, enemies on their own layer later

var swim := SwimMotion.new()
var weapon := Weapon.new()
var dash := Dash.new()
var wish_dir := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var aim_point := Vector3.ZERO  ## world point under the crosshair, refreshed every physics tick
var _dash_was_down := false
var _shoulder_reach := 0.0  ## the scene's right-shoulder offset of the spring arm origin

@onready var _body: Node3D = $Body
@onready var _weapon_arm: Node3D = $Body/WeaponArm
@onready var _muzzle: Marker3D = $Body/WeaponArm/Muzzle
@onready var _pivot: Node3D = $CameraPivot
@onready var _arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var _camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D


func _ready() -> void:
	_arm.add_excluded_object(get_rid())
	_shoulder_reach = _arm.position.x
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var look := SwimControls.look(yaw, pitch, (event as InputEventMouseMotion).relative, MOUSE_SENSITIVITY)
		set_look(look.x, look.y)


func _physics_process(delta: float) -> void:
	wish_dir = SwimControls.wish_direction(yaw, pitch,
		Input.get_axis(&"swim_back", &"swim_forward"),
		Input.get_axis(&"swim_left", &"swim_right"),
		Input.get_axis(&"swim_down", &"swim_up"))
	dash.tick(delta)
	var dash_down := Input.is_action_pressed(&"dash")
	# Edge detected here, not with Input.is_action_just_pressed: hand-ticked tests never advance its frame.
	if dash_down and not _dash_was_down:
		_try_dash()
	_dash_was_down = dash_down
	if dash.is_active():
		velocity = dash.velocity()
	else:
		velocity = swim.step(velocity, wish_dir, delta)
	move_and_slide()
	update_shoulder()
	_update_aim()
	weapon.tick(delta)
	if Input.is_action_pressed(&"fire") and weapon.try_fire():
		_fire()


func set_look(new_yaw: float, new_pitch: float) -> void:
	yaw = new_yaw
	pitch = new_pitch
	_pivot.rotation = Vector3(pitch, yaw, 0.0)
	_body.rotation.y = yaw  # the visor and chest core mark the front


## Slides the spring arm origin out to the right shoulder, shortened so it never starts inside a wall on the right
## (a cast that starts inside geometry reports no hit and would put the camera outside the arena).
func update_shoulder() -> void:
	var from := _pivot.global_position
	var to := from + _pivot.global_basis.x * (_shoulder_reach + SHOULDER_CLEARANCE)
	var query := PhysicsRayQueryParameters3D.create(from, to, _arm.collision_mask, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var reach := _shoulder_reach
	if not hit.is_empty():
		reach = clampf(from.distance_to(hit.position) - SHOULDER_CLEARANCE, 0.0, _shoulder_reach)
	_arm.position.x = reach


## Dashes along the wish direction, or the full view forward (yaw and pitch) when not swimming.
func _try_dash() -> void:
	var direction := wish_dir
	if direction == Vector3.ZERO:
		direction = SwimControls.wish_direction(yaw, pitch, 1.0, 0.0, 0.0)
	if dash.try_start(direction):
		dashed.emit(global_position, direction)


func _fire() -> void:
	var origin := _muzzle.global_position
	var direction := SwimControls.arm_direction(origin, aim_point, -_camera.global_basis.z)
	var shot: Node3D = PROJECTILE.instantiate()
	shot.setup(origin, direction, weapon.projectile_speed, weapon.damage, get_rid())
	get_parent().add_child(shot)
	fired.emit(origin, direction)


## Refreshes aim_point and points the weapon arm at it (or along the view when it is too close or behind).
func _update_aim() -> void:
	var view_forward := -_camera.global_basis.z
	aim_point = _crosshair_point(view_forward)
	var direction := SwimControls.arm_direction(_weapon_arm.global_position, aim_point, view_forward)
	var up := Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP
	_weapon_arm.global_basis = Basis.looking_at(direction, up)


## World point under the screen-centre crosshair: the camera's forward ray hit, else a far point.
func _crosshair_point(view_forward: Vector3) -> Vector3:
	var from := _camera.global_position
	var to := from + view_forward * AIM_DISTANCE
	var query := PhysicsRayQueryParameters3D.create(from, to, AIM_MASK, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return to if hit.is_empty() else hit.position
