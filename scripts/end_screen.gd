class_name EndScreen
extends CanvasLayer
## The end of a run: hidden while it goes on; show_end dims the chamber and shows the survival time,
## what ended the run in plain words, one thing to try next time (main.gd passes both) and one action,
## Restart (the button, or the `restart` key). It frees the cursor so the button can be clicked and asks
## for the restart once; main does the reload, and the new run's player captures the cursor again as a
## fresh launch does. The button never takes focus, so a swim key still held from the run (Space) cannot
## press it. A press in the first moment is left over from the run too (R also reloads, and the freed
## cursor is near the button), so it counts for nothing.

signal restart_requested

const RESTART_DELAY := 0.5  ## s after the end before it takes a restart

var _requested := false
var _shown_for := 0.0

@onready var _reason: Label = $Center/Panel/Rows/Reason
@onready var _cause: Label = $Center/Panel/Rows/Cause
@onready var _tip: Label = $Center/Panel/Rows/Tip
@onready var _time: Label = $Center/Panel/Rows/Time
@onready var _restart: Button = $Center/Panel/Rows/Restart


func _ready() -> void:
	visible = false
	_restart.pressed.connect(_request_restart)


func show_end(reason: RunState.EndReason, survival_time: float, cause: String, tip: String) -> void:
	_reason.text = RunText.end_reason(reason)
	_cause.text = cause
	_tip.text = tip
	_time.text = RunText.clock(survival_time)
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(delta: float) -> void:
	if visible:
		_shown_for += delta


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"restart"):
		get_viewport().set_input_as_handled()
		_request_restart()


func _request_restart() -> void:
	if _requested or _shown_for < RESTART_DELAY:
		return
	_requested = true
	restart_requested.emit()
