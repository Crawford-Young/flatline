extends RefCounted
## The ride probe's capture document: header (tunables in effect, tick rate, sample count),
## one sample per physics tick, and every fire and dash event. Serialises to JSON for analyze-ride.mjs.

const PROBE_NAME := "ride_probe"
const FORMAT_VERSION := 2

var _header: Dictionary
var _samples: Array[Dictionary] = []
var _fires: Array[Dictionary] = []
var _dashes: Array[Dictionary] = []


func _init(swim: SwimMotion, weapon: Weapon, dash: Dash, tick_hz: int, started: String) -> void:
	_header = {
		"probe": PROBE_NAME,
		"version": FORMAT_VERSION,
		"started": started,
		"tick_hz": tick_hz,
		"swim": {"max_speed": swim.max_speed, "acceleration": swim.acceleration, "braking": swim.braking},
		"weapon": {"fire_rate": weapon.fire_rate, "damage": weapon.damage, "projectile_speed": weapon.projectile_speed},
		"dash": {"speed": dash.speed, "duration": dash.duration, "cooldown": dash.cooldown},
	}


func add_sample(t: float, pos: Vector3, vel: Vector3, wish: Vector3, yaw: float, pitch: float) -> void:
	_samples.append({
		"t": t, "pos": _vec(pos), "vel": _vec(vel), "speed": vel.length(),
		"wish": _vec(wish), "yaw": yaw, "pitch": pitch})


func add_fire(t: float, origin: Vector3, direction: Vector3) -> void:
	_fires.append({"t": t, "origin": _vec(origin), "dir": _vec(direction)})


func add_dash(t: float, origin: Vector3, direction: Vector3) -> void:
	_dashes.append({"t": t, "origin": _vec(origin), "dir": _vec(direction)})


func sample_count() -> int:
	return _samples.size()


func to_dict() -> Dictionary:
	var header := _header.duplicate(true)
	header["sample_count"] = _samples.size()
	return {"header": header, "samples": _samples, "fires": _fires, "dashes": _dashes}


func to_json() -> String:
	return JSON.stringify(to_dict())


static func _vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
