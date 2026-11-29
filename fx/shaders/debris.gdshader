// Tumbling hull chunks: fly out, fall, then either float and bob on the waves
// or slowly sink, fading out at the end of their life.
shader_type particles;
render_mode disable_force;

#include "res://core/shaders/waves.gdshaderinc"
#include "res://fx/shaders/fx_common.gdshaderinc"

uniform vec4 tint : source_color = vec4(0.5, 0.34, 0.2, 1.0);
uniform float speed_min = 2.5;
uniform float speed_max = 7.5;
uniform float emit_radius = 0.6;
uniform float size_min = 0.12;
uniform float size_max = 0.42;
uniform float size_mult = 1.0;
uniform float sink_ratio = 0.3;

vec3 debris_dims(uint idx) {
	uint s = fx_hash(idx * uint(7) + uint(3));
	float a = fx_rand(s);
	float sz = mix(size_min, size_max, a * a) * size_mult;
	return vec3(sz * mix(0.8, 1.9, fx_rand(s)), sz * mix(0.12, 0.3, fx_rand(s)), sz * mix(0.35, 0.8, fx_rand(s)));
}

vec3 debris_axis(uint idx) {
	uint s = fx_hash(idx * uint(13) + uint(5));
	return fx_rand_dir(s);
}

void apply_basis(inout mat4 xf, uint idx, float angle, float fade) {
	vec3 dims = debris_dims(idx) * max(fade, 0.001);
	mat3 rot = fx_axis_angle(debris_axis(idx), angle);
	xf[0].xyz = rot[0] * dims.x;
	xf[1].xyz = rot[1] * dims.y;
	xf[2].xyz = rot[2] * dims.z;
}

void start() {
	uint seed = fx_hash(NUMBER + uint(11) + RANDOM_SEED);
	vec3 d = fx_rand_dir(seed);
	d.y = abs(d.y) * 0.9 + 0.35;
	d = normalize(d);
	float sp = mix(speed_min, speed_max, fx_rand(seed));
	vec3 lp = fx_rand_dir(seed) * emit_radius * fx_rand(seed);
	vec3 wpos = (EMISSION_TRANSFORM * vec4(lp, 1.0)).xyz;
	TRANSFORM = fx_scaled_at(wpos, 1.0);
	VELOCITY = (EMISSION_TRANSFORM * vec4(d * sp, 0.0)).xyz;
	float shade = mix(0.7, 1.15, fx_rand(seed));
	COLOR = vec4(tint.rgb * shade, 1.0);
	CUSTOM = vec4(fx_rand(seed) * 6.2831853, 0.0, mix(4.0, 12.0, fx_rand(seed)), step(fx_rand(seed), sink_ratio));
	apply_basis(TRANSFORM, INDEX, CUSTOM.x, 1.0);
}

void process() {
	CUSTOM.y += DELTA / max(LIFETIME, 0.001);
	vec3 p = TRANSFORM[3].xyz;
	float wh = wi_wave_height(p.xz);
	float spin = CUSTOM.z;
	if (p.y > wh + 0.02) {
		VELOCITY.y -= 9.8 * DELTA;
		VELOCITY *= max(1.0 - 0.15 * DELTA, 0.0);
	} else if (CUSTOM.w < 0.5) {
		float k = 1.0 - exp(-4.0 * DELTA);
		VELOCITY.y = mix(VELOCITY.y, (wh - 0.03 - p.y) * 3.0, k);
		VELOCITY.xz *= exp(-1.4 * DELTA);
		spin *= 0.12;
	} else {
		float k = 1.0 - exp(-2.5 * DELTA);
		VELOCITY = mix(VELOCITY, vec3(VELOCITY.x * 0.2, -0.9, VELOCITY.z * 0.2), k);
		spin *= 0.35;
	}
	CUSTOM.x += spin * DELTA;
	apply_basis(TRANSFORM, INDEX, CUSTOM.x, 1.0 - smoothstep(0.82, 1.0, CUSTOM.y));
}
