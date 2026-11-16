extends Node
## Dev driver for a hands-off headless ride: injects input actions on a fixed timeline so the
## probe and analyzer can be proven end to end without a human at the controls.

signal finished

## Each step holds up to two actions (`hold`, `with`) for `for` seconds; `look` sets yaw/pitch at
## step start. Dash 1 fires while swimming left (clear of the wall the view-forward dashes later
## head for) and glides back to max speed under the held key, then a release from max speed measures the stop; by then its charge is back (2.5 s). A
## burst from rest follows: dash 2 (view-forward), a press 0.25 s later (the burst is over, the
## 0.3 s min gap is not) that must not start a dash, dashes 3 and 4 spending the last charges, and
## a press with no charge left that must not start one either. The capture shows exactly four.
## After the motion: a 1 s burst of fire, then one manual reload that runs to its end.
const TIMELINE: Array[Dictionary] = [
	{"for": 0.5},
	{"for": 0.5, "hold": &"swim_left"},
	{"for": 0.3, "hold": &"swim_left", "with": &"dash"},
	{"for": 0.8, "hold": &"swim_left"},
	{"for": 2.0},
	{"for": 0.1, "with": &"dash"},
	{"for": 0.15},
	{"for": 0.05, "with": &"dash"},
	{"for": 0.1},
	{"for": 0.1, "with": &"dash"},
	{"for": 0.2},
	{"for": 0.1, "with": &"dash"},
	{"for": 0.2},
	{"for": 0.1, "with": &"dash"},
	{"for": 2.0},
	{"for": 1.5, "hold": &"swim_right", "look": Vector2(0.6, 0.0)},
	{"for": 1.5},
	{"for": 1.0, "hold": &"swim_up"},
	{"for": 1.5},
	{"for": 1.0, "hold": &"fire"},
	{"for": 0.5},
	{"for": 0.1, "with": &"reload"},
	{"for": 1.7},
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
