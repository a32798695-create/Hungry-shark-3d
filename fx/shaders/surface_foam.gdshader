// Surface patches riding the waves (MultiMesh, one instance per patch).
// INSTANCE_CUSTOM = (spawn wave_time, lifetime, type*10 + strength, drift speed)
// type: 0 foam blob (wakes), 1 expanding ring (splashes / impacts), 2 oil slick, 3 blood slick.
// The instance basis X axis is the drift direction; its length is the patch diameter.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, world_vertex_coords;

#include "res://core/shaders/waves.gdshaderinc"

varying float v_t;
varying float v_type;
varying float v_strength;
varying float v_seed;

float sf_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float sf_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(sf_hash(i), sf_hash(i + vec2(1.0, 0.0)), u.x),
			mix(sf_hash(i + vec2(0.0, 1.0)), sf_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float age = wave_time - c.x;
	float life = max(c.y, 0.05);
	float alive = step(0.0, age) * step(age, life);
	float t = clamp(age / life, 0.0, 1.0);
	float type = floor(c.z / 10.0 + 0.001);
	float strength = c.z - type * 10.0;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 drift = MODEL_MATRIX[0].xyz;
	float dl = length(drift);
	drift = dl > 0.0001 ? drift / dl : vec3(1.0, 0.0, 0.0);
	center += drift * c.w * age * (1.0 - 0.5 * t);
	float grow = (type > 0.5 && type < 1.5) ? (0.25 + 1.75 * sqrt(t)) : (0.75 + 0.8 * t);
	vec3 wp = center + (VERTEX - MODEL_MATRIX[3].xyz) * grow * alive;
	wp.y = wi_wave_height(wp.xz) + 0.05 + type * 0.006;
	VERTEX = wp;
	v_t = t;
	v_type = type;
	v_strength = strength * alive;
	v_seed = fract(c.x * 13.13);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float n = sf_noise(UV * 7.0 + vec2(v_seed * 31.0, 0.0)) * 0.6 + sf_noise(UV * 15.0 - vec2(0.0, v_seed * 11.0)) * 0.4;
	vec3 col = vec3(0.93, 0.97, 1.0);
	float a = 0.0;
	float fade = 1.0 - v_t;
	if (v_type < 0.5) {
		float body = 1.0 - smoothstep(0.15, 1.0, r + (n - 0.5) * 0.3);
		float lace = smoothstep(0.3, 0.72, n);
		float holes = smoothstep(0.2, 0.55, sf_noise(UV * 24.0 + vec2(v_seed * 5.0, 3.0)));
		a = body * (0.2 + 0.8 * lace) * (0.45 + 0.55 * holes) * fade * fade * 0.9;
	} else if (v_type < 1.5) {
		float rr = r + (n - 0.5) * 0.12;
		float ring = smoothstep(0.5, 0.72, rr) * (1.0 - smoothstep(0.76, 0.88, rr));
		float holes = smoothstep(0.2, 0.55, sf_noise(UV * 26.0 + vec2(v_seed * 7.0, 1.0)));
		a = ring * smoothstep(0.25, 0.6, n + 0.15) * (0.5 + 0.5 * holes) * fade;
		a += (1.0 - smoothstep(0.0, 0.7, r)) * smoothstep(0.45, 0.8, n) * 0.5 * fade * fade;
	} else if (v_type < 2.5) {
		float body = 1.0 - smoothstep(0.3, 1.0, r + (n - 0.5) * 0.35);
		float band = (n * 6.0 + r * 4.0) * 3.0;
		vec3 irid = vec3(0.5) + 0.5 * vec3(sin(band), sin(band + 2.1), sin(band + 4.2));
		col = mix(vec3(0.16, 0.17, 0.18), irid * 0.75, 0.45 * smoothstep(0.2, 0.8, r));
		a = body * 0.4 * (1.0 - smoothstep(0.6, 1.0, v_t));
	} else {
		float body = 1.0 - smoothstep(0.2, 1.0, r + (n - 0.5) * 0.5);
		col = mix(vec3(0.7, 0.08, 0.1), vec3(0.5, 0.02, 0.05), n);
		a = body * 0.45 * (1.0 - smoothstep(0.5, 1.0, v_t));
	}
	// Hard circular falloff: nothing may reach the quad edges (no visible squares).
	a *= 1.0 - smoothstep(0.82, 0.97, r);
	ALBEDO = col;
	ALPHA = clamp(a * v_strength, 0.0, 1.0);
}
