class_name Player
extends CharacterBody3D
## The white blood cell. A physics tick swims, dashes and fires; a rendered frame poses the camera
## and the body where the engine draws the player between ticks. A shot starts from that drawn pose,
## so it goes where the crosshair on screen was.

signal fired(origin: Vector3, direction: Vector3)
signal dashed(origin: Vector3, direction: Vector3)
signal reload_started(manual: bool)  ## manual: the reload key, else the shot that emptied the magazine
signal died

const PROJECTILE := preload("res://scenes/projectile.tscn")
const MOUSE_SENSITIVITY := 0.0025  ## radians per pixel of mouse motion
const MAX_HEALTH := 100.0  ## hit points
const RETURN_TIME := 0.25  ## s after the window comes back in which a press on the trigger is the click that did it
const SHOT_WALLS := 1 | 1 << 3  ## the arena, as bodies meet it and as rays do

var health := Health.new(MAX_HEALTH)
var swim := SwimMotion.new()
var weapon := Weapon.new()
var dash := Dash.new()
var wish_dir := Vector3.ZERO
var aim_point := Vector3.ZERO  ## world point under the crosshair
var yaw: float:
	get: return _rig.yaw
var pitch: float:
	get: return _rig.pitch

var _dash_was_down := false
var _reload_was_down := false
## Pressed since the last tick, even if let go again: a tap can be shorter than a slow frame.
var _tapped: Dictionary[StringName, bool] = {&"dash": false, &"reload": false, &"fire": false}
var _trigger_spent := false  ## the held press took the cursor or the window back, or was cut short, so it must not fire
var _away := false  ## another window has the focus; the click that comes back can arrive before the focus does
var _return_left := 0.0  ## s

@onready var _rig: CameraRig = $CameraPivot
@onready var _model: PlayerModel = $Body
@onready var _shoulder: Node3D = $Body/WeaponArm
@onready var _hit_marker: HitMarker = $Hud/HitMarker


func _ready() -> void:
	_rig.aim_ignores = [get_rid()]
	_rig.feel.max_speed = swim.max_speed
	_rig.feel.dash_speed = dash.speed
	_model.knight.blend.max_speed = swim.max_speed
	place(global_position)
	_dash_was_down = Input.is_action_pressed(&"dash")  # held since the run before: no press of this run
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Moves the player there at once: nothing is drawn sliding or trailing from the old spot.
func place(at: Vector3) -> void:
	global_position = at
	reset_physics_interpolation()
	_rig.snap(at)
	_pose(at, 0.0)


func set_look(new_yaw: float, new_pitch: float) -> void:
	_rig.set_look(new_yaw, new_pitch)


## Emits died once, on the killing blow; what follows a death is up to whoever listens.
func apply_damage(amount: float, _direction := Vector3.ZERO) -> void:
	if health.damage(amount):
		died.emit()


## Ends its response for good: no more motion, shots or mouse look. Frames are still drawn, so the
## camera and body settle from the last swim.
func stop() -> void:
	velocity = Vector3.ZERO
	set_physics_process(false)
	set_process_unhandled_input(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_away = true
		_trigger_spent = true
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_away = false
		_return_left = RETURN_TIME


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_trigger_spent = true
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_trigger_spent = true
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var look := SwimControls.look(yaw, pitch, (event as InputEventMouseMotion).relative, MOUSE_SENSITIVITY)
		set_look(look.x, look.y)
	else:
		_note_press(event)


func _note_press(event: InputEvent) -> void:
	for action in _tapped:
		if event.is_action_pressed(action):
			_tapped[action] = true
	if event.is_action_pressed(&"fire"):
		_trigger_spent = _away or _return_left > 0.0


## Whether the action was pressed since the last call, given whether it was down then.
func _was_pressed(action: StringName, was_down: bool) -> bool:
	var tapped := _tapped[action]
	_tapped[action] = false
	return tapped or (Input.is_action_pressed(action) and not was_down)


func _physics_process(delta: float) -> void:
	wish_dir = SwimControls.wish_direction(yaw, pitch,
		Input.get_axis(&"swim_back", &"swim_forward"),
		Input.get_axis(&"swim_left", &"swim_right"),
		Input.get_axis(&"swim_down", &"swim_up"))
	_move(delta)
	_use_weapon(delta)


func _move(delta: float) -> void:
	dash.tick(delta)
	if _was_pressed(&"dash", _dash_was_down):
		_try_dash()
	_dash_was_down = Input.is_action_pressed(&"dash")
	velocity = dash.velocity() if dash.is_active() else swim.step(velocity, wish_dir, delta)
	move_and_slide()


## Along the wish direction, or the view when not swimming.
func _try_dash() -> void:
	var direction := wish_dir
	if direction == Vector3.ZERO:
		direction = SwimControls.wish_direction(yaw, pitch, 1.0, 0.0, 0.0)
	if dash.try_start(direction):
		dashed.emit(global_position, direction)


func _use_weapon(delta: float) -> void:
	weapon.tick(delta)
	_return_left = maxf(_return_left - delta, 0.0)
	if _was_pressed(&"reload", _reload_was_down) and weapon.try_reload():
		reload_started.emit(true)
	_reload_was_down = Input.is_action_pressed(&"reload")
	var trigger_down := Input.is_action_pressed(&"fire")
	var fires := _was_pressed(&"fire", false) and not _trigger_spent
	_trigger_spent = _trigger_spent and trigger_down
	if fires and weapon.try_fire():
		_fire()
		if weapon.is_reloading():
			reload_started.emit(false)


func _fire() -> void:
	aim_point = _rig.crosshair_point()  # enemies have moved since the last frame
	var view_forward := _rig.view_forward()
	var origin := SwimControls.shot_origin(_model.muzzle_position(), aim_point, _rig.view_origin(), view_forward,
		_muzzle_is_behind_wall())
	var direction := SwimControls.arm_direction(origin, aim_point, view_forward)
	var shot: Projectile = PROJECTILE.instantiate()
	shot.setup(origin, direction, weapon.projectile_speed, weapon.damage, get_rid())
	shot.damaged.connect(_on_shot_damaged)
	get_parent().add_child(shot)
	_model.show_shot()
	_rig.kick()
	fired.emit(origin, direction)


## Whether a wall cuts the way out to the muzzle: from the body's centre, which is always in open water, to the
## shoulder, and along the arm.
func _muzzle_is_behind_wall() -> bool:
	return _wall_between(_model.global_position, _shoulder.global_position) \
		or _wall_between(_shoulder.global_position, _model.muzzle_position())


func _wall_between(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, SHOT_WALLS)
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _on_shot_damaged(_collider: Object, _amount: float) -> void:
	_hit_marker.show_hit()


func _process(delta: float) -> void:
	_pose(get_global_transform_interpolated().origin, delta)


## Draws the player at `at`: the camera first, then the body aiming under the new crosshair.
func _pose(at: Vector3, delta: float) -> void:
	_rig.advance(at, velocity, delta)
	aim_point = _rig.crosshair_point()
	# The dash clock stops with the physics, so an end in mid-dash is told by the standstill.
	# vector * basis: into the body's space, which turns with the yaw only.
	_model.knight.blend.tick(velocity * Basis(Vector3.UP, yaw), dash.is_active() and velocity != Vector3.ZERO, delta)
	_model.pose(at, yaw, _rig.feel.bank, aim_point, _rig.view_forward(), delta)
