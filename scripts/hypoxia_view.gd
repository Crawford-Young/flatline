class_name HypoxiaView
extends CanvasLayer
## The player's failing sight as the oxygen falls: a full-screen pass that drains the colour of the
## 3D view and dims its edges. It sits under the crosshair and the HUD, which keep theirs, and is
## hidden while the lung is healthy.

@onready var _screen: ColorRect = $Screen


func show_loss(loss: float) -> void:
	visible = loss > 0.0
	(_screen.material as ShaderMaterial).set_shader_parameter("loss", loss)
