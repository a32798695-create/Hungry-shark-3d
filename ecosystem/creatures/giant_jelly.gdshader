// Giant glowing jellyfish: translucent pulsing bell, glowing inner organs, frilly oral arms and
// long tentacles with light pulses running down them.
// UV2.x part: 0 bell, 1 inner organs, 2 oral arms, 3 tentacles. UV2.y: bell 0 apex → 1 rim,
// arms / tentacles 0 root → 1 tip.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, diffuse_lambert, specular_disabled, shadows_disabled;

uniform vec4 bell_color : source_color = vec4(0.55, 0.7, 1.0, 1.0);
uniform vec4 glow_color : source_color = vec4(0.3, 0.85, 1.0, 1.0);
uniform vec4 glow_color2 : source_color = vec4(0.85, 0.4, 1.0, 1.0);
uniform float glow_strength = 2.4;
uniform float pulse_speed = 1.4;
uniform float bell_height = 0.75;
instance uniform float phase = 0.0;
instance uniform vec3 drift = vec3(0.0);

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
		float rim = clamp(1.0 - VERTEX.y / bell_height, 0.0, 1.0);
		VERTEX.xz *= 1.0 - pulse * 0.2 * rim * rim;
		VERTEX.y += pulse * 0.08 * rim;
	} else {
		float a = UV2.y;
		float sway = a * a;
		float wave = sin(t - a * 4.0);
		VERTEX.x += sin(TIME * 0.7 + phase + a * 3.0 + VERTEX.z) * 0.32 * sway;
		VERTEX.z += cos(TIME * 0.6 + phase * 1.3 + a * 2.6 + VERTEX.x) * 0.32 * sway;
		VERTEX.xz *= 1.0 - pulse * 0.16 * (1.0 - a);
		VERTEX.y += wave * 0.06 * a;
		VERTEX -= drift * sway * 1.4;
	}
}

void fragment() {
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	vec3 c = bell_color.rgb;
	float a = 0.16 + fres * 0.5;
	vec3 em = glow_color.rgb * (smoothstep(0.82, 1.0, v_along) * 1.4 + fres * 0.35);
	if (v_part > 0.5 && v_part < 1.5) {
		c = glow_color2.rgb;
		a = 0.6;
		em = glow_color2.rgb * 1.6;
	} else if (v_part > 1.5 && v_part < 2.5) {
		a = 0.35 * (1.0 - v_along * 0.6);
		em = mix(glow_color.rgb, glow_color2.rgb, 0.5) * (0.5 + 0.5 * sin(v_along * 30.0));
	} else if (v_part > 2.5) {
		float run = smoothstep(0.75, 1.0, sin(v_along * 40.0 - TIME * 3.0 - phase) * 0.5 + 0.5);
		a = 0.5 * (1.0 - v_along * 0.55);
		em = glow_color.rgb * (0.35 + run * 1.6);
	}
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 0.85);
	EMISSION = em * glow_strength * (0.45 + 0.55 * v_pulse);
	ROUGHNESS = 0.2;
}
