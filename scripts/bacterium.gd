class_name Bacterium
extends CharacterBody3D
## The one enemy: a greybox rod bacterium that swims freely in 3D (no gravity) toward a target its
## owner sets, and bites the target's victim once in reach. ChaseSteering sets where it wants to go,
## EnemyMotion gives it inertia and the hit stagger, and MeleeAttack the telegraphed bite: in reach
## it swells and turns amber for the wind-up, and the bite lands only if the victim is still in
## reach as it ends. It collides with the world only: other bacteria and the player pass through
## it, and a push from ChaseSteering spreads a crowd round its target. It swims round a pillar
## in its way. A hit flashes and swells it,
## breaks a wind-up and knocks it back; a health bar rides above it and every damaging hit floats a damage number; the killing blow emits `died` with itself and frees it.

signal died(bacterium: Bacterium)
## Only a bite that lands; a whiff emits nothing.
signal attacked(victim: Object, amount: float)

const SPEED := 3.5  ## m/s cruise; the player's max swim speed is 7
## m/s^2 toward the steering velocity: 3.5 / 9 = 0.39 s from rest to cruise (24 ticks at 60 Hz),
## a cruise stop in the same, and a right-angle turn at cruise in 3.5 * sqrt(2) / 9 = 0.55 s.
const ACCELERATION := 9.0
const MAX_HEALTH := 60.0  ## hit points: five 12-damage shots
const DAMAGE_NUMBER := preload("res://scenes/damage_number.tscn")
const DAMAGE_NUMBER_HEIGHT := 0.9  ## m above its centre a damage number starts, at the health bar
const ATTACK_DAMAGE := 10.0  ## hit points per bite
## s from entering reach to the jaws closing (27 ticks): longer than a 0.22 s dash, so a dash
## started as it swells clears the 1.5 m reach before the bite.
const ATTACK_WIND_UP := 0.45
const ATTACK_RECOVERY := 0.9  ## s after a bite, whiff or broken wind-up before the next wind-up
const ATTACK_INTERVAL := ATTACK_WIND_UP + ATTACK_RECOVERY  ## s per bite in reach: 1.35 (81 ticks)
const ATTACK_REACH := 1.5  ## m, centre to the target position
const HOLD_DISTANCE := 1.1  ## m from the target it stops closing in at
## m beyond the hold over which its steering slows to a stop. Braking at ACCELERATION from cruise
## takes 3.5^2 / 18 = 0.68 m, so it overruns the hold: from 1.7 m out it stops about 1.01 m off,
## clear of a 0.4 m player capsule (0.9 m centre to centre); a 0.5 m band stopped at 0.89 m.
const ARRIVE_BAND := 0.6
const SPACING := 1.2  ## m; nearer bacteria push it away
const SEPARATION_WEIGHT := 0.5  ## strongest push as a fraction of SPEED
## m/s added along a damaging shot; with the steering held its inertia brakes it in 4 / 9 = 0.44 s,
## about 0.62 m slid in the 0.2 s stagger and 0.89 m in all.
const KNOCKBACK_SPEED := 4.0
const STAGGER_TIME := 0.2  ## s a damaging shot holds its steering at zero (12 ticks)
const WALL_TIME := 0.05  ## s it goes on steering round a wall after it last pressed on it (3 ticks)

const REACTION_TIME := 0.15  ## s the hit reaction takes to settle
const PUNCH_SCALE := 0.25  ## extra visual scale at the moment of a hit (1.25x)
const FLASH_ENERGY := 2.5  ## body emission energy at the moment of a hit
const FLASH_COLOR := Color(1, 1, 0.85)  ## near-white hit flash (the scene's emission colour)
const WIND_UP_SWELL := 0.3  ## extra visual scale as the wind-up ends (1.3x), eased in linearly
const WARNING_COLOR := Color(1.0, 0.5, 0.0)  ## amber the body and glow shift to over the wind-up
const WARNING_ENERGY := 1.2  ## body emission energy, in WARNING_COLOR, as the wind-up ends
const MIN_FACING_SPEED_SQUARED := 0.0001  ## (m/s)^2; slower than this it keeps its last facing

var health := Health.new(MAX_HEALTH)
var attack := MeleeAttack.new(ATTACK_DAMAGE, ATTACK_WIND_UP, ATTACK_RECOVERY, ATTACK_REACH)
var steering := ChaseSteering.new(SPEED, HOLD_DISTANCE, ARRIVE_BAND, SPACING, SEPARATION_WEIGHT)
var motion := EnemyMotion.new(ACCELERATION, KNOCKBACK_SPEED, STAGGER_TIME)
var target_position := Vector3.ZERO
var victim: Object = null
var crowd: Array[Vector3] = []  ## where every live bacterium is, itself included

var _has_target := false
var _wall := Vector3.ZERO  ## outward normal of the wall it last pressed on
var _wall_left := 0.0  ## s it still steers round that wall
var _reaction := FadeTimer.new(REACTION_TIME)
var _material: StandardMaterial3D
var _body_color: Color

@onready var _visual: Node3D = $Visual
@onready var _cell: Node3D = $Visual/Cell
@onready var _body: MeshInstance3D = $Visual/Cell/Body
@onready var _health_bar: HealthBar = $HealthBar


func _ready() -> void:
	wear_skin()


## Takes its colours from the body's surface material: its own copy, so one bacterium's flash does not
## light every instance sharing that material. Call it again after giving the body another.
func wear_skin() -> void:
	_body.material_override = null
	_material = _body.get_active_material(0).duplicate()
	_body.material_override = _material
	_body_color = _material.albedo_color
	_show_state()


## Swim toward `position` and bite `new_victim` (anything with apply_damage, or null for none) once
## in reach, keeping its spacing from `new_crowd` (its own position in it does not push). The owner
## calls it every physics tick, so the crowd is read once per tick for all of them.
func set_target(position: Vector3, new_victim: Object, new_crowd: Array[Vector3] = []) -> void:
	target_position = position
	victim = new_victim
	crowd = new_crowd
	_has_target = true


## Stops the chase (it coasts to a stop) and the bites.
func clear_target() -> void:
	victim = null
	_has_target = false


## A hit: `direction` (the shot's flight, optional) is the knockback; any damage that does not kill
## breaks a wind-up into its recovery and staggers the steering.
func apply_damage(amount: float, direction := Vector3.ZERO) -> void:
	if health.is_dead():
		return
	var killed := health.damage(amount)
	if amount > 0.0:
		_show_damage_number(amount)
	_reaction.trigger()
	if killed:
		_show_state()
		set_physics_process(false)
		died.emit(self)
		queue_free()
		return
	attack.cancel()
	velocity = motion.knock_back(velocity, direction)
	_show_state()


func _process(delta: float) -> void:
	_reaction.tick(delta)
	_show_state()


func _physics_process(delta: float) -> void:
	if health.is_dead():
		return
	var steer := Vector3.ZERO
	if _has_target:
		steer = steering.velocity(global_position, target_position, crowd)
	if is_on_wall():  # kept for a moment, since at an edge the contact comes and goes from tick to tick
		_wall = get_wall_normal()
		_wall_left = WALL_TIME
	if _wall_left > 0.0:
		_wall_left -= delta
		steer = steering.round_wall(steer, velocity, _wall)
	velocity = motion.step(velocity, steer, delta)
	move_and_slide()
	# A floating body slides along a wall but keeps its velocity, so it would go on pressing.
	if is_on_wall() and velocity.dot(get_wall_normal()) < 0.0:
		velocity = velocity.slide(get_wall_normal())
	if not motion.is_staggered() and velocity.dot(steer) >= 0.0:
		_face(velocity)  # a knockback or a reversal keeps the old facing rather than spinning round
	var distance := INF
	if is_instance_valid(victim) and victim.has_method("apply_damage"):
		distance = global_position.distance_to(target_position)
	if attack.step(delta, distance) == MeleeAttack.Result.BITE:
		var bitten := victim  # the bite can end the run, which clears the target before the signal
		bitten.apply_damage(attack.damage)
		attacked.emit(bitten, attack.damage)


## Points the rod (its local -Z) along the swim direction.
func _face(direction: Vector3) -> void:
	if direction.length_squared() < MIN_FACING_SPEED_SQUARED:
		return
	var forward := direction.normalized()
	var up := Vector3.RIGHT if absf(forward.y) > 0.99 else Vector3.UP
	_visual.global_basis = Basis.looking_at(forward, up)


## A number that rises and fades from the health bar; it lives beside the bacterium so a kill does not cut it short.
func _show_damage_number(amount: float) -> void:
	var number: DamageNumber = DAMAGE_NUMBER.instantiate()
	number.setup(amount, global_position + Vector3.UP * DAMAGE_NUMBER_HEIGHT)
	get_parent().add_child(number)


## The hit flash (white glow, swell) wins over the wind-up's amber glow; the swells add.
func _show_state() -> void:
	_health_bar.set_fraction(health.current / health.max_health)
	var flash := _reaction.strength()
	var charge := attack.wind_up_progress()
	_cell.scale = Vector3.ONE * (1.0 + PUNCH_SCALE * flash + WIND_UP_SWELL * charge)
	_material.albedo_color = _body_color.lerp(WARNING_COLOR, charge)
	if flash > 0.0 or charge <= 0.0:
		_material.emission = FLASH_COLOR
		_material.emission_energy_multiplier = FLASH_ENERGY * flash
	else:
		_material.emission = WARNING_COLOR
		_material.emission_energy_multiplier = WARNING_ENERGY * charge
