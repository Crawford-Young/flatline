extends Node
## Plays main.tscn from outside, through input events: keys as key events, the look as whole pixels of
## mouse motion. Headless there is no cursor to capture and the player ignores the mouse, so there the
## same pixels go through SwimControls.look and firing is an action event; in a window both are real
## mouse events.

enum Style {
	IDLE,  ## no input at all
	CHASE,  ## swims into the nearest bacterium, never fires
	EVADE,  ## keeps away from every bacterium, never fires
	DEFEND,  ## shoots the nearest bacterium, keeps its distance, reloads in the lulls, dashes out of bites
}

const MOVES := {
	KEY_W: Vector3.FORWARD, KEY_S: Vector3.BACK, KEY_A: Vector3.LEFT, KEY_D: Vector3.RIGHT}
const MAX_PIXELS := 80.0  ## of mouse motion per tick
const KEY_SHARE := 0.38  ## a move key goes down once this share of the wished direction lies along it
const RETHINK := 10  ## ticks between choices of direction
const LOOK_AHEAD := 5.0  ## m
const NEAR := 7.0  ## m; closer than this DEFEND backs away
const FAR := 16.0  ## m; further than this DEFEND closes in
const BODY := 0.45  ## m; how far off a bacterium's centre a shot may go
const WALL_LAYERS := 1 | 8  ## the arena, and its ray shell once it has one

var style := Style.IDLE

var _player: Player
var _bacteria: Node
var _camera: Camera3D
var _rng := RandomNumberGenerator.new()
var _tick := 0
var _wish := Vector3.ZERO
var _orbit := 1.0
var _held := {}  ## key or action -> the event that pressed it, while down


func _ready() -> void:
	process_physics_priority = -100  # ahead of the player


func play(main: Node, new_style: Style, run_seed: int) -> void:
	_player = main.get_node("Player")
	_camera = _player.get_node("CameraPivot/Camera3D")
	_bacteria = main.get_node("Bacteria")
	style = new_style
	_rng.seed = run_seed
	_tick = 0
	_wish = Vector3.ZERO
	_orbit = 1.0


func release_all() -> void:
	_player = null
	for input: Variant in _held.keys():
		_hold(input, false)


## One press and release of a key.
func tap(key: Key) -> void:
	_hold(key, true)
	_hold(key, false)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_player):
		return
	_tick += 1
	var target := _nearest()
	if style == Style.IDLE:
		return
	if _tick % RETHINK == 1:
		_wish = _choose_direction(target)
	if style == Style.DEFEND:
		_fight(target)
	elif _wish != Vector3.ZERO:
		_look_along(_wish)
	_swim(_wish)


func _living() -> Array[Bacterium]:
	var out: Array[Bacterium] = []
	for node in _bacteria.get_children():
		if node is Bacterium and not node.is_queued_for_deletion():
			out.append(node)
	return out


func _nearest() -> Bacterium:
	var best: Bacterium = null
	for bacterium in _living():
		if best == null or _distance(bacterium) < _distance(best):
			best = bacterium
	return best


func _distance(bacterium: Bacterium) -> float:
	return _player.global_position.distance_to(bacterium.global_position)


func _choose_direction(target: Bacterium) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var to := (target.global_position - _player.global_position).normalized()
	if style == Style.CHASE:
		return to
	if style == Style.EVADE or _distance(target) < NEAR:
		return _clearest_direction()
	if _distance(target) > FAR or not _sees(target):
		return to if _open(to) else _clearest_direction()
	if _rng.randf() < 0.1:
		_orbit = -_orbit
	return to.cross(Vector3.UP).normalized() * _orbit


## Of 24 directions, the one whose end is furthest from every bacterium, with no wall on the way.
func _clearest_direction() -> Vector3:
	var best := Vector3.ZERO
	var best_score := -INF
	var turn := Basis(Vector3.UP, _rng.randf_range(0.0, TAU))
	var living := _living()
	for direction in SphereSpread.directions(24, turn):
		var end := _player.global_position + direction * LOOK_AHEAD
		var score := _wish.dot(direction)  # keeps its way unless another is better
		if not _open(direction):
			score -= 100.0
		var closest := INF
		for bacterium in living:
			closest = minf(closest, end.distance_to(bacterium.global_position))
		score += minf(closest, 20.0)
		if score > best_score:
			best_score = score
			best = direction
	return best


func _open(direction: Vector3) -> bool:
	var from := _player.global_position
	return _ray_is_clear(from, from + direction * LOOK_AHEAD)


func _sees(target: Bacterium) -> bool:
	return _ray_is_clear(_camera.global_position, target.global_position)


func _ray_is_clear(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, WALL_LAYERS)
	return _player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _fight(target: Bacterium) -> void:
	var weapon := _player.weapon
	if target == null:
		_hold(&"fire", false)
		_hold(KEY_R, weapon.rounds_left() < weapon.magazine_size)
		return
	var away := _camera.global_position.distance_to(target.global_position)
	var ahead := target.global_position + target.velocity * away / weapon.projectile_speed
	var to := _camera.global_position.direction_to(ahead)
	_look_along(to)
	var off := to.angle_to(SwimControls.wish_direction(_player.yaw, _player.pitch, 1.0, 0.0, 0.0))
	_hold(&"fire", off < atan(BODY / away) and _sees(target))
	_hold(KEY_R, weapon.rounds_left() < 6 and _distance(target) > NEAR)
	var bite_coming := target.attack.is_winding_up() and _distance(target) < 2.5
	_hold(KEY_SHIFT, bite_coming and not _held.has(KEY_SHIFT))


func _look_along(direction: Vector3) -> void:
	var yaw := atan2(-direction.x, -direction.z)
	var pitch := asin(clampf(direction.y, -1.0, 1.0))
	var pixels := Vector2(-wrapf(yaw - _player.yaw, -PI, PI), _player.pitch - pitch) / Player.MOUSE_SENSITIVITY
	pixels += Vector2(_rng.randfn(0.0, 2.0), _rng.randfn(0.0, 2.0))
	pixels = pixels.limit_length(MAX_PIXELS).round()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := InputEventMouseMotion.new()
		motion.relative = pixels
		Input.parse_input_event(motion)
	else:
		var look := SwimControls.look(_player.yaw, _player.pitch, pixels, Player.MOUSE_SENSITIVITY)
		_player.set_look(look.x, look.y)


func _swim(direction: Vector3) -> void:
	var look := Basis.from_euler(Vector3(_player.pitch, _player.yaw, 0.0))
	for key: Key in MOVES:
		_hold(key, direction.dot(look * MOVES[key]) > KEY_SHARE)
	_hold(KEY_SPACE, direction.y > KEY_SHARE)
	_hold(KEY_CTRL, direction.y < -KEY_SHARE)


func _hold(input: Variant, down: bool) -> void:
	if down == _held.has(input):
		return
	var event: InputEvent
	if down:
		event = _press(input)
		_held[input] = event
	else:
		event = _held[input].duplicate()
		event.pressed = false
		_held.erase(input)
	Input.parse_input_event(event)


func _press(input: Variant) -> InputEvent:
	var event: InputEvent
	if input is int:
		event = InputEventKey.new()
		event.physical_keycode = input
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		event = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
	else:
		event = InputEventAction.new()
		event.action = input
	event.pressed = true
	return event
