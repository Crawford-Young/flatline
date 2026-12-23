shader_type spatial;
// The wall of an alveolar sac at the knight's scale (1 m is about 7 micrometres): a net of capillaries
// about 1 m wide with the red cells moving in them, under a thin wet skin; ridges where neighbouring
// alveoli, about 30 m across, meet; and pores through to the next sac. All of it is looks: the shape
// stays the arena's own mesh. The arena drains `base_color` (skin) and `line_color` (blood) as the
// oxygen falls, so every colour here comes from those two.

uniform sampler3D cells : filter_linear_mipmap, repeat_enable; // see tools/art/bake_tissue_cells.py
uniform vec3 base_color : source_color = vec3(0.8, 0.5, 0.48);
uniform vec3 line_color : source_color = vec3(0.6, 0.05, 0.07);
uniform vec3 stretch = vec3(1.0); // below 1 draws the pattern out along that axis, for fibres
uniform float net_size = 18.0; // m the cell volume covers; eight meshes of the net across
uniform float vein_width = 0.3; // how far a capillary reaches from its middle line, in meshes
uniform float vein_strength = 0.8;
uniform float deep_net = 0.35; // how much of the net behind the wall shows through
uniform float red_cells = 0.5; // how clearly single red cells show in the blood
uniform float flow = 0.35; // m/s they drift
uniform float relief = 0.5;
uniform float ridge_size = 240.0; // m; an eighth of it is one alveolus
uniform float ridge_strength = 0.5;
uniform float pores = 1.0;
uniform float pore_light = 0.0; // how brightly the next sac shines through a pore
uniform float gloss = 0.5;
uniform float backlight = 0.0; // light coming through the wall, most where it is thinnest
uniform float rim = 0.0; // bright edges, as in an electron microscope picture
uniform float grain = 0.0; // fine surface folds

const float STEP = 0.009;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float tube(float from_line) {
	float t = clamp(from_line / vein_width, 0.0, 1.0);
	return sqrt(1.0 - t * t);
}

float height(vec3 at) {
	vec4 cell = texture(cells, at);
	return tube(cell.r) + grain * cell.a;
}

float ridge_at(vec3 at) {
	return 1.0 - smoothstep(0.0, 0.2, texture(cells, at).r);
}

void fragment() {
	vec3 at = world_pos * stretch / net_size;
	vec4 cell = texture(cells, at);
	float vein = tube(cell.r);
	float here = vein + grain * cell.a;
	vec3 slope = vec3(height(at + vec3(STEP, 0.0, 0.0)), height(at + vec3(0.0, STEP, 0.0)),
			height(at + vec3(0.0, 0.0, STEP))) - here;

	vec3 wide_at = world_pos / ridge_size + vec3(0.21, 0.43, 0.13);
	float mottle = 0.8 + 0.4 * texture(cells, wide_at * 2.0).b;
	float ridge = ridge_at(wide_at);
	vec3 ridge_slope = vec3(ridge_at(wide_at + vec3(STEP, 0.0, 0.0)), ridge_at(wide_at + vec3(0.0, STEP, 0.0)),
			ridge_at(wide_at + vec3(0.0, 0.0, STEP))) - ridge;
	ridge *= ridge_strength;

	float hole = texture(cells, world_pos / 48.0 + 0.37).g;
	float pore = pores * (1.0 - smoothstep(0.095, 0.115, hole));
	float lip = pores * (1.0 - smoothstep(0.115, 0.17, hole)) - pore;

	slope = relief * slope + 1.6 * ridge_strength * ridge_slope;
	vec3 bumped = normalize(world_normal - (1.0 - pore) * (slope - dot(slope, world_normal) * world_normal));
	NORMAL = normalize((VIEW_MATRIX * vec4(bumped, 0.0)).xyz);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);

	vec3 drift = vec3(0.7, 0.5, -0.6) * TIME * flow;
	float disc = 1.0 - smoothstep(0.3, 0.55, texture(cells, (world_pos * stretch + drift) / 7.0).g);
	vec3 blood = line_color * mix(1.0, 0.45 + 1.35 * disc, red_cells) * (0.55 + 0.6 * vein * vein);
	vec3 skin = base_color * mottle * (1.0 + 0.5 * ridge);
	float deep = 1.0 - smoothstep(0.1, 0.5, cell.a); // the net on the far side of the wall, seen through it
	skin = mix(skin, line_color, deep * deep_net * (1.0 - ridge));
	float net = 1.0 - smoothstep(0.6, 1.15, cell.r / vein_width);
	vec3 colour = mix(skin, blood, net * vein_strength * (1.0 - 0.8 * ridge));
	colour = mix(colour, base_color * 1.25, lip * 0.7);
	ALBEDO = mix(colour, line_color * 0.12, pore);
	ROUGHNESS = mix(0.95, 0.25, gloss * (1.0 - pore));
	SPECULAR = 0.5 * gloss * (1.0 - pore);
	float thin = 1.0 - 0.75 * ridge;
	float edge = pow(1.0 - facing, 2.5);
	EMISSION = (1.0 - pore) * (colour * backlight * thin + skin * rim * edge) + base_color * pore_light * pore;
}
