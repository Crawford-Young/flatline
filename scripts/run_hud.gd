class_name RunHud
extends CanvasLayer
## The run HUD, top-left and clear of the crosshair: health and oxygen (number and bar), the wave
## and the elapsed time. main.gd feeds it every frame through show_run. Near-white outlined text on
## a dark translucent panel reads over both the dark chamber and a lit tissue dome; every control
## ignores the mouse so a click still recaptures the cursor.

@onready var _health: Label = $Panel/Rows/Health
@onready var _health_bar: ProgressBar = $Panel/Rows/HealthBar
@onready var _oxygen: Label = $Panel/Rows/Oxygen
@onready var _oxygen_bar: ProgressBar = $Panel/Rows/OxygenBar
@onready var _wave: Label = $Panel/Rows/Wave
@onready var _time: Label = $Panel/Rows/Time


func show_run(health: float, max_health: float, oxygen: float, max_oxygen: float, wave: int,
		elapsed: float) -> void:
	_health.text = RunText.health(health)
	_health_bar.max_value = max_health
	_health_bar.value = health
	_oxygen.text = RunText.oxygen(oxygen)
	_oxygen_bar.max_value = max_oxygen
	_oxygen_bar.value = oxygen
	_wave.text = RunText.wave(wave)
	_time.text = RunText.time(elapsed)
