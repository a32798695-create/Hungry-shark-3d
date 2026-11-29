// Rising air bubbles: accelerate upward, wobble, grow slightly and pop at the
// (animated) water surface.
shader_type particles;
render_mode disable_force;

#include "res://core/shaders/waves.gdshaderinc"
#include "res://fx/shaders/fx_common.gdshaderinc"

uniform vec4 color : source_color = vec4(0.86, 0.95, 1.0, 0.85);
uniform float rise_min = 0.7;
uniform float rise_max = 1.9;
uniform float emit_radius = 0.45;
uniform float size_min = 0.03;
uniform float size_max = 0.11;
uniform float size_mult = 1.0;
uniform float wobble = 0.35;

void start() {
	uint seed = fx_hash(NUMBER + uint(7) + RANDOM_SEED);
	vec3 lp = fx_rand_dir(seed) * emit_radius * sqrt(fx_rand(seed));
	float s = mix(size_min, size_max, pow(fx_rand(seed), 1.6)) * size_mult;
	vec3 wpos = (EMISSION_TRANSFORM * vec4(lp, 1.0)).xyz;
	TRANSFORM = fx_scaled_at(wpos, s);
	VELOCITY = vec3(0.0, mix(rise_min, rise_max, fx_rand(seed)), 0.0);
	COLOR = color;
	COLOR.a = 0.0;
	CUSTOM = vec4(fx_rand(seed) * 6.2831853, 0.0, s, mix(3.0, 7.0, fx_rand(seed)));
}

void process() {
	CUSTOM.y += DELTA / max(LIFETIME, 0.001);
	vec3 p = TRANSFORM[3].xyz;
	VELOCITY.y = min(VELOCITY.y + 0.55 * DELTA, 2.8);
	float ph = TIME * CUSTOM.w + CUSTOM.x;
	float w = wobble * (0.4 + CUSTOM.z * 5.0);
	VELOCITY.x = cos(ph) * w;
	VELOCITY.z = sin(ph * 1.3) * w;
	if (p.y > wi_wave_height(p.xz) - 0.04) {
		ACTIVE = false;
	}
	float s = CUSTOM.z * (1.0 + 0.5 * CUSTOM.y);
	TRANSFORM[0].xyz = vec3(s, 0.0, 0.0);
	TRANSFORM[1].xyz = vec3(0.0, s, 0.0);
	TRANSFORM[2].xyz = vec3(0.0, 0.0, s);
	COLOR.a = color.a * smoothstep(0.0, 0.06, CUSTOM.y) * (1.0 - smoothstep(0.85, 1.0, CUSTOM.y));
}
