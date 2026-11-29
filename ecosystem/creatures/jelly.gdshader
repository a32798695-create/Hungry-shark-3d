// Translucent bioluminescent jellyfish: pulsing bell + swaying tentacles.
// UV2.x part: 0 bell, 1 inner bell / oral arms, 2 tentacles. UV2.y = 0..1 along tentacle.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, diffuse_lambert, specular_disabled;

uniform vec4 bell_color : source_color = vec4(0.85, 0.55, 0.95, 1.0);
uniform vec4 glow_color : source_color = vec4(0.6, 0.4, 1.0, 1.0);
uniform float glow_strength = 1.6;
uniform float pulse_speed = 2.2;
instance uniform float phase = 0.0;

varying float v_part;
varying float v_along;
varying float v_pulse;

void vertex() {
	float t = TIME * pulse_speed + phase;
	float pulse = pow(0.5 + 0.5 * sin(t), 3.0);
	v_pulse = pulse;
	v_part = UV2.x;
	v_along = UV2.y;
	if (UV2.x < 1.5) {
		// bell contraction: squeeze the rim more than the top
		float rim = clamp(1.0 - VERTEX.y / 0.2, 0.0, 1.0);
		VERTEX.xz *= 1.0 - pulse * 0.22 * rim;
		VERTEX.y += pulse * 0.03 * rim;
	} else {
		float a = UV2.y;
		VERTEX.x += sin(TIME * 1.3 + phase + a * 5.0 + VERTEX.z * 3.0) * 0.12 * a;
		VERTEX.z += cos(TIME * 1.1 + phase + a * 4.0 + VERTEX.x * 3.0) * 0.12 * a;
		VERTEX.xz *= 1.0 - pulse * 0.15 * (1.0 - a);
	}
}

void fragment() {
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	vec3 c = bell_color.rgb;
	float a = 0.25 + fres * 0.55;
	if (v_part > 0.5 && v_part < 1.5) {
		c = mix(bell_color.rgb, glow_color.rgb, 0.6);
		a = 0.55;
	} else if (v_part > 1.5) {
		a = 0.45 * (1.0 - v_along * 0.7);
	}
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 0.9);
	EMISSION = glow_color.rgb * glow_strength * (0.35 + 0.65 * v_pulse) * (0.4 + fres);
	ROUGHNESS = 0.2;
}
