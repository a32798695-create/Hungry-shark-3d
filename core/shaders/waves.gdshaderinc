// Shared wave function. MUST stay in sync with WorldInfo.get_wave_height()
// (res://core/world_info.gd). Include at the top level of a spatial shader:
//     #include "res://core/shaders/waves.gdshaderinc"
// It declares the global uniform `wave_time` — do NOT redeclare it.
// All positions are WORLD-space xz (vec2(world.x, world.z)).

global uniform float wave_time;

float wi_shore_z(float x) {
	return 7.0 * sin(x * 0.018) + 3.5 * sin(x * 0.047 + 1.3) + 1.5 * sin(x * 0.11 + 0.4);
}

float wi_shore_distance(vec2 p) {
	return p.y - wi_shore_z(p.x);
}

float wi_wave_attenuation(vec2 p) {
	return clamp((wi_shore_distance(p) + 4.0) / 50.0, 0.3, 1.0);
}

float wi_wave_single(vec2 p, vec2 dir, float amp, float wavelength, float speed_mul, float t) {
	float k = 6.28318530718 / wavelength;
	float omega = sqrt(9.8 * k) * speed_mul;
	return amp * sin(k * dot(normalize(dir), p) - omega * t);
}

float wi_wave_height_t(vec2 p, float t) {
	float h = 0.0;
	h += wi_wave_single(p, vec2(0.15, -1.0), 0.32, 38.0, 1.0, t);
	h += wi_wave_single(p, vec2(-0.45, -0.9), 0.20, 21.0, 1.1, t);
	h += wi_wave_single(p, vec2(0.8, -0.55), 0.11, 11.0, 1.25, t);
	h += wi_wave_single(p, vec2(-0.9, 0.35), 0.06, 6.5, 1.5, t);
	return h * wi_wave_attenuation(p);
}

float wi_wave_height(vec2 p) {
	return wi_wave_height_t(p, wave_time);
}

vec3 wi_wave_normal(vec2 p) {
	float e = 0.35;
	float hl = wi_wave_height(p - vec2(e, 0.0));
	float hr = wi_wave_height(p + vec2(e, 0.0));
	float hd = wi_wave_height(p - vec2(0.0, e));
	float hu = wi_wave_height(p + vec2(0.0, e));
	return normalize(vec3(hl - hr, 2.0 * e, hd - hu));
}
