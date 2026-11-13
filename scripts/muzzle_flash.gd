class_name MuzzleFlash
extends Node3D
## Greybox muzzle flash: unshaded glow meshes plus a short-range light, lit by flash() on every
## shot and shrinking and dimming out over DURATION.

const DURATION := 0.06  ## s the flash stays lit (about 4 frames at 60 Hz)
const LIGHT_ENERGY := 3.0  ## OmniLight3D energy at the moment of the shot
const END_SCALE := 0.4  ## glow mesh scale the flash shrinks to as it fades

var _fade := FadeTimer.new(DURATION)

@onready var _glow: Node3D = $Glow
@onready var _light: OmniLight3D = $Light


func _ready() -> void:
	_show()


func flash() -> void:
	_fade.trigger()
	_show()


func _process(delta: float) -> void:
	if not _fade.is_active():
		return
	_fade.tick(delta)
	_show()


func _show() -> void:
	var strength := _fade.strength()
	visible = _fade.is_active()
	_glow.scale = Vector3.ONE * lerpf(END_SCALE, 1.0, strength)
	_light.light_energy = LIGHT_ENERGY * strength
