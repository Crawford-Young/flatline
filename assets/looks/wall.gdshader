shader_type spatial;
// The wall of an alveolar sac at the knight's scale (1 m is about 7 micrometres): a net of capillaries
// about 1 m wide with the red cells moving in them, under a thin wet skin; ridges where neighbouring
// alveoli, about 30 m across, meet; and pores through to the next sac. All of it is looks: the shape
// stays the arena's own mesh. The arena drains `base_color` (skin) and `line_color` (blood) as the
// oxygen falls, so every colour here comes from those two.

uniform sampler3D cells : filter_linear_mipmap, repeat_enable; // see bake_tissue_cells.py
uniform sampler3D slopes : filter_linear_mipmap, repeat_enable; // the slope of `cells`' walls, baked with it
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
uniform float grain = 0.0; // fine surface folds; costs one more read
uniform float edge_glow = 0.0; // light on the outline of cover in a dying lung, as in the greybox
uniform float loss : hint_range(0.0, 1.0) = 0.0;

const float STEP = 0.009; // of the volume, over which the slope is taken
const float SLOPE_TOP = 0.16;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

vec3 tube(vec3 from_line) {
	vec3 t = clamp(from_line / vein_width, 0.0, 1.0);
	return sqrt(1.0 - t * t);
}

// The distance to the nearest wall between cells one `step_size` along x, y and z.
vec3 ahead(vec4 slope, float step_size) {
	return slope.a + (slope.rgb * 2.0 - 1.0) * SLOPE_TOP * step_size * 128.0;
}

vec3 ridge_at(vec3 from_line) {
	return 1.0 - smoothstep(0.0, 0.2, from_line);
}

void fragment() {
	vec3 at = world_pos * stretch / net_size;
	vec4 net_slope = texture(slopes, at);
	float vein = tube(net_slope.aaa).x;
	vec3 slope = tube(ahead(net_slope, STEP)) - vein;
	if (grain > 0.0) {
		vec4 fold = texture(slopes, at * 2.0 + 0.31);
		slope += grain * (clamp(ahead(fold, 2.0 * STEP), 0.0, 1.0) - fold.a);
	}

	vec3 wide_at = world_pos / ridge_size + vec3(0.21, 0.43, 0.13);
	float mottle = 0.8 + 0.4 * texture(cells, wide_at * 2.0).b;
	vec4 wide_slope = texture(slopes, wide_at);
	float ridge = ridge_at(wide_slope.aaa).x;
	vec3 ridge_slope = ridge_at(ahead(wide_slope, STEP)) - ridge;
	ridge *= ridge_strength;

	float hole = 1.0;
	if (pores > 0.0) {
		hole = texture(cells, world_pos / 48.0 + 0.37).g;
	}
	float pore = pores * (1.0 - smoothstep(0.095, 0.115, hole));
	float lip = pores * (1.0 - smoothstep(0.115, 0.17, hole)) - pore;

	float outline = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	slope = relief * slope + 1.6 * ridge_strength * ridge_slope;
	vec3 bumped = normalize(world_normal - (1.0 - pore) * (slope - dot(slope, world_normal) * world_normal));
	NORMAL = normalize((VIEW_MATRIX * vec4(bumped, 0.0)).xyz);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);

	float disc = 0.0;
	if (red_cells > 0.0) {
		vec3 drift = vec3(0.7, 0.5, -0.6) * TIME * flow;
		disc = 1.0 - smoothstep(0.3, 0.55, texture(cells, (world_pos * stretch + drift) / 7.0).g);
	}
	vec3 blood = line_color * mix(1.0, 0.45 + 1.35 * disc, red_cells) * (0.55 + 0.6 * vein * vein);
	vec3 skin = base_color * mottle * (1.0 + 0.5 * ridge);
	if (deep_net > 0.0) { // the net on the far side of the wall, seen through it
		float deep = 1.0 - smoothstep(0.1, 0.5, texture(cells, at).a);
		skin = mix(skin, line_color, deep * deep_net * (1.0 - ridge));
	}
	float net = 1.0 - smoothstep(0.6, 1.15, net_slope.a / vein_width);
	vec3 colour = mix(skin, blood, net * vein_strength * (1.0 - 0.8 * ridge));
	colour = mix(colour, base_color * 1.25, lip * 0.7);
	ALBEDO = mix(colour, line_color * 0.12, pore);
	ROUGHNESS = mix(0.95, 0.25, gloss * (1.0 - pore));
	SPECULAR = 0.5 * gloss * (1.0 - pore);
	float thin = 1.0 - 0.75 * ridge;
	float edge = pow(1.0 - facing, 2.5);
	EMISSION = (1.0 - pore) * (colour * backlight * thin + skin * rim * edge) + base_color * pore_light * pore + loss * edge_glow * outline;
}
