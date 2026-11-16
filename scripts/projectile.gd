extends Node3D
## A shot. Flies straight, sweeping a ray each tick so it cannot tunnel through thin geometry;
## on hit it hands its damage to the collider (if it has apply_damage), reports that as `damaged`, and frees itself.

signal damaged(collider: Object, amount: float)

const RANGE := 120.0  ## m a shot flies before it expires: twice the arena's width
const MIN_SPEED := 0.01  ## m/s; keeps the lifetime finite for a still shot
const DEFAULT_LIFETIME := RANGE / 90.0  ## s before setup sets it from the speed (1.33 s at 90 m/s)

var direction := Vector3.FORWARD
var speed := 0.0
var damage := 0.0
var max_lifetime := DEFAULT_LIFETIME

var _shooter := RID()
var _age := 0.0


func setup(origin: Vector3, dir: Vector3, projectile_speed: float, projectile_damage: float, shooter: RID) -> void:
	top_level = true
	position = origin
	direction = dir.normalized()
	speed = projectile_speed
	max_lifetime = RANGE / maxf(speed, MIN_SPEED)  # the range holds whatever the speed is tuned to
	damage = projectile_damage
	_shooter = shooter


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= max_lifetime:
		queue_free()
		return
	var from := global_position
	var to := from + direction * speed * delta
	var query := PhysicsRayQueryParameters3D.create(from, to)
	if _shooter.is_valid():
		query.exclude = [_shooter]
	query.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = to
		return
	if hit.collider and hit.collider.has_method("apply_damage"):
		if hit.collider is Bacterium:
			hit.collider.apply_damage(damage, direction)  # knocked back along the flight
		else:
			hit.collider.apply_damage(damage)
		damaged.emit(hit.collider, damage)
	queue_free()
