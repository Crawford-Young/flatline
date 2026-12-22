extends GutTest
## Tissue node (smoke level plus its contract): one alveolus on the wall standing for one unit of a
## TissueField. Damage goes to that unit only, the dome reads alive vs dead, and the bite point sits
## in front of it. The wall placement is pinned in test_main_scene, in the real physics space.

const TISSUE := preload("res://scenes/tissue.tscn")
const INDEX := 3

var field: TissueField
var tissue: Tissue


func before_each() -> void:
	field = TissueField.new()
	tissue = TISSUE.instantiate()
	tissue.setup(field, INDEX)
	add_child_autofree(tissue)


func _material(of: Tissue) -> StandardMaterial3D:
	return (of.get_node("Visual") as MeshInstance3D).get_active_material(0) as StandardMaterial3D


func _colour_gap(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


func test_ready_runs_clean_without_any_collision() -> void:
	assert_eq(tissue.find_children("*", "CollisionObject3D", true, false).size(), 0,
		"shots, the camera arm and bacteria pass to the wall behind it")
	assert_false((tissue as Node) is CollisionObject3D)
	assert_push_warning_count(0)


func test_starts_alive_at_full_health() -> void:
	assert_almost_eq(tissue.health_fraction(), 1.0, 0.0001)


func test_damage_feeds_its_own_unit_only() -> void:
	tissue.apply_damage(10.0)
	var unit := field.health_of(INDEX)
	assert_almost_eq(unit.current, unit.max_health - 10.0, 0.0001)
	for i in field.unit_count():
		if i != INDEX:
			assert_eq(field.health_of(i).current, field.health_of(i).max_health, "unit %d untouched" % i)
	assert_gt(tissue.health_fraction(), 0.0)


func test_takes_the_shared_damage_contract_with_a_direction() -> void:
	tissue.apply_damage(10.0, Vector3.FORWARD)
	assert_almost_eq(field.health_of(INDEX).current, field.health_of(INDEX).max_health - 10.0, 0.0001)


func test_the_killing_blow_kills_its_unit_and_more_damage_is_harmless() -> void:
	tissue.apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	assert_eq(tissue.health_fraction(), 0.0)
	assert_false(INDEX in field.living_indices())
	assert_eq(field.living_indices().size(), field.unit_count() - 1)
	tissue.apply_damage(10.0)
	assert_eq(field.health_of(INDEX).current, 0.0)


func test_reads_alive_then_dead() -> void:
	var alive := _material(tissue)
	var alive_colour := alive.albedo_color
	var alive_glow := alive.emission_energy_multiplier if alive.emission_enabled else 0.0
	var alive_depth := (tissue.get_node("Visual") as Node3D).scale.z
	tissue.apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	var dead := _material(tissue)
	assert_gt(_colour_gap(alive_colour, dead.albedo_color), 0.4, "dead tissue changes colour clearly")
	assert_gt(alive_glow, 0.0, "living tissue glows")
	assert_eq(dead.emission_energy_multiplier if dead.emission_enabled else 0.0, 0.0, "dead tissue is unlit")
	assert_lt((tissue.get_node("Visual") as Node3D).scale.z, alive_depth, "and has collapsed into the wall")


func test_damage_shows_before_death() -> void:
	var before := _material(tissue).albedo_color
	tissue.apply_damage(TissueField.DEFAULT_UNIT_HEALTH * 0.5)
	assert_gt(_colour_gap(before, _material(tissue).albedo_color), 0.1, "a half-eaten unit looks hurt")
	assert_gt(tissue.health_fraction(), 0.0)


func test_each_tissue_shows_its_own_state() -> void:
	var other: Tissue = TISSUE.instantiate()
	other.setup(field, INDEX + 1)
	add_child_autofree(other)
	tissue.apply_damage(TissueField.DEFAULT_UNIT_HEALTH)
	assert_gt(_colour_gap(_material(tissue).albedo_color, _material(other).albedo_color), 0.4)


func test_alive_reads_apart_from_the_wall_and_the_bacterium() -> void:
	var colour := _material(tissue).albedo_color
	var arena: Node = load("res://scenes/lung_arena.tscn").instantiate()
	var wall := (arena.get_node("Sac/Chamber") as CSGSphere3D).material as ShaderMaterial
	assert_gt(_colour_gap(colour, wall.get_shader_parameter("base_color")), 0.3, "not the pink wall")
	assert_gt(_colour_gap(colour, wall.get_shader_parameter("line_color")), 0.3, "not the wall grid")
	arena.free()
	var bacterium: Node = load("res://scenes/bacterium.tscn").instantiate()
	var green := (bacterium.get_node("Visual/Cell/Body") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
	assert_gt(_colour_gap(colour, green.albedo_color), 0.4, "not the bacterium")
	bacterium.free()


func test_bite_point_sits_in_front_of_the_dome() -> void:
	tissue.global_transform = Transform3D(Basis.looking_at(Vector3.LEFT), Vector3(5, 0, 0))
	var expected := Vector3(5, 0, 0) + Vector3.LEFT * Tissue.BITE_OFFSET
	assert_almost_eq(tissue.bite_point(), expected, Vector3.ONE * 0.0001)
	assert_between(Tissue.BITE_OFFSET, 0.6, 1.5, "off the dome, but a bacterium holding 1.1 m off it is still near the wall")
