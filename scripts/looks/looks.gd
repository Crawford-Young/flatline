extends CanvasLayer
## Draws a running game in one of the looks to pick from, and steps to the next one when L is pressed:
## today's greybox, then A, B and C. It swaps materials, lights and the drawn shapes of the bacteria and
## the tissue, in place. No collision, no rule and no number of the run changes. A label names the look.
##
## Call dress() on the game before it enters the tree, then add this node beside it. The look outlives a
## restart; `--look=a` on the command line picks the first one.

signal changed(name: String)

const NEXT_KEY := KEY_L
const TITLES := {"now": "Today's look", "a": "Look A: living tissue", "b": "Look B: light through a thin wall",
	"c": "Look C: electron microscope"}
const BACTERIUM := preload("res://scenes/bacterium.tscn")
const TISSUE := preload("res://scenes/tissue.tscn")
const WALL := preload("res://assets/looks/wall.gdshader")
const FLAGELLUM := preload("res://assets/looks/flagellum.gdshader")
const CELLS := preload("res://assets/looks/tissue_cells.png")
const SLOPES := preload("res://assets/looks/tissue_slopes.png")
const Slime := preload("res://scripts/looks/slime.gd")
const LookBook := preload("res://scripts/looks/look_book.gd")

static var chosen := ""  ## the look shown now, kept over a restart

var _game: Node
var _arena: LungArena
var _surfaces := {}  # look -> { "wall", "fibre", "blob": ShaderMaterial }, never drawn, only copied from
var _drawn := {}  # the same three as the arena draws them: every switch rewrites them
var _settings := {}  # look -> [[object, property, value], ...] for the light, the haze and the motes
var _bodies := {}  # look -> { "mesh", "skin", "tail", "tail_skin", "tail_at", "slime" (a Color, or null) }
var _tissues := {}  # look -> { "mesh", "skin" }
var _slime := _slime_mesh()
var _label := Label.new()


func _init() -> void:
	if chosen.is_empty():
		chosen = _asked()


## The word after `--look=` on the command line.
func _asked() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--look="):
			var word := argument.trim_prefix("--look=")
			return word if TITLES.has(word) else "now"
	return "now"


func dress(game: Node) -> void:
	_game = game
	_arena = game.get_node("LungArena")
	_remember_greybox()
	for name: String in ["a", "b", "c"]:
		_prepare(name, LookBook.named(name))
	for shape in _arena.get_node("Sac").get_children():
		var role := _role(shape)
		if not _drawn.has(role):
			_drawn[role] = ShaderMaterial.new()
		shape.set("material", _drawn[role])
	_dress_arena()
	game.get_node("Bacteria").child_entered_tree.connect(_dress_bacterium)
	game.get_node("Tissue").child_entered_tree.connect(_dress_tissue)


func _ready() -> void:
	layer = 1
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_label.position += Vector2(-16.0, 12.0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	_name_look()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key.pressed and not key.echo and key.physical_keycode == NEXT_KEY:
		var names := TITLES.keys()
		show_look(names[(names.find(chosen) + 1) % names.size()])


func show_look(name: String) -> void:
	chosen = name
	_dress_arena()
	_arena.remember_healthy()
	for node in _game.get_node("Bacteria").get_children():
		if node is Bacterium:
			_dress_bacterium(node)
			node.wear_skin()
	for node in _game.get_node("Tissue").get_children():
		_dress_tissue(node)
		node.wear_skin()
	_name_look()
	changed.emit(name)


func _name_look() -> void:
	_label.text = "%s\nL: next look" % TITLES[chosen]


func _role(shape: Node) -> String:
	if shape.name.begins_with("Pillar"):
		return "fibre"
	return "blob" if shape.name.begins_with("Blob") else "wall"


func _remember_greybox() -> void:
	_surfaces.now = {}
	for shape in _arena.get_node("Sac").get_children():
		_surfaces.now[_role(shape)] = shape.get("material")
	var cell: Node = BACTERIUM.instantiate()
	var body := cell.get_node("Visual/Cell/Body") as MeshInstance3D
	var tail := cell.get_node("Visual/Cell/Flagellum") as MeshInstance3D
	_bodies.now = {"mesh": body.mesh, "skin": body.get_surface_override_material(0), "tail": tail.mesh,
		"tail_skin": tail.get_surface_override_material(0), "tail_at": tail.position.z, "slime": null}
	cell.free()
	var tissue: Node = TISSUE.instantiate()
	var visual := tissue.get_node("Visual") as MeshInstance3D
	_tissues.now = {"mesh": visual.mesh, "skin": visual.get_surface_override_material(0)}
	tissue.free()
	_settings.now = []
	for name: String in ["a", "b", "c"]:
		for setting in _settings_of(LookBook.named(name)):
			_settings.now.append([setting[0], setting[1], setting[0].get(setting[1])])


func _prepare(name: String, look: Dictionary) -> void:
	_surfaces[name] = {"wall": _wall_material(look.wall), "blob": _wall_material(look.cover),
		"fibre": _wall_material(look.cover.merged(look.fibre, true))}
	_settings[name] = _settings_of(look)
	var body := _rod(look.bacterium)
	var tail := _tail(look.bacterium)
	_bodies[name] = {"mesh": body, "skin": body.material, "tail": tail, "tail_skin": tail.material,
		"tail_at": 0.8, "slime": look.bacterium.slime}
	_tissues[name] = {"mesh": _tissues.a.mesh if _tissues.has("a") else _lobed_dome(), "skin": _dome_skin(look.tissue)}


func _settings_of(look: Dictionary) -> Array:
	var settings := []
	var environment := (_arena.get_node("WorldEnvironment") as WorldEnvironment).environment
	for key: String in look.environment:
		settings.append([environment, key, look.environment[key]])
	for light: String in look.lights:
		for key: String in look.lights[light]:
			settings.append([_arena.get_node(light), key, look.lights[light][key]])
	settings.append([_arena.get_node("Motes").material_override, "albedo_color", look.motes])
	return settings


## Rewrites the arena's materials instead of giving it others, which would make it build its mesh again.
func _dress_arena() -> void:
	for role: String in _drawn:
		var from: ShaderMaterial = _surfaces[chosen][role]
		var to: ShaderMaterial = _drawn[role]
		to.shader = from.shader
		for uniform in from.shader.get_shader_uniform_list():
			to.set_shader_parameter(uniform.name, from.get_shader_parameter(uniform.name))
	for setting: Array in _settings.now + _settings[chosen]:
		setting[0].set(setting[1], setting[2])


func _wall_material(values: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = WALL
	material.set_shader_parameter("cells", CELLS)
	material.set_shader_parameter("slopes", SLOPES)
	for key: String in values:
		material.set_shader_parameter(key, values[key])
	return material


func _rod(look: Dictionary) -> CapsuleMesh:
	var skin := StandardMaterial3D.new()  # each bacterium copies it, as it does the greybox one
	skin.albedo_color = look.body
	skin.roughness = look.roughness
	skin.rim_enabled = true
	skin.rim = 0.6
	skin.emission_enabled = true
	skin.emission_energy_multiplier = 0.0
	var rod := CapsuleMesh.new()
	rod.radius = 0.17
	rod.height = 0.68
	rod.radial_segments = 16
	rod.rings = 4
	rod.material = skin
	return rod


func _slime_mesh() -> CapsuleMesh:
	var slime := CapsuleMesh.new()
	slime.radius = 0.36
	slime.height = 0.98
	slime.radial_segments = 20
	slime.rings = 5
	return slime


func _tail(look: Dictionary) -> CylinderMesh:
	var thread := ShaderMaterial.new()
	thread.shader = FLAGELLUM
	thread.set_shader_parameter("colour", look.tail)
	var tail := CylinderMesh.new()
	tail.top_radius = 0.022
	tail.bottom_radius = 0.012
	tail.height = 1.0
	tail.radial_segments = 4
	tail.rings = 16
	tail.cap_top = false
	tail.cap_bottom = false
	tail.material = thread
	return tail


func _dome_skin(look: Dictionary) -> StandardMaterial3D:
	var shade := GradientTexture1D.new()  # dark in the creases between the lobes, bright on top
	shade.width = 64
	shade.use_hdr = true  # a look with dim lights needs the tissue brighter than white
	shade.gradient = Gradient.new()
	shade.gradient.colors = PackedColorArray([look.crease, look.top])
	var skin := StandardMaterial3D.new()  # each tissue unit copies it
	skin.roughness = look.roughness
	skin.rim_enabled = true
	skin.rim = look.rim
	skin.emission_enabled = true
	skin.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	skin.emission_texture = shade
	skin.albedo_texture = shade
	return skin


## Damage numbers enter the same parent, so anything but a bacterium is left alone.
func _dress_bacterium(node: Node) -> void:
	if not node is Bacterium:
		return
	var look: Dictionary = _bodies[chosen]
	var cell := node.get_node("Visual/Cell")
	var body := cell.get_node("Body") as MeshInstance3D
	body.mesh = look.mesh
	body.set_surface_override_material(0, look.skin)
	var tail := cell.get_node("Flagellum") as MeshInstance3D
	tail.mesh = look.tail
	tail.set_surface_override_material(0, look.tail_skin)
	tail.position.z = look.tail_at
	var slime := cell.get_node_or_null("Slime") as Slime
	if slime == null:
		slime = Slime.new()
		slime.name = "Slime"
		slime.bacterium = node
		slime.mesh = _slime
		slime.transform = body.transform
		cell.add_child(slime)
	slime.visible = look.slime != null
	if slime.visible:
		slime.wear(look.slime)


func _dress_tissue(node: Node) -> void:
	var visual := node.get_node("Visual") as MeshInstance3D
	visual.mesh = _tissues[chosen].mesh
	visual.set_surface_override_material(0, _tissues[chosen].skin)


## The tissue unit as a cluster of plump round cells on the wall, within the greybox dome's outline.
func _lobed_dome() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.3
	sphere.height = 2.6
	sphere.radial_segments = 40
	sphere.rings = 20
	var tool := SurfaceTool.new()
	tool.create_from(sphere, 0)
	var data := MeshDataTool.new()
	data.create_from_surface(tool.commit(), 0)
	var bumps := SphereSpread.directions(26, Basis.from_euler(Vector3(0.4, 1.1, 0.2)))
	for i in data.get_vertex_count():
		var way := data.get_vertex(i).normalized()
		var nearest := -1.0
		for bump in bumps:
			nearest = maxf(nearest, way.dot(bump))
		var off := acos(clampf(nearest, -1.0, 1.0)) / 0.42
		var bump := sqrt(maxf(1.0 - off * off, 0.0))
		data.set_vertex(i, way * (1.04 + 0.28 * bump))
		data.set_vertex_uv(i, Vector2(bump, 0.5))
	var mesh := ArrayMesh.new()
	data.commit_to_surface(mesh)
	var smooth := SurfaceTool.new()
	smooth.create_from(mesh, 0)
	smooth.generate_normals()
	return smooth.commit()
