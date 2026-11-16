class_name RunHud
extends CanvasLayer
## The run HUD, top-left and clear of the crosshair: health and oxygen (number and bar), the dash
## stamina (one pip per charge, lit while it is there), the ammo (rounds left / magazine, or
## Reloading with a progress bar), the wave and the elapsed time. main.gd
## feeds it every frame through show_run and show_ammo. Near-white outlined text on a dark translucent panel
## reads over both the dark chamber and a lit tissue dome; every control ignores the mouse so a
## click still recaptures the cursor.

const PIP_FULL := Color(0.55, 1.0, 0.65)  ## a charge ready to spend
const PIP_EMPTY := Color(0.22, 0.24, 0.28)  ## a spent charge, refilling
const RELOADING_TEXT := "Reloading"

@onready var _health: Label = $Panel/Rows/Health
@onready var _health_bar: ProgressBar = $Panel/Rows/HealthBar
@onready var _oxygen: Label = $Panel/Rows/Oxygen
@onready var _oxygen_bar: ProgressBar = $Panel/Rows/OxygenBar
@onready var _pips: Array[Control] = [$Panel/Rows/Stamina/Pip1, $Panel/Rows/Stamina/Pip2, $Panel/Rows/Stamina/Pip3]
@onready var _ammo: Label = $Panel/Rows/Ammo/Count
@onready var _reload_bar: ProgressBar = $Panel/Rows/Ammo/ReloadBar
@onready var _wave: Label = $Panel/Rows/Wave
@onready var _time: Label = $Panel/Rows/Time


func show_run(health: float, max_health: float, oxygen: float, max_oxygen: float, wave: int,
		elapsed: float, stamina: int, max_stamina: int) -> void:
	_health.text = RunText.health(health)
	_health_bar.max_value = max_health
	_health_bar.value = health
	_oxygen.text = RunText.oxygen(oxygen)
	_oxygen_bar.max_value = max_oxygen
	_oxygen_bar.value = oxygen
	for i in _pips.size():
		_pips[i].visible = i < max_stamina
		_pips[i].self_modulate = PIP_FULL if i < stamina else PIP_EMPTY
	_wave.text = RunText.wave(wave)
	_time.text = RunText.time(elapsed)


## Rounds left of the magazine; while a reload runs, Reloading and its progress (0 to 1) instead.
func show_ammo(rounds: int, magazine: int, reloading: bool, progress: float) -> void:
	_ammo.text = RELOADING_TEXT if reloading else "%d / %d" % [rounds, magazine]
	_reload_bar.visible = reloading
	_reload_bar.value = progress
