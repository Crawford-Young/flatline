extends RefCounted
## The looks to pick from, as numbers: walls, cover, light, bacteria and tissue of each.


static func named(name: String) -> Dictionary:
	return {"a": living(), "b": backlit(), "c": microscope()}.get(name, {})


## A: wet living tissue as a camera inside the lung would show it.
static func living() -> Dictionary:
	return {
		"wall": {"base_color": Color(0.86, 0.62, 0.57), "line_color": Color(0.62, 0.13, 0.13),
			"vein_width": 0.27, "vein_strength": 0.85, "relief": 0.6, "ridge_strength": 0.7, "gloss": 0.75},
		"cover": {"base_color": Color(0.9, 0.78, 0.66), "line_color": Color(0.66, 0.3, 0.26),
			"net_size": 11.0, "vein_width": 0.18, "vein_strength": 0.5, "relief": 0.5, "ridge_strength": 0.4,
			"gloss": 0.6, "pores": 0.0, "deep_net": 0.0, "red_cells": 0.0, "edge_glow": 0.06},
		"fibre": {"stretch": Vector3(1.6, 0.12, 1.6), "vein_strength": 0.6},
		"environment": {"background_color": Color(0.1, 0.03, 0.03), "ambient_light_color": Color(0.8, 0.6, 0.58),
			"ambient_light_energy": 0.35, "fog_light_color": Color(0.36, 0.17, 0.16), "fog_density": 0.012},
		"lights": {"KeyLight": {"light_energy": 1.7}},
		"motes": Color(1, 0.95, 0.88),
		"bacterium": {"body": Color(0.42, 0.75, 0.2), "roughness": 0.35, "slime": Color(0.75, 1.0, 0.55, 0.55),
			"tail": Color(0.4, 0.62, 0.2)},
		"tissue": {"roughness": 0.25, "rim": 0.4, "crease": Color(0.7, 0.5, 0.54), "top": Color(1.25, 1.25, 1.25)}}


## B: the wall so thin that light comes through it, with the blood dark in front.
static func backlit() -> Dictionary:
	return {
		"wall": {"base_color": Color(0.78, 0.4, 0.26), "line_color": Color(0.3, 0.035, 0.05),
			"vein_width": 0.34, "vein_strength": 0.92, "relief": 0.5, "ridge_strength": 0.6, "gloss": 0.85,
			"backlight": 0.7, "pore_light": 1.1},
		"cover": {"base_color": Color(0.6, 0.3, 0.22), "line_color": Color(0.3, 0.08, 0.07),
			"net_size": 11.0, "vein_width": 0.25, "vein_strength": 0.8, "relief": 0.6, "ridge_strength": 0.4,
			"gloss": 0.8, "backlight": 0.25, "pores": 0.0, "deep_net": 0.0, "red_cells": 0.0, "edge_glow": 0.14},
		"fibre": {"stretch": Vector3(1.6, 0.12, 1.6)},
		"environment": {"background_color": Color(0.05, 0.01, 0.02), "ambient_light_color": Color(0.6, 0.35, 0.4),
			"ambient_light_energy": 0.25, "fog_light_color": Color(0.3, 0.09, 0.07), "fog_density": 0.014},
		"lights": {"KeyLight": {"light_energy": 0.7}, "FillLow": {"light_energy": 0.4}, "FillWest": {"light_energy": 0.4}},
		"motes": Color(1, 0.8, 0.6),
		"bacterium": {"body": Color(0.45, 0.85, 0.3), "roughness": 0.35, "slime": Color(0.6, 1.0, 0.6, 0.75),
			"tail": Color(0.5, 0.8, 0.35)},
		"tissue": {"roughness": 0.3, "rim": 0.8, "crease": Color(1.3, 1.05, 1.05), "top": Color(2.3, 2.3, 2.3)}}


## C: a coloured electron microscope picture, dry and sharp with bright edges.
static func microscope() -> Dictionary:
	return {
		"wall": {"base_color": Color(0.58, 0.62, 0.74), "line_color": Color(0.24, 0.2, 0.42),
			"vein_width": 0.3, "vein_strength": 0.75, "relief": 1.1, "ridge_strength": 0.6, "gloss": 0.0,
			"rim": 0.6, "grain": 0.3, "red_cells": 0.6},
		"cover": {"base_color": Color(0.62, 0.56, 0.5), "line_color": Color(0.42, 0.36, 0.36),
			"net_size": 11.0, "vein_width": 0.3, "vein_strength": 0.5, "relief": 1.0, "ridge_strength": 0.4,
			"gloss": 0.0, "rim": 0.5, "grain": 0.4, "pores": 0.0, "deep_net": 0.0, "red_cells": 0.0, "edge_glow": 0.06},
		"fibre": {"stretch": Vector3(1.6, 0.12, 1.6)},
		"environment": {"background_color": Color(0.03, 0.03, 0.06), "ambient_light_color": Color(0.6, 0.62, 0.8),
			"ambient_light_energy": 0.3, "fog_light_color": Color(0.1, 0.1, 0.17), "fog_density": 0.014},
		"lights": {"KeyLight": {"light_energy": 1.5, "light_color": Color(1, 0.98, 0.95)},
			"FillLow": {"light_color": Color(0.6, 0.65, 0.9)}},
		"motes": Color(0.85, 0.88, 1),
		"bacterium": {"body": Color(0.6, 0.9, 0.15), "roughness": 0.8, "slime": Color(0.85, 1.0, 0.5, 0.35),
			"tail": Color(0.6, 0.85, 0.2)},
		"tissue": {"roughness": 0.8, "rim": 0.8, "crease": Color(0.7, 0.5, 0.54), "top": Color(1.25, 1.25, 1.25)}}
