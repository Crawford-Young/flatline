class_name Player
extends CharacterBody3D
## The white blood cell. Reads input and the mouse look, builds the wish direction, and lets
## SwimMotion (or Dash while a dash is active) own the velocity (a dash's exit speed carries into
## SwimMotion, which bleeds it into a glide); dashes spend Dash's stamina charges; fires Weapon-gated projectiles at the point under the crosshair.
## Every shot spends a Weapon round (R reloads; the emptying shot reloads by itself), flashes the muzzle,
## kicks the view and snaps the arm model back (ArmKick); a shot that damages something shows the hit marker.
## The kick is visual only: it tilts the Camera3D on its CameraMount, and the aim reads the unkicked mount.
## The camera pivot trails the head (CameraFollow) in the physics tick, before the aim reads the view, so
## the shots go where the lagged picture's crosshair is, at point-blank range too (SwimControls.shot_origin); mouse look turns the pivot instantly.
## MotionFeel widens the FOV with speed, rolls the Camera3D into a strafe and banks the Body model.
## Enemies hurt it through apply_damage; `died` fires once when its Health runs out.

signal fired(origin: Vector3, direction: Vector3)
signal dashed(origin: Vector3, direction: Vector3)
## A reload began: manual from the reload key, else the shot that emptied the magazine.
signal reload_started(manual: bool)
signal died

const PROJECTILE := preload("res://scenes/projectile.tscn")
const MOUSE_SENSITIVITY := 0.0025  ## radians per pixel of mouse motion
const AIM_DISTANCE := 500.0  ## far point used when nothing is under the crosshair
## gap kept between a wall and the arm origin on the right, or the trailing pivot behind (arm sphere radius 0.25)
const SHOULDER_CLEARANCE := 0.3
const AIM_MASK := 0xFFFFFFFF  ## every layer: the world and the enemy layer (the camera arm sees the world only)
const MAX_HEALTH := 100.0  ## hit points

var health := Health.new(MAX_HEALTH)
var swim := SwimMotion.new()
var weapon := Weapon.new()
var dash := Dash.new()
var camera_kick := CameraKick.new()
var arm_kick := ArmKick.new()
var camera_follow := CameraFollow.new()
var motion_feel := MotionFeel.new()
var wish_dir := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var aim_point := Vector3.ZERO  ## world point under the crosshair, refreshed every physics tick
var _dash_was_down := false
var _reload_was_down := false
var _shoulder_reach := 0.0  ## the scene's right-shoulder offset of the spring arm origin
var _head := Vector3.ZERO  ## the scene's pivot offset: where the camera pivot rests on the player

@onready var _body: Node3D = $Body
@onready var _weapon_arm: Node3D = $Body/WeaponArm
@onready var _muzzle: Marker3D = $Body/WeaponArm/Muzzle
@onready var _kickback: Node3D = $Body/WeaponArm/Kickback  ## the arm and gun model: kicked, never aimed from
@onready var _pivot: Node3D = $CameraPivot
@onready var _arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var _view: Node3D = $CameraPivot/SpringArm3D/CameraMount  ## unkicked view: the aim reads this
@onready var _camera: Camera3D = $CameraPivot/SpringArm3D/CameraMount/Camera3D  ## renders, kicked
@onready var _muzzle_flash: MuzzleFlash = $Body/WeaponArm/Muzzle/MuzzleFlash
@onready var _hit_marker: HitMarker = $Hud/HitMarker


func _ready() -> void:
	_arm.add_excluded_object(get_rid())
	_shoulder_reach = _arm.position.x
	_head = _pivot.position
	motion_feel.max_speed = swim.max_speed
	motion_feel.dash_speed = dash.speed
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var look := SwimControls.look(yaw, pitch, (event as InputEventMouseMotion).relative, MOUSE_SENSITIVITY)
		set_look(look.x, look.y)


## The kick decays per rendered frame so the recovery is smooth at any frame rate.
func _process(delta: float) -> void:
	camera_kick.tick(delta)
	arm_kick.tick(delta)
	_show_kick()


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
	_follow_view(delta)
	_show_motion(delta)
	update_shoulder()
	_update_aim()
	weapon.tick(delta)
	var reload_down := Input.is_action_pressed(&"reload")
	if reload_down and not _reload_was_down and weapon.try_reload():
		reload_started.emit(true)
	_reload_was_down = reload_down
	if Input.is_action_pressed(&"fire") and weapon.try_fire():
		_fire()
		if weapon.is_reloading():
			reload_started.emit(false)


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


## Trails the camera pivot behind the head. It runs in the physics tick before the aim reads the view,
## so the crosshair ray, the weapon arm and the shots use the same lagged view the frame shows. A trail
## that would cross a wall is pulled back toward the head, so the arm never starts inside one.
func _follow_view(delta: float) -> void:
	var head := global_transform * _head
	var at := camera_follow.step(head, delta)
	var query := PhysicsRayQueryParameters3D.create(head, at, _arm.collision_mask, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		at = head + (at - head).normalized() * maxf(head.distance_to(hit.position) - SHOULDER_CLEARANCE, 0.0)
		camera_follow.snap(at)
	_pivot.global_position = at


## Eases the speed FOV, the strafe roll and the body bank from the velocity in view space. The roll
## turns only the rendering camera, about its lens axis, so the screen centre stays on the aim ray; the
## bank lands before _update_aim re-points the weapon arm, so the arm and muzzle match the picture.
func _show_motion(delta: float) -> void:
	motion_feel.tick(_pivot.global_basis.inverse() * velocity, delta)
	_camera.fov = motion_feel.fov
	_camera.rotation.z = -motion_feel.roll  # a negative z turn tips the top to the right
	_body.rotation.x = -motion_feel.bank.y  # a negative x turn tips the top forward (-Z)
	_body.rotation.z = -motion_feel.bank.x


## Emits died once, on the killing blow; what follows a death is up to whoever listens.
func apply_damage(amount: float, _direction := Vector3.ZERO) -> void:
	if health.damage(amount):
		died.emit()


## Ends its response for good: no more motion, shots or mouse look. The tree keeps running.
func stop() -> void:
	velocity = Vector3.ZERO
	set_physics_process(false)
	set_process_unhandled_input(false)


## Dashes along the wish direction, or the full view forward (yaw and pitch) when not swimming.
func _try_dash() -> void:
	var direction := wish_dir
	if direction == Vector3.ZERO:
		direction = SwimControls.wish_direction(yaw, pitch, 1.0, 0.0, 0.0)
	if dash.try_start(direction):
		dashed.emit(global_position, direction)


func _fire() -> void:
	var view_forward := -_view.global_basis.z
	var origin := SwimControls.shot_origin(_muzzle.global_position, aim_point, _view.global_position, view_forward)
	var direction := SwimControls.arm_direction(origin, aim_point, view_forward)
	var shot: Projectile = PROJECTILE.instantiate()
	shot.setup(origin, direction, weapon.projectile_speed, weapon.damage, get_rid())
	shot.damaged.connect(_on_shot_damaged)
	get_parent().add_child(shot)
	_muzzle_flash.flash()
	camera_kick.kick()
	arm_kick.kick()
	_show_kick()
	fired.emit(origin, direction)


## Tilts only the rendering camera and slides back only the arm model and the flash; the mount, the
## WeaponArm and its Muzzle, and so the aim and the shots, stay put.
func _show_kick() -> void:
	_camera.rotation.x = camera_kick.angle
	_kickback.position.z = arm_kick.offset
	_muzzle_flash.position.z = arm_kick.offset


func _on_shot_damaged(_collider: Object, _amount: float) -> void:
	_hit_marker.show_hit()


## Refreshes aim_point and points the weapon arm at it (or along the view when it is too close or behind).
func _update_aim() -> void:
	var view_forward := -_view.global_basis.z
	aim_point = _crosshair_point(view_forward)
	var direction := SwimControls.arm_direction(_weapon_arm.global_position, aim_point, view_forward)
	var up := Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP
	_weapon_arm.global_basis = Basis.looking_at(direction, up)


## World point under the screen-centre crosshair: the unkicked view's forward ray hit, else a far point.
func _crosshair_point(view_forward: Vector3) -> Vector3:
	var from := _view.global_position
	var to := from + view_forward * AIM_DISTANCE
	var query := PhysicsRayQueryParameters3D.create(from, to, AIM_MASK, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return to if hit.is_empty() else hit.position
