class_name PracticeTarget
extends StaticBody3D
## Greybox practice target on the world layer: takes any number of hits and never dies, flashing
## and swelling on each one so a hit reads at any range. The swell is on the visual only.

const REACTION_TIME := 0.15  ## s the hit reaction takes to settle
const PUNCH_SCALE := 0.25  ## extra visual scale at the moment of a hit (1.25x)
const FLASH_ENERGY := 2.5  ## core emission energy at the moment of a hit

var hits := 0
var damage_taken := 0.0

var _reaction := FadeTimer.new(REACTION_TIME)
var _material: StandardMaterial3D

@onready var _visual: Node3D = $Visual
@onready var _core: MeshInstance3D = $Visual/Core


func _ready() -> void:
	# Own copy so one target's flash does not light every instance sharing the scene's material.
	_material = _core.get_active_material(0).duplicate()
	_core.material_override = _material
	_show()


func apply_damage(amount: float) -> void:
	hits += 1
	damage_taken += amount
	_reaction.trigger()
	_show()


func _process(delta: float) -> void:
	if not _reaction.is_active():
		return
	_reaction.tick(delta)
	_show()


func _show() -> void:
	var strength := _reaction.strength()
	_visual.scale = Vector3.ONE * (1.0 + PUNCH_SCALE * strength)
	_material.emission_energy_multiplier = FLASH_ENERGY * strength
