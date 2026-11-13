class_name HitMarker
extends Control
## Hit confirmation around the crosshair: four short diagonal ticks, shown by show_hit() when a
## shot damages something and fading out over DURATION. Drawn about the control's origin, which
## the scene anchors at screen centre.

const DURATION := 0.18  ## s the marker stays up after a damaging hit
const INNER_RADIUS := 7.0  ## px from the screen centre to where each tick starts
const OUTER_RADIUS := 15.0  ## px from the screen centre to where each tick ends
const LINE_WIDTH := 2.0  ## px
const COLOR := Color(1, 1, 1, 0.95)
const CORNERS: Array[Vector2] = [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]

var _fade := FadeTimer.new(DURATION)


func _ready() -> void:
	_show()


func show_hit() -> void:
	_fade.trigger()
	_show()


func _process(delta: float) -> void:
	if not _fade.is_active():
		return
	_fade.tick(delta)
	_show()


func _show() -> void:
	visible = _fade.is_active()
	modulate.a = _fade.strength()


func _draw() -> void:
	for corner in CORNERS:
		var direction := corner.normalized()
		draw_line(direction * INNER_RADIUS, direction * OUTER_RADIUS, COLOR, LINE_WIDTH, true)
