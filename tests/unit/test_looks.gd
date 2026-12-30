extends GutTest
## The looks to pick from: L steps through them in a running game, and only what is drawn changes.

const Looks := preload("res://scripts/looks/looks.gd")
const MAIN := preload("res://scenes/main.tscn")
const BACTERIUM := preload("res://scenes/bacterium.tscn")

var game: Node
var looks: Looks


func before_each() -> void:
	FirstRun.over = true  # test_opening_guide has the first run
	Looks.chosen = "now"
	game = MAIN.instantiate()
	looks = Looks.new()
	looks.dress(game)
	add_child_autofree(game)
	add_child_autofree(looks)
	game.set_physics_process(false)


func after_all() -> void:
	Looks.chosen = "now"


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	looks._unhandled_key_input(event)


func _wall(name := "Chamber") -> ShaderMaterial:
	return game.get_node("LungArena/Sac/" + name).get("material")


func _bacterium() -> Bacterium:
	var bacterium: Bacterium = BACTERIUM.instantiate()
	game.get_node("Bacteria").add_child(bacterium)
	bacterium.set_physics_process(false)
	return bacterium


## Everything a look sets, as text.
func _drawn() -> String:
	var rows := []
	for name in ["Chamber", "PillarA", "BlobA"]:
		var material := _wall(name)
		rows.append(material.shader.resource_path)
		for uniform in material.shader.get_shader_uniform_list():
			rows.append([uniform.name, material.get_shader_parameter(uniform.name)])
	var environment: Environment = game.get_node("LungArena/WorldEnvironment").environment
	for property in environment.get_property_list():
		if property.usage & PROPERTY_USAGE_STORAGE:
			rows.append([property.name, environment.get(property.name)])
	for name in ["KeyLight", "FillLow", "FillWest"]:
		var light: Light3D = game.get_node("LungArena/" + name)
		rows.append([light.light_color, light.light_energy])
	rows.append(game.get_node("LungArena/Motes").material_override.albedo_color)
	return str(rows)


func test_l_steps_through_all_four_and_names_each() -> void:
	var seen := []
	for i in 5:
		seen.append(Looks.chosen)
		assert_string_contains(looks._label.text, Looks.TITLES[Looks.chosen])
		_press(KEY_L)
	assert_eq(seen, ["now", "a", "b", "c", "now"])


func test_other_keys_change_nothing() -> void:
	_press(KEY_R)
	assert_eq(Looks.chosen, "now")


func test_a_look_draws_the_walls_with_its_own_shader_and_colours() -> void:
	var drawn := {}
	for name: String in Looks.TITLES:
		looks.show_look(name)
		drawn[_drawn()] = name
	assert_eq(drawn.size(), 4, "every look sets the arena differently")


func test_a_full_round_brings_todays_look_back_exactly() -> void:
	var bacterium := _bacterium()
	var tissue: Tissue = game.get_node("Tissue").get_child(0)
	var before := [_drawn(), bacterium._material.albedo_color, bacterium._body.mesh, tissue._visual.mesh,
		bacterium.get_node("Visual/Cell/Flagellum").position]
	for i in 4:
		_press(KEY_L)
	assert_eq([_drawn(), bacterium._material.albedo_color, bacterium._body.mesh, tissue._visual.mesh,
		bacterium.get_node("Visual/Cell/Flagellum").position], before)
	assert_false(bacterium.get_node("Visual/Cell/Slime").visible)


func test_bacteria_and_tissue_already_there_change_too_and_keep_their_state() -> void:
	var bacterium := _bacterium()
	var tissue: Tissue = game.get_node("Tissue").get_child(0)
	tissue.apply_damage(100000.0)
	var plain := bacterium._body.mesh
	var dead := tissue._material.albedo_color
	looks.show_look("a")
	assert_ne(bacterium._body.mesh, plain)
	assert_true(bacterium.get_node("Visual/Cell/Slime").visible)
	assert_eq(tissue._material.albedo_color, dead, "the dead unit stays dead")
	assert_eq(tissue._visual.material_override, tissue._material)
	assert_eq(_bacterium()._body.mesh, bacterium._body.mesh, "one spawned later looks the same")


func test_the_dying_lung_drains_the_look_on_screen() -> void:
	looks.show_look("b")
	var healthy: Color = _wall().get_shader_parameter("base_color")
	game.get_node("LungArena").show_loss(1.0)
	assert_ne(_wall().get_shader_parameter("base_color"), healthy)
	looks.show_look("c")
	var fresh: Color = _wall().get_shader_parameter("base_color")
	game.get_node("LungArena").show_loss(0.0)
	assert_eq(_wall().get_shader_parameter("base_color"), fresh, "and not back to the look before")


func test_the_pillars_keep_a_faint_outline_in_every_look() -> void:
	for name: String in Looks.TITLES:
		looks.show_look(name)
		game.get_node("LungArena").show_loss(1.0)
		for shape in ["PillarA", "BlobA"]:
			assert_gt(_wall(shape).get_shader_parameter("edge_glow"), 0.0, "%s in %s" % [shape, name])
			assert_eq(_wall(shape).get_shader_parameter("loss"), 1.0)
		var on_walls: Variant = _wall().get_shader_parameter("edge_glow")
		assert_true(on_walls == null or on_walls == 0.0, "none on the walls in %s" % name)


func test_collision_is_the_same_in_every_look() -> void:
	var sac: CSGShape3D = game.get_node("LungArena/Sac")
	await wait_physics_frames(2)
	var faces := sac.bake_collision_shape().get_faces()
	for name in ["a", "b", "c"]:
		looks.show_look(name)
		assert_eq(sac.bake_collision_shape().get_faces(), faces, name)
