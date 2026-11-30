// Shared helpers for every world-module spatial shader (terrain, props).
// Declares: caustics_tex, caustics_strength (set by world/materials/world_materials.gd) and the
// global cave_darkness (0 open water … 1 camera deep inside a cave, written by the caves module).

uniform sampler2D caustics_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float caustics_strength = 1.0;
global uniform float cave_darkness;

// Light attenuation with depth: albedo multiplier (red is absorbed first).
vec3 wc_depth_tint(float y) {
	float d = clamp(-y, 0.0, 90.0);
	vec3 t = exp(-vec3(0.034, 0.012, 0.008) * d);
	return mix(vec3(1.0), t, smoothstep(0.0, 2.0, d));
}

// Animated caustic light pattern (0..~1.5) for an underwater surface point.
float wc_caustics(vec3 wp, vec3 wn) {
	if (caustics_strength <= 0.0 || wp.y > 0.4) {
		return 0.0;
	}
	float t = TIME;
	vec2 uv = wp.xz * 0.085 + vec2(sin(wp.z * 0.05 + t * 0.3), cos(wp.x * 0.05 + t * 0.25)) * 0.04;
	float a = texture(caustics_tex, uv + vec2(t * 0.018, t * 0.011)).r;
	float b = texture(caustics_tex, uv * 1.37 + vec2(-t * 0.015, t * 0.017) + vec2(0.37, 0.71)).r;
	float c = min(a, b);
	c = c * c * 2.6;
	float depth = -wp.y;
	float fade = smoothstep(0.0, 1.2, depth) * (1.0 - smoothstep(6.0, 34.0, depth));
	float up = clamp(wn.y * 1.4 - 0.2, 0.0, 1.0);
	return c * fade * up * caustics_strength * (1.0 - cave_darkness);
}
