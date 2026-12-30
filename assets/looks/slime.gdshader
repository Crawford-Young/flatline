shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
// The slime capsule round a bacterium: clear in the middle, brighter towards its edge.

uniform vec4 colour : source_color = vec4(0.6, 1.0, 0.5, 0.5);
uniform float body = 0.06;

void fragment() {
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = colour.rgb;
	ALPHA = colour.a * (body + (1.0 - body) * edge);
}
