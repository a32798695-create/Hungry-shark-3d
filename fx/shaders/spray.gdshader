// Droplet / spark spray: launched upward (or spherical), falls with gravity and
// dies when it drops back into the water. Used for splashes, blood spray,
// bullet water columns, sparks and bite chunks.
shader_type particles;
render_mode disable_force;

#include "res://core/shaders/waves.gdshaderinc"
#include "res://fx/shaders/fx_common.gdshaderinc"

uniform vec4 color_a : source_color = vec4(1.0, 1.0, 1.0, 0.95);
uniform vec4 color_b : source_color = vec4(0.72, 0.88, 1.0, 0.85);
uniform float speed_min = 3.0;
uniform float speed_max = 8.0;
uniform float spread = 0.55;
uniform float up_bias : hint_range(0.0, 1.0) = 1.0;
uniform float emit_radius = 0.4;
uniform float gravity = 11.0;
uniform float drag = 0.5;
uniform float size_min = 0.07;
uniform float size_max = 0.2;
uniform float size_mult = 1.0;
uniform bool kill_in_water = true;
uniform float grow = 0.0;

void start() {
	uint seed = fx_hash(NUMBER + uint(1) + RANDOM_SEED);
	float a = fx_rand(seed) * 6.2831853;
	float r = sqrt(fx_rand(seed));
	vec3 cone = normalize(vec3(cos(a) * r * spread, 1.0, sin(a) * r * spread));
	vec3 dir = normalize(mix(fx_rand_dir(seed), cone, up_bias));
	float sp = mix(speed_min, speed_max, pow(fx_rand(seed), 0.7));
	vec3 lp = vec3(cos(a), 0.0, sin(a)) * r * emit_radius;
	float s = mix(size_min, size_max, fx_rand(seed)) * size_mult;
	vec3 wpos = (EMISSION_TRANSFORM * vec4(lp, 1.0)).xyz;
	TRANSFORM = fx_scaled_at(wpos, s);
	VELOCITY = (EMISSION_TRANSFORM * vec4(dir * sp, 0.0)).xyz;
	COLOR = mix(color_a, color_b, fx_rand(seed));
	CUSTOM = vec4(fx_rand(seed) * 6.2831853, 0.0, s, COLOR.a);
}

void process() {
	CUSTOM.y += DELTA / max(LIFETIME, 0.001);
	VELOCITY.y -= gravity * DELTA;
	VELOCITY *= max(1.0 - drag * DELTA, 0.0);
	vec3 p = TRANSFORM[3].xyz;
	if (kill_in_water && VELOCITY.y < 0.0 && p.y < wi_wave_height(p.xz) - 0.05) {
		ACTIVE = false;
	}
	float s = CUSTOM.z * (1.0 + grow * CUSTOM.y);
	TRANSFORM[0].xyz = vec3(s, 0.0, 0.0);
	TRANSFORM[1].xyz = vec3(0.0, s, 0.0);
	TRANSFORM[2].xyz = vec3(0.0, 0.0, s);
	COLOR.a = CUSTOM.w * (1.0 - smoothstep(0.65, 1.0, CUSTOM.y));
}
