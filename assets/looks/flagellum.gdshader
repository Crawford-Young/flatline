shader_type spatial;
// The one tail of the bacterium: a thin tube bent into a corkscrew that turns.

uniform vec3 colour : source_color = vec3(0.5, 0.7, 0.3);
uniform float glow = 0.2;
uniform float reach = 0.09; // m the corkscrew swings out
uniform float turns = 9.0; // radians per metre
uniform float speed = 14.0; // radians per second

void vertex() {
	float along = 0.5 - VERTEX.y; // 0 at the body, 1 at the tip
	float phase = along * turns - TIME * speed;
	VERTEX.xz += reach * smoothstep(0.0, 0.3, along) * vec2(cos(phase), sin(phase));
}

void fragment() {
	ALBEDO = colour;
	EMISSION = colour * glow;
	ROUGHNESS = 0.6;
}
