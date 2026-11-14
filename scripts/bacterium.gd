class_name Bacterium
extends CharacterBody3D
## The one enemy: a greybox rod bacterium that swims freely in 3D (no gravity) toward a target its
## owner sets, and bites the target's victim on an attack interval once in reach. ChaseSteering owns
## the velocity and MeleeAttack the bite timing. It collides with the world only: other bacteria and
## the player pass through it, and a push from ChaseSteering spreads a crowd round its target.
## A hit flashes and swells it; the killing blow emits `died` with itself and frees it.

signal died(bacterium: Bacterium)
signal attacked(victim: Object, amount: float)

const COLLISION_LAYER := 1 << 2  ## physics layer 3, "enemy"
const GROUP := &"bacteria"  ## every live bacterium, read for crowd spacing

const SPEED := 5.0  ## m/s; the player's max swim speed is 8
const MAX_HEALTH := 30.0  ## hit points: three 10-damage shots
const ATTACK_DAMAGE := 10.0  ## hit points per bite
const ATTACK_INTERVAL := 1.0  ## s between bites
const ATTACK_REACH := 1.5  ## m, centre to the target position
const HOLD_DISTANCE := 1.1  ## m from the target it stops closing in at
const ARRIVE_BAND := 0.5  ## m beyond the hold over which it slows to a stop
const SPACING := 1.2  ## m; nearer bacteria push it away
const SEPARATION_WEIGHT := 0.5  ## strongest push as a fraction of SPEED

const REACTION_TIME := 0.15  ## s the hit reaction takes to settle
const PUNCH_SCALE := 0.25  ## extra visual scale at the moment of a hit (1.25x)
const FLASH_ENERGY := 2.5  ## body emission energy at the moment of a hit
const MIN_FACING_SPEED_SQUARED := 0.0001  ## (m/s)^2; slower than this it keeps its last facing

var health := Health.new(MAX_HEALTH)
var attack := MeleeAttack.new(ATTACK_DAMAGE, ATTACK_INTERVAL, ATTACK_REACH)
var steering := ChaseSteering.new(SPEED, HOLD_DISTANCE, ARRIVE_BAND, SPACING, SEPARATION_WEIGHT)
var target_position := Vector3.ZERO
var victim: Object = null

var _has_target := false
var _reaction := FadeTimer.new(REACTION_TIME)
var _material: StandardMaterial3D

@onready var _visual: Node3D = $Visual
@onready var _cell: Node3D = $Visual/Cell
@onready var _body: MeshInstance3D = $Visual/Cell/Body


func _ready() -> void:
	add_to_group(GROUP)
	# Own copy so one bacterium's flash does not light every instance sharing the scene's material.
	_material = _body.get_active_material(0).duplicate()
	_body.material_override = _material
	_show_reaction()


## Swim toward `position` and bite `new_victim` (anything with apply_damage, or null for none) once
## in reach. Call it again whenever the target moves; for the player that is every physics tick.
func set_target(position: Vector3, new_victim: Object) -> void:
	target_position = position
	victim = new_victim
	_has_target = true


func clear_target() -> void:
	victim = null
	_has_target = false


func has_target() -> bool:
	return _has_target


func apply_damage(amount: float) -> void:
	if health.is_dead():
		return
	var killed := health.damage(amount)
	_reaction.trigger()
	_show_reaction()
	if killed:
		set_physics_process(false)
		died.emit(self)
		queue_free()


func _process(delta: float) -> void:
	if not _reaction.is_active():
		return
	_reaction.tick(delta)
	_show_reaction()


func _physics_process(delta: float) -> void:
	if health.is_dead():
		return
	attack.tick(delta)
	if not _has_target:
		velocity = Vector3.ZERO
		return
	velocity = steering.velocity(global_position, target_position, _neighbour_positions())
	move_and_slide()
	_face(velocity)
	if is_instance_valid(victim) and victim.has_method("apply_damage") \
			and attack.try_attack(global_position.distance_to(target_position)):
		var bitten := victim  # the bite can end the run, which clears the target before the signal
		bitten.apply_damage(attack.damage)
		attacked.emit(bitten, attack.damage)


func _neighbour_positions() -> Array[Vector3]:
	var positions: Array[Vector3] = []
	for other in get_tree().get_nodes_in_group(GROUP):
		if other != self:
			positions.append((other as Node3D).global_position)
	return positions


## Points the rod (its local -Z) along the swim direction.
func _face(direction: Vector3) -> void:
	if direction.length_squared() < MIN_FACING_SPEED_SQUARED:
		return
	var forward := direction.normalized()
	var up := Vector3.RIGHT if absf(forward.y) > 0.99 else Vector3.UP
	_visual.global_basis = Basis.looking_at(forward, up)


func _show_reaction() -> void:
	var strength := _reaction.strength()
	_cell.scale = Vector3.ONE * (1.0 + PUNCH_SCALE * strength)
	_material.emission_energy_multiplier = FLASH_ENERGY * strength
