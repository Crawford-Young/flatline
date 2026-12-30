class_name Opening
extends RefCounted
## The first run's guide: which line is up. Each comes up once, when it is due and nothing is up, and goes when the
## player has done it or after its time. Only the first bite and the falling oxygen don't wait that long: they take
## the place of a control's line as soon as it could be read.

enum Step { NONE, GOAL, SWIM, SHOOT, DASH, RELOAD, TISSUE, OXYGEN }

## s each stays up when the player does not do it, in the order they are picked.
const SHOWN := {
	Step.TISSUE: 9.0, Step.OXYGEN: 8.0, Step.GOAL: 4.0, Step.SWIM: 10.0, Step.SHOOT: 10.0, Step.RELOAD: 8.0,
	Step.DASH: 10.0}
const URGENT: Array[Step] = [Step.TISSUE, Step.OXYGEN]
const LEAST := 4.0  ## s a line stays before an urgent one may take its place: time to read it, and to swim
const SWIM_TIME := 2.0  ## s of swimming with its line up that count as done
const DONE_TIME := 0.8  ## s a line done stays up, marked as such
const GAP := 0.4  ## s between two lines, so that the change is seen

var step := Step.NONE

var _pending := SHOWN.duplicate()  ## the steps that are not finished
var _shown := {}  ## every step that has come up
var _up := 0.0  ## s the line has been up
var _done_left := 0.0
var _gap_left := 0.0
var _swum := 0.0


## `due`: the steps whose moment is now.
func tick(delta: float, due: Array[Step]) -> void:
	_run_down(delta)
	_gap_left -= delta
	for candidate: Step in SHOWN:
		if not _pending.has(candidate) or not (candidate in due or _is_always_due(candidate)):
			continue
		var urgent := candidate in URGENT and step not in URGENT and _up >= LEAST and not is_done()
		if urgent or (step == Step.NONE and _gap_left <= 0.0):
			_show(candidate)
		return


## The player did what `done` teaches, whether it was up or not.
func did(done: Step) -> void:
	if done != step:
		_pending.erase(done)
	elif not is_done():
		_done_left = DONE_TIME


## `past` no longer fits the moment: it makes room, and does not count as done.
func drop(past: Step) -> void:
	if step == past and not is_done():
		_finish()


func swam(delta: float) -> void:
	if step != Step.SWIM:
		return
	_swum += delta
	if _swum >= SWIM_TIME:
		did(Step.SWIM)


func skip() -> void:
	_pending.clear()
	step = Step.NONE
	_done_left = 0.0


## Whether the line that is up has been done, and only stays for a moment.
func is_done() -> bool:
	return _done_left > 0.0


func has_shown(asked: Step) -> bool:
	return _shown.has(asked)


## Whether the player has been told what a run is about, or did not want to be.
func is_taught() -> bool:
	return not _pending.has(Step.TISSUE)


func is_over() -> bool:
	return _pending.is_empty()


func _run_down(delta: float) -> void:
	if step == Step.NONE:
		return
	if is_done():
		_done_left -= delta
		if _done_left <= 0.0:
			_finish()
		return
	_up += delta
	if _up >= SHOWN[step]:
		_finish()


func _finish() -> void:
	_pending.erase(step)
	step = Step.NONE
	_up = 0.0
	_done_left = 0.0
	_gap_left = GAP


func _show(next: Step) -> void:
	_pending.erase(step)
	_up = 0.0
	step = next
	_shown[step] = true


## The first two need no occasion. After the first bite there is always something to shoot and somewhere to get to.
func _is_always_due(candidate: Step) -> bool:
	return candidate in [Step.GOAL, Step.SWIM] or (candidate in [Step.SHOOT, Step.DASH] and is_taught())
