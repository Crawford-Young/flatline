extends RefCounted
## The ride probe's capture document: header (tunables in effect, tick rate, sample count, display), one
## sample per physics tick (player motion, dash stamina and run state), every fire and dash, and the run's events
## (wave starts, spawns, shot hits, reloads, kills, damage to the player and tissue, tissue deaths, run end,
## window size changes, looks), each stamped with simulated time t. Beside them, on the real clock, the time every
## drawn frame took. Serialises to JSON for analyze-ride.mjs.

const PROBE_NAME := "ride_probe"
## v8: the header names the `rules` played and holds their numbers, and a `tissue_healed` event names a unit that
## came back to full. v7: a `look` event names the look drawn from then on, and from which entry of `frames`.
## v6: the header gains `display`, a resize is a `window` event, and `frames` holds one entry per drawn
## frame in each of three columns, in whole µs: `frame_us` from the frame before to this one, `cpu_us` and
## `gpu_us` the render times known by then. The engine reports those a few frames late, and 0 for the GPU
## when it has none. v5 added the magazine and reloads, v4 the stamina.
const FORMAT_VERSION := 8
const VSYNC_MODES: Array[String] = ["disabled", "enabled", "adaptive", "mailbox"]  ## by DisplayServer.VSyncMode

var _header: Dictionary
var _samples: Array[Dictionary] = []
var _fires: Array[Dictionary] = []
var _dashes: Array[Dictionary] = []
var _events: Array[Dictionary] = []
var _frame_us := PackedInt32Array()
var _cpu_us := PackedInt32Array()
var _gpu_us := PackedInt32Array()
var _frame_end := 0  ## µs, real clock
var _frame_loop := -1


func _init(swim: SwimMotion, weapon: Weapon, dash: Dash, tick_hz: int, started: String,
		waves: WaveDirector, tissue: TissueField, oxygen: Oxygen, player_health: Health,
		aggro_radius: float, rules: Dictionary) -> void:
	_header = {
		"probe": PROBE_NAME,
		"version": FORMAT_VERSION,
		"started": started,
		"tick_hz": tick_hz,
		"swim": {
			"max_speed": swim.max_speed, "acceleration": swim.acceleration, "braking": swim.braking,
			"overspeed_drag": swim.overspeed_drag},
		"weapon": {
			"fire_rate": weapon.fire_rate, "damage": weapon.damage, "projectile_speed": weapon.projectile_speed,
			"magazine_size": weapon.magazine_size, "reload_time": weapon.reload_time},
		"dash": {
			"speed": dash.speed, "duration": dash.duration, "min_gap": dash.min_gap,
			"charges": dash.stamina.max_charges, "refill_time": dash.stamina.refill_time},
		"bacterium": {
			"speed": Bacterium.SPEED, "max_health": Bacterium.MAX_HEALTH,
			"attack_damage": Bacterium.ATTACK_DAMAGE, "attack_interval": Bacterium.ATTACK_INTERVAL,
			"attack_reach": Bacterium.ATTACK_REACH, "aggro_radius": aggro_radius},
		"waves": {
			"base_count": waves.base_count, "growth": waves.growth, "spawn_interval": waves.spawn_interval,
			"intermission": waves.intermission, "initial_delay": waves.initial_delay},
		"tissue": {
			"count": tissue.unit_count(),
			"unit_health": tissue.health_of(0).max_health if tissue.unit_count() > 0 else 0.0},
		"oxygen": {
			"supply_rate": oxygen.supply_rate, "consumption_rate": oxygen.consumption_rate,
			"max_level": Oxygen.MAX_LEVEL},
		"rules": {
			"name": rules.name, "heals": rules.heals, "wave_limit": rules.wave_limit, "marks_bites": rules.marks_bites},
		"player": {"max_health": player_health.max_health},
		"display": {
			"adapter": RenderingServer.get_video_adapter_name(),
			"renderer": "%s (%s)" % [
				RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name()],
			"window": _size(DisplayServer.window_get_size()),
			"refresh_hz": known_rate(DisplayServer.screen_get_refresh_rate()),
			"vsync": VSYNC_MODES[DisplayServer.window_get_vsync_mode()]},
	}


func add_sample(t: float, pos: Vector3, vel: Vector3, wish: Vector3, yaw: float, pitch: float,
		health: float, oxygen: float, wave: int, bacteria: int, tissue: int, stamina: int, ammo: int) -> void:
	_samples.append({
		"t": t, "pos": _vec(pos), "vel": _vec(vel), "speed": vel.length(),
		"wish": _vec(wish), "yaw": yaw, "pitch": pitch,
		"health": health, "oxygen": oxygen, "wave": wave, "bacteria": bacteria, "tissue": tissue,
		"stamina": stamina, "ammo": ammo})


func add_fire(t: float, origin: Vector3, direction: Vector3) -> void:
	_fires.append({"t": t, "origin": _vec(origin), "dir": _vec(direction)})


func add_dash(t: float, origin: Vector3, direction: Vector3) -> void:
	_dashes.append({"t": t, "origin": _vec(origin), "dir": _vec(direction)})


## `manual`: from the reload key; false for the reload the emptying shot started.
func add_reload(t: float, manual: bool) -> void:
	_events.append({"t": t, "type": "reload", "manual": manual})


func add_wave_start(t: float, wave: int) -> void:
	_events.append({"t": t, "type": "wave_start", "wave": wave})


## `id` numbers bacteria in spawn order within this capture; kills and hits refer to it.
func add_spawn(t: float, id: int, pos: Vector3, wave: int) -> void:
	_events.append({"t": t, "type": "spawn", "id": id, "pos": _vec(pos), "wave": wave})


## A player shot that damaged something: `target` is its kind, `id` the bacterium's (-1 for none).
func add_hit(t: float, target: String, damage: float, id: int) -> void:
	_events.append({"t": t, "type": "hit", "target": target, "damage": damage, "id": id})


func add_kill(t: float, id: int) -> void:
	_events.append({"t": t, "type": "kill", "id": id})


## `amount` is the bite as dealt; `health` is what the player has left after it.
func add_player_damage(t: float, amount: float, health: float) -> void:
	_events.append({"t": t, "type": "player_damage", "amount": amount, "health": health})


func add_tissue_damage(t: float, unit: int, amount: float, health: float) -> void:
	_events.append({"t": t, "type": "tissue_damage", "unit": unit, "amount": amount, "health": health})


func add_tissue_death(t: float, unit: int) -> void:
	_events.append({"t": t, "type": "tissue_death", "unit": unit})


func add_tissue_healed(t: float, unit: int) -> void:
	_events.append({"t": t, "type": "tissue_healed", "unit": unit})


func add_run_end(t: float, reason: String, survival_time: float) -> void:
	_events.append({"t": t, "type": "run_end", "reason": reason, "survival_time": survival_time})


func add_window(t: float, size: Vector2i) -> void:
	_events.append({"t": t, "type": "window", "size": _size(size)})


## `look` is what the game is drawn in from the next frame on.
func add_look(t: float, look: String) -> void:
	_events.append({"t": t, "type": "look", "look": look, "frame": _frame_us.size()})


## Call after each drawn frame. `loop` counts the engine's main loops: when it skips one, nothing was
## drawn in between (a minimised window), and that time is no frame.
func add_frame(now_us: int, loop: int, cpu_ms: float, gpu_ms: float) -> void:
	if loop == _frame_loop + 1 and _frame_loop >= 0:
		_frame_us.append(now_us - _frame_end)
		_cpu_us.append(roundi(cpu_ms * 1000.0))
		_gpu_us.append(roundi(gpu_ms * 1000.0))
	_frame_end = now_us
	_frame_loop = loop


func sample_count() -> int:
	return _samples.size()


func event_count() -> int:
	return _events.size()


func to_dict() -> Dictionary:
	var header := _header.duplicate(true)
	header["sample_count"] = _samples.size()
	return {
		"header": header, "samples": _samples, "fires": _fires, "dashes": _dashes, "events": _events,
		"frames": {"frame_us": _frame_us, "cpu_us": _cpu_us, "gpu_us": _gpu_us}}


func to_json() -> String:
	return JSON.stringify(to_dict())


## The captures folder: the project's own from source, the user data folder in an exported build,
## where res:// is read-only.
static func capture_dir(packaged: bool) -> String:
	return "user://captures" if packaged else "res://captures"


## A globalized path as `system` (OS.get_name) writes it; Godot's own always use forward slashes.
static func shown_path(path: String, system: String) -> String:
	return path.replace("/", "\\") if system == "Windows" else path


## Where to write a capture: `dir`/ride_<stamp>.json, or ride_<stamp>_<n>.json (n from 2) when an
## earlier run in the same second already took that name.
static func free_path(dir: String, stamp: String) -> String:
	var path := dir.path_join("ride_%s.json" % stamp)
	var n := 2
	while FileAccess.file_exists(path):
		path = dir.path_join("ride_%s_%d.json" % [stamp, n])
		n += 1
	return path


## Writes the whole text, making the folder if it is gone. False when it can't, and then no half file stays.
static func write_file(path: String, text: String) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(text)
	file.close()  # a full disk can show only when the last of it goes out, so the size is checked too
	if written and FileAccess.get_size(path) == text.to_utf8_buffer().size():
		return true
	DirAccess.remove_absolute(path)
	return false


## Whether a ride can be saved in `dir`, tried with the file that keeps the editor out of it.
static func can_write(dir: String) -> bool:
	return write_file(dir.path_join(".gdignore"), "Keeps the Godot editor out of the rides.\n")


## A virtual screen can report NaN, which JSON cannot hold.
static func known_rate(hz: float) -> float:
	return hz if is_finite(hz) else -1.0


static func _size(v: Vector2i) -> Array:
	return [v.x, v.y]


static func _vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
