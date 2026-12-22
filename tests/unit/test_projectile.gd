extends GutTest

const PROJECTILE := preload("res://scenes/projectile.tscn")
const DUMMY := preload("res://tests/unit/support/damage_dummy.gd")
const TICK := 1.0 / 60.0


func _wall(at: Vector3, script: Script = null) -> StaticBody3D:
	var body := StaticBody3D.new()
	if script:
		body.set_script(script)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 10, 1)
	shape.shape = box
	body.add_child(shape)
	body.position = at
	add_child_autofree(body)
	return body


func _projectile(direction: Vector3, damage: float, shooter := RID()) -> Node3D:
	var p: Node3D = PROJECTILE.instantiate()
	p.setup(Vector3.ZERO, direction, 40.0, damage, shooter)
	add_child_autoqfree(p)
	return p


func test_flies_along_its_direction_at_its_speed() -> void:
	var p := _projectile(Vector3(0, 0, -2), 1.0)
	p.set_physics_process(false)
	p._physics_process(0.1)
	assert_almost_eq(p.global_position, Vector3(0, 0, -4), Vector3.ONE * 0.0001)


func test_carries_its_damage_value() -> void:
	var p := _projectile(Vector3.FORWARD, 17.0)
	assert_eq(p.damage, 17.0)


func test_hit_calls_apply_damage_with_carried_damage_then_frees() -> void:
	var dummy := _wall(Vector3(0, 0, -5), DUMMY)
	await wait_physics_frames(2)
	var p := _projectile(Vector3.FORWARD, 12.5)
	await wait_physics_frames(20)
	assert_eq(dummy.received, [12.5] as Array[float])
	assert_eq(dummy.directions, [Vector3.FORWARD] as Array[Vector3], "every target is told the flight direction")
	assert_false(is_instance_valid(p), "projectile frees itself on hit")


func test_damaging_hit_reports_the_collider_and_the_damage() -> void:
	var dummy := _wall(Vector3(0, 0, -5), DUMMY)
	await wait_physics_frames(2)
	var p := _projectile(Vector3.FORWARD, 12.5)
	assert_has_signal(p, "damaged")
	var reported := []  # the shot frees itself on the hit, so record the emission as it happens
	p.damaged.connect(func(collider: Object, amount: float) -> void: reported.append([collider, amount]))
	await wait_physics_frames(20)
	assert_eq(reported, [[dummy, 12.5]])


func test_hit_on_plain_wall_reports_no_damage() -> void:
	_wall(Vector3(0, 0, -5))
	await wait_physics_frames(2)
	var p := _projectile(Vector3.FORWARD, 5.0)
	var reported := []
	p.damaged.connect(func(collider: Object, amount: float) -> void: reported.append([collider, amount]))
	await wait_physics_frames(20)
	assert_false(is_instance_valid(p), "the shot still ended on the wall")
	assert_eq(reported.size(), 0, "a wall without apply_damage is not a hit")


func test_hit_on_plain_wall_frees_it() -> void:
	_wall(Vector3(0, 0, -5))
	await wait_physics_frames(2)
	var p := _projectile(Vector3.FORWARD, 5.0)
	await wait_physics_frames(20)
	assert_false(is_instance_valid(p))


func test_passes_through_its_shooter() -> void:
	var shooter := _wall(Vector3(0, 0, -2), DUMMY)
	await wait_physics_frames(2)
	var p := _projectile(Vector3.FORWARD, 5.0, shooter.get_rid())
	p.set_physics_process(false)
	p._physics_process(0.1)
	assert_true(is_instance_valid(p) and not p.is_queued_for_deletion(), "shooter is excluded")
	assert_eq(shooter.received.size(), 0)


func test_expires_after_max_lifetime_in_open_space() -> void:
	var p := _projectile(Vector3.FORWARD, 5.0)
	p.max_lifetime = 0.1
	p.set_physics_process(false)
	p._physics_process(TICK)
	assert_false(p.is_queued_for_deletion(), "still alive before its lifetime")
	for i in 10:
		p._physics_process(TICK)
	assert_true(p.is_queued_for_deletion(), "freed once max_lifetime elapses")


func test_its_lifetime_keeps_the_range_at_120_m_whatever_the_speed() -> void:
	var p: Node3D = PROJECTILE.instantiate()
	p.setup(Vector3.ZERO, Vector3.FORWARD, 90.0, 1.0, RID())
	assert_almost_eq(p.max_lifetime * p.speed, 120.0, 0.0001)
	assert_almost_eq(p.max_lifetime, 4.0 / 3.0, 0.0001, "1.33 s at 90 m/s")
	p.setup(Vector3.ZERO, Vector3.FORWARD, 40.0, 1.0, RID())
	assert_almost_eq(p.max_lifetime, 3.0, 0.0001)
	p.free()
