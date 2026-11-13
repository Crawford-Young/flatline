extends Node
## Dev driver for a hands-off headless ride: injects input actions on a fixed timeline so the
## probe and analyzer can be proven end to end without a human at the controls.

signal finished

## Each step holds up to two actions (`hold`, `with`) for `for` seconds; `look` sets yaw/pitch at
## step start. Dashes: while swimming forward, from rest (view-forward), and one press inside the
## 1.5 s cooldown that must not start a dash (the capture then shows exactly two).
const TIMELINE: Array[Dictionary] = [
	{"for": 0.5},
	{"for": 1.0, "hold": &"swim_forward"},
	{"for": 0.3, "hold": &"swim_forward", "with": &"dash"},
	{"for": 0.7, "hold": &"swim_forward"},
	{"for": 1.5},
	{"for": 0.3, "with": &"dash"},
	{"for": 0.4},
	{"for": 0.3, "with": &"dash"},
	{"for": 1.0},
	{"for": 1.5, "hold": &"swim_right", "look": Vector2(0.6, 0.0)},
	{"for": 1.5},
	{"for": 1.0, "hold": &"swim_up"},
	{"for": 1.5},
	{"for": 1.0, "hold": &"fire"},
	{"for": 0.5},
]

var player: Player

var _tick := 0
var _step := -1


func _ready() -> void:
	process_physics_priority = -100  # press before the player reads input this tick


func _physics_process(_delta: float) -> void:
	var step := _step_at(float(_tick) / Engine.physics_ticks_per_second)
	_tick += 1
	if step == _step:
		return
	if _step >= 0:
		for action in _actions(TIMELINE[_step]):
			Input.action_release(action)
	_step = step
	if _step >= TIMELINE.size():
		set_physics_process(false)
		finished.emit()
		return
	var entry := TIMELINE[_step]
	if entry.has("look"):
		player.set_look(entry.look.x, entry.look.y)
	for action in _actions(entry):
		Input.action_press(action)


func _actions(entry: Dictionary) -> Array[StringName]:
	var actions: Array[StringName] = []
	for key in ["hold", "with"]:
		if entry.has(key):
			actions.append(entry[key])
	return actions


func _step_at(t: float) -> int:
	var end := 0.0
	for i in TIMELINE.size():
		end += TIMELINE[i]["for"]
		if t < end - 0.0001:
			return i
	return TIMELINE.size()
