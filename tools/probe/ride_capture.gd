extends RefCounted
## The ride probe's capture document: header (tunables in effect, tick rate, sample count), one
## sample per physics tick (player motion, dash stamina and run state), every fire and dash, and the run's events
## (wave starts, spawns, shot hits, reloads, kills, damage to the player and tissue, tissue deaths, run end),
## each stamped with simulated time t. Serialises to JSON for analyze-ride.mjs.

const PROBE_NAME := "ride_probe"
## v5: the header weapon gains magazine_size and reload_time; every sample carries `ammo` (rounds
## left) and every reload start is a `reload` event (manual or automatic). v4 added the stamina.
const FORMAT_VERSION := 5

var _header: Dictionary
var _samples: Array[Dictionary] = []
var _fires: Array[Dictionary] = []
var _dashes: Array[Dictionary] = []
var _events: Array[Dictionary] = []


func _init(swim: SwimMotion, weapon: Weapon, dash: Dash, tick_hz: int, started: String,
		waves: WaveDirector, tissue: TissueField, oxygen: Oxygen, player_health: Health,
		aggro_radius: float) -> void:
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
		"player": {"max_health": player_health.max_health},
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


func add_run_end(t: float, reason: String, survival_time: float) -> void:
	_events.append({"t": t, "type": "run_end", "reason": reason, "survival_time": survival_time})


func sample_count() -> int:
	return _samples.size()


func event_count() -> int:
	return _events.size()


func to_dict() -> Dictionary:
	var header := _header.duplicate(true)
	header["sample_count"] = _samples.size()
	return {"header": header, "samples": _samples, "fires": _fires, "dashes": _dashes, "events": _events}


func to_json() -> String:
	return JSON.stringify(to_dict())


## The captures folder: the project's own from source, the user data folder in an exported build,
## where res:// is read-only.
static func capture_dir(packaged: bool) -> String:
	return "user://captures" if packaged else "res://captures"


## Where to write a capture: `dir`/ride_<stamp>.json, or ride_<stamp>_<n>.json (n from 2) when an
## earlier run in the same second already took that name.
static func free_path(dir: String, stamp: String) -> String:
	var path := dir.path_join("ride_%s.json" % stamp)
	var n := 2
	while FileAccess.file_exists(path):
		path = dir.path_join("ride_%s_%d.json" % [stamp, n])
		n += 1
	return path


static func _vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
