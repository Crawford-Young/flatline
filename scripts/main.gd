extends Node3D
## Root of the game and owner of the run loop: the lung arena with the player at its spawn, 12
## tissue units spread over the chamber wall (one TissueField), and bacteria spawned in waves by the
## WaveDirector. Every physics tick it points each bacterium at the player (inside AGGRO_RADIUS) or
## the nearest living tissue, ticks oxygen from the healthy tissue fraction and the run clock, and
## ends the run once, on the player's death or hypoxia. After the end nothing spawns, bites or
## steers and the player stops responding; the tree is never paused (the ride probe keeps running).
## The RunHud shows the HUD reads every frame; at the end the EndScreen comes up, and its Restart
## reloads the running scene (main.tscn, or the ride probe around it), a fresh launch.

signal run_ended(reason: RunState.EndReason, survival_time: float)

const BACTERIUM := preload("res://scenes/bacterium.tscn")
const TISSUE := preload("res://scenes/tissue.tscn")

const AGGRO_RADIUS := 8.0  ## m; a bacterium this close to the player attacks it instead of tissue
const TISSUE_RADIUS := 29.8  ## m from the chamber centre: on the 30 m wall (its facets sit 29.6-30 m out)
const TISSUE_TURN_DEG := Vector3(62.0, 295.0, 0.0)  ## spread turn that keeps every unit off pockets and pillars
const SPAWN_POINT_COUNT := 16
const SPAWN_RADIUS := 22.0  ## m from the centre: open water, inside the tissue and clear of the cover blobs
const SPAWN_TURN_DEG := Vector3(115.0, 260.0, 0.0)  ## spread turn that keeps every point clear of the pillars
const SPAWN_MIN_PLAYER_DISTANCE := 12.0  ## m; never spawn on the player (beyond aggro, so it goes for tissue)
const SPAWN_SEPARATION := 2.0  ## m; a point is taken while any bacterium is nearer than this

var tissue_field := TissueField.new()
var wave_director := WaveDirector.new()
var oxygen := Oxygen.new()
var run_state := RunState.new()

var _tissues: Array[Tissue] = []
var _bacteria: Array[Bacterium] = []
var _spawn_points: Array[Vector3] = []
var _spawn_cursor := 0
var _pending_spawns := 0

## What Restart calls; the tree's reload_current_scene (tests swap it, a reload under GUT would
## replace the test runner).
var reload_scene: Callable

@onready var _player: Player = $Player
@onready var _hud: RunHud = $RunHud
@onready var _end_screen: EndScreen = $EndScreen
@onready var _spawn: Marker3D = $LungArena/PlayerSpawn
@onready var _chamber: Node3D = $LungArena/Sac/Chamber
@onready var _tissue_root: Node3D = $Tissue
@onready var _bacteria_root: Node3D = $Bacteria


func _ready() -> void:
	_player.global_position = _spawn.global_position
	_player.died.connect(_on_player_died)
	var centre := _chamber.global_position
	_place_tissue(centre)
	for direction in SphereSpread.directions(SPAWN_POINT_COUNT, _turn(SPAWN_TURN_DEG)):
		_spawn_points.append(centre + direction * SPAWN_RADIUS)
	reload_scene = get_tree().reload_current_scene
	_end_screen.restart_requested.connect(restart)
	_show_hud()


func _process(_delta: float) -> void:
	_show_hud()


func _physics_process(delta: float) -> void:
	if run_state.is_ended():
		return
	run_state.tick(delta)
	oxygen.tick(delta, tissue_field.healthy_fraction())
	if oxygen.is_depleted():
		_end(RunState.EndReason.HYPOXIA)
		return
	_pending_spawns += wave_director.tick(delta)
	_spawn_pending()
	_steer_bacteria()


# --- what the HUD reads ---

func player_health() -> float:
	return _player.health.current


func oxygen_level() -> float:
	return oxygen.level


func dash_charges() -> int:
	return _player.dash.stamina.charges()


func wave_number() -> int:
	return wave_director.wave_number


func elapsed_time() -> float:
	return run_state.elapsed


func spawn_points() -> Array[Vector3]:
	return _spawn_points.duplicate()


# --- the loop ---

func _place_tissue(centre: Vector3) -> void:
	var directions := SphereSpread.directions(tissue_field.unit_count(), _turn(TISSUE_TURN_DEG))
	for i in directions.size():
		var tissue: Tissue = TISSUE.instantiate()
		tissue.name = "Tissue%d" % i
		tissue.setup(tissue_field, i)
		var inward := -directions[i]
		var up := Vector3.RIGHT if absf(inward.y) > 0.99 else Vector3.UP
		# Local -Z faces into the chamber, so the dome bulges inward and the bite point is in open water.
		tissue.transform = Transform3D(Basis.looking_at(inward, up), centre + directions[i] * TISSUE_RADIUS)
		_tissue_root.add_child(tissue)
		_tissues.append(tissue)


## Releases as many owed spawns as there are free points; the rest wait for bacteria to swim off.
func _spawn_pending() -> void:
	var occupied: Array[Vector3] = []
	for other in get_tree().get_nodes_in_group(Bacterium.GROUP):
		occupied.append((other as Node3D).global_position)
	while _pending_spawns > 0:
		var i := SpawnPicker.pick(_spawn_points, _spawn_cursor, _player.global_position,
			SPAWN_MIN_PLAYER_DISTANCE, occupied, SPAWN_SEPARATION)
		if i == SpawnPicker.NONE:
			return
		var bacterium: Bacterium = BACTERIUM.instantiate()
		bacterium.position = _spawn_points[i]
		bacterium.died.connect(_on_bacterium_died)
		_bacteria_root.add_child(bacterium)
		_bacteria.append(bacterium)
		occupied.append(_spawn_points[i])
		_spawn_cursor = i + 1
		_pending_spawns -= 1


func _steer_bacteria() -> void:
	var living := tissue_field.living_indices()
	var bite_points: Array[Vector3] = []
	for i in living:
		bite_points.append(_tissues[i].bite_point())
	var player_position := _player.global_position
	for bacterium in _bacteria:
		var pick := EnemyTargeting.pick(bacterium.global_position, player_position, AGGRO_RADIUS, bite_points)
		if pick == EnemyTargeting.PLAYER:
			bacterium.set_target(player_position, _player)
		else:
			bacterium.set_target(bite_points[pick], _tissues[living[pick]])


func _end(reason: RunState.EndReason) -> void:
	if not run_state.end(reason):
		return
	_pending_spawns = 0
	for bacterium in _bacteria:
		bacterium.clear_target()
	_player.velocity = Vector3.ZERO
	_player.set_physics_process(false)
	_player.set_process_unhandled_input(false)
	_end_screen.show_end(reason, run_state.elapsed)
	run_ended.emit(reason, run_state.elapsed)


func restart() -> void:
	reload_scene.call()


func _show_hud() -> void:
	_hud.show_run(player_health(), _player.health.max_health, oxygen_level(), Oxygen.MAX_LEVEL,
		wave_number(), elapsed_time(), dash_charges(), _player.dash.stamina.max_charges)
	var weapon := _player.weapon
	_hud.show_ammo(weapon.rounds_left(), weapon.magazine_size, weapon.is_reloading(), weapon.reload_progress())


func _on_player_died() -> void:
	_end(RunState.EndReason.PLAYER_DEAD)


func _on_bacterium_died(bacterium: Bacterium) -> void:
	_bacteria.erase(bacterium)
	wave_director.notify_enemy_killed()
	run_state.add_kill()


static func _turn(degrees: Vector3) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(degrees.x), deg_to_rad(degrees.y), deg_to_rad(degrees.z)))
