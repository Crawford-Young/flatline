class_name DamageNumber
extends Label3D
## A floating damage number: the hit's amount, drawn over geometry and facing the camera (the
## scene's Label3D settings), rising and fading by DamagePopup; it frees itself once faded.

var popup := DamagePopup.new()
var _origin := Vector3.ZERO


## `at` is a world position: the number is top-level, so its parent's transform never moves it.
func setup(amount: float, at: Vector3) -> void:
	top_level = true
	text = RunText.points(amount)
	_origin = at
	_show()


func _process(delta: float) -> void:
	popup.tick(delta)
	if popup.is_done():
		queue_free()
		return
	_show()


func _show() -> void:
	position = _origin + Vector3.UP * popup.height()
	modulate.a = popup.alpha()
	outline_modulate.a = popup.alpha()
