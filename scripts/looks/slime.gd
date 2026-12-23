extends MeshInstance3D
## The slime capsule drawn round a bacterium. It turns amber with the wind-up, like the body in it.

const SHADER := preload("res://assets/looks/slime.gdshader")

var bacterium: Bacterium

var _calm: Color
var _material := ShaderMaterial.new()
var _shown := -1.0


func _ready() -> void:
	_material.shader = SHADER
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func wear(calm: Color) -> void:
	_calm = calm
	_shown = -1.0


func _process(_delta: float) -> void:
	var charge := bacterium.attack.wind_up_progress()
	if charge == _shown:
		return
	_shown = charge
	var warning := Color(Bacterium.WARNING_COLOR.lightened(0.3), 1.0)
	_material.set_shader_parameter("colour", _calm.lerp(warning, charge))
