shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// Fake light shaft through a cave skylight (cone mesh, VERTEX.y = +h/2 at the top).

uniform vec3 color : source_color = vec3(0.55, 0.88, 1.0);
uniform float intensity = 0.32;
uniform float height = 12.0;

varying float v_along;

void vertex() {
	v_along = clamp(0.5 - VERTEX.y / height, 0.0, 1.0);
}

void fragment() {
	float edge = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.6);
	float flick = 0.8 + 0.2 * sin(TIME * 0.6 + UV.x * 18.0) * sin(TIME * 0.37 + UV.x * 7.0);
	float a = edge * smoothstep(0.0, 0.1, v_along) * (1.0 - smoothstep(0.5, 1.0, v_along)) * flick;
	ALBEDO = color * a * intensity;
}
