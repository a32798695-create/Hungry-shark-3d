shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// Hanging bioluminescent threads (cave "fireflies"): beads of light on a silk thread.
// UV.x across (0..1), UV.y along (0 at the ceiling … 1 at the tip). INSTANCE_CUSTOM.a = phase.

uniform vec3 color : source_color = vec3(0.32, 1.0, 0.82);
uniform float intensity = 2.2;

varying float v_phase;

void vertex() {
	v_phase = INSTANCE_CUSTOM.a;
	float a = UV.y;
	VERTEX.x += sin(TIME * 0.7 + v_phase * 6.2831853) * 0.05 * a * a;
	VERTEX.z += cos(TIME * 0.55 + v_phase * 4.0) * 0.04 * a * a;
}

void fragment() {
	float along = UV.y;
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float bead = abs(fract(along * 11.0 + v_phase * 3.0) - 0.5) * 2.0;
	float beads = 1.0 - smoothstep(0.0, 0.45, bead);
	float tip = smoothstep(0.86, 0.98, along);
	float m = pow(across, 2.5) * (0.12 + 0.88 * max(beads, tip)) * (1.0 - smoothstep(0.985, 1.0, along));
	float tw = 0.55 + 0.45 * sin(TIME * 2.1 + v_phase * 17.0 + along * 5.0);
	ALBEDO = color * intensity * m * tw;
}
