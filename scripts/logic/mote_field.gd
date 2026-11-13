class_name MoteField
extends RefCounted
## Deterministic points spread uniformly through a sphere — the static motes that make
## speed and direction legible while swimming.


static func scatter(count: int, radius: float, seed_value: int) -> PackedVector3Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var points := PackedVector3Array()
	while points.size() < count:
		var p := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if p.length_squared() <= 1.0:
			points.append(p * radius)
	return points
