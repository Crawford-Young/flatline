extends Node
## Shows main.tscn in one of the looks to pick from: `just look a`. It instances the game unchanged and
## swaps materials, lights and the drawn shapes of the bacteria and the tissue. No collision, no rule
## and no number of the run changes. `now` is the greybox as it is.

const MAIN := preload("res://scenes/main.tscn")
const WALL := preload("res://assets/looks/wall.gdshader")
const FLAGELLUM := preload("res://assets/looks/flagellum.gdshader")
const CELLS := preload("res://assets/looks/tissue_cells.png")
const Slime := preload("res://scripts/looks/slime.gd")
const LookBook := preload("res://scripts/looks/look_book.gd")

var look := {}

var _greybox: Array[Material] = []  # kept, as the arena's mesh still names them until it is rebuilt
var _rod: CapsuleMesh
var _rod_skin: StandardMaterial3D  # each bacterium copies it, as it does the greybox one
var _slime: CapsuleMesh
var _tail: CylinderMesh
var _dome: ArrayMesh
var _dome_skin: StandardMaterial3D  # each tissue unit copies it


func _ready() -> void:
	var game := MAIN.instantiate()
	look = LookBook.named(_asked())
	if not look.is_empty():
		_dress(game)
	add_child(game)


## The word after `--look=` on the command line.
func _asked() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--look="):
			return argument.trim_prefix("--look=")
	return "now"


func _dress(game: Node) -> void:
	_dress_arena(game.get_node("LungArena"))
	_make_bacterium_parts()
	_make_tissue_parts()
	game.get_node("Bacteria").child_entered_tree.connect(_dress_bacterium)
	game.get_node("Tissue").child_entered_tree.connect(_dress_tissue)


func _dress_arena(arena: Node) -> void:
	var wall := _wall_material(look.wall)
	var fibre := _wall_material(look.cover.merged(look.fibre, true))
	var blob := _wall_material(look.cover)
	for shape in arena.get_node("Sac").get_children():
		_greybox.append(shape.get("material"))
		if shape.name.begins_with("Pillar"):
			shape.set("material", fibre)
		elif shape.name.begins_with("Blob"):
			shape.set("material", blob)
		else:
			shape.set("material", wall)
	var environment := (arena.get_node("WorldEnvironment") as WorldEnvironment).environment
	for key: String in look.environment:
		environment.set(key, look.environment[key])
	for light: String in look.lights:
		for key: String in look.lights[light]:
			arena.get_node(light).set(key, look.lights[light][key])
	(arena.get_node("Motes").material_override as StandardMaterial3D).albedo_color = look.motes


func _wall_material(values: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = WALL
	material.set_shader_parameter("cells", CELLS)
	for key: String in values:
		material.set_shader_parameter(key, values[key])
	return material


func _make_bacterium_parts() -> void:
	_rod = CapsuleMesh.new()
	_rod.radius = 0.17
	_rod.height = 0.68
	_rod_skin = StandardMaterial3D.new()
	_rod_skin.albedo_color = look.bacterium.body
	_rod_skin.roughness = look.bacterium.roughness
	_rod_skin.rim_enabled = true
	_rod_skin.rim = 0.6
	_rod_skin.emission_enabled = true
	_rod_skin.emission_energy_multiplier = 0.0
	_slime = CapsuleMesh.new()
	_slime.radius = 0.36
	_slime.height = 0.98
	_tail = CylinderMesh.new()
	_tail.top_radius = 0.022
	_tail.bottom_radius = 0.012
	_tail.height = 1.0
	_tail.radial_segments = 6
	_tail.rings = 24
	var thread := ShaderMaterial.new()
	thread.shader = FLAGELLUM
	thread.set_shader_parameter("colour", look.bacterium.tail)
	_tail.material = thread


func _make_tissue_parts() -> void:
	_dome = _lobed_dome()
	var shade := GradientTexture1D.new()  # dark in the creases between the lobes, bright on top
	shade.width = 64
	shade.use_hdr = true  # a look with dim lights needs the tissue brighter than white
	shade.gradient = Gradient.new()
	shade.gradient.colors = PackedColorArray([look.tissue.crease, look.tissue.top])
	_dome_skin = StandardMaterial3D.new()
	_dome_skin.roughness = look.tissue.roughness
	_dome_skin.rim_enabled = true
	_dome_skin.rim = look.tissue.rim
	_dome_skin.emission_enabled = true
	_dome_skin.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	_dome_skin.emission_texture = shade
	_dome_skin.albedo_texture = shade


## Damage numbers enter the same parent, so anything but a bacterium is left alone.
func _dress_bacterium(node: Node) -> void:
	if not node is Bacterium:
		return
	var cell := node.get_node("Visual/Cell")
	var body := cell.get_node("Body") as MeshInstance3D
	body.mesh = _rod
	body.set_surface_override_material(0, _rod_skin)
	var slime := Slime.new()
	slime.bacterium = node
	slime.calm = look.bacterium.slime
	slime.mesh = _slime
	slime.transform = body.transform
	cell.add_child(slime)
	var tail := cell.get_node("Flagellum") as MeshInstance3D
	tail.mesh = _tail
	tail.set_surface_override_material(0, null)
	tail.position.z = 0.8


func _dress_tissue(node: Node) -> void:
	var visual := node.get_node("Visual") as MeshInstance3D
	visual.mesh = _dome
	visual.set_surface_override_material(0, _dome_skin)


## The tissue unit as a cluster of plump round cells on the wall, within the greybox dome's outline.
func _lobed_dome() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.3
	sphere.height = 2.6
	sphere.radial_segments = 64
	sphere.rings = 32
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
