class_name EndScreen
extends CanvasLayer
## The end of a run: hidden while it goes on; show_end dims the chamber and shows the survival time,
## the reason in plain words and one action, Restart (the button, or the `restart` key). It frees
## the cursor so the button can be clicked and asks for the restart once; main does the reload, and
## the new run's player captures the cursor again as a fresh launch does. The button never takes
## focus, so a swim key still held from the run (Space) cannot press it.

signal restart_requested

var _requested := false

@onready var _reason: Label = $Center/Panel/Rows/Reason
@onready var _time: Label = $Center/Panel/Rows/Time
@onready var _restart: Button = $Center/Panel/Rows/Restart


func _ready() -> void:
	visible = false
	_restart.pressed.connect(_request_restart)


func show_end(reason: RunState.EndReason, survival_time: float) -> void:
	_reason.text = RunText.end_reason(reason)
	_time.text = RunText.clock(survival_time)
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"restart"):
		get_viewport().set_input_as_handled()
		_request_restart()


func _request_restart() -> void:
	if _requested:
		return
	_requested = true
	restart_requested.emit()
