shader_type spatial;
render_mode blend_mix, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://core/shaders/waves.gdshaderinc"
#include "res://world/shaders/world_common.gdshaderinc"

uniform sampler2D detail_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D ripple_normal : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec3 dry_sand : source_color = vec3(0.96, 0.86, 0.64);
uniform vec3 wet_sand : source_color = vec3(0.66, 0.55, 0.39);
uniform vec3 grass_color : source_color = vec3(0.47, 0.6, 0.24);
uniform vec3 under_sand : source_color = vec3(0.93, 0.85, 0.66);
uniform vec3 rock_color : source_color = vec3(0.5, 0.45, 0.4);
uniform vec3 sediment_color : source_color = vec3(0.33, 0.34, 0.36);
uniform float ripple_strength = 0.55;

varying vec3 v_world;
varying vec3 v_wnormal;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	TANGENT = normalize(vec3(1.0, 0.0, 0.0) - NORMAL * NORMAL.x);
	BINORMAL = normalize(cross(TANGENT, NORMAL));
}

void fragment() {
	vec3 wp = v_world;
	vec3 wn = normalize(v_wnormal);
	float d = wi_shore_distance(wp.xz);
	float n_big = texture(detail_noise, wp.xz * 0.011).r;
	float n_mid = texture(detail_noise, wp.xz * 0.06 + vec2(0.3, 0.7)).r;
	float n_fine = texture(detail_noise, wp.xz * 0.37).r;

	vec3 col = dry_sand * (0.86 + 0.18 * n_mid + 0.08 * n_fine);
	// warm/cool variation over large areas
	col *= mix(vec3(1.03, 1.0, 0.95), vec3(0.95, 0.97, 1.02), n_big);

	// Dune grass patches inland.
	float grass_m = smoothstep(-38.0, -62.0, d) * smoothstep(0.42, 0.58, n_big * 0.7 + n_mid * 0.5);
	col = mix(col, grass_color * (0.75 + 0.45 * n_fine), grass_m);

	// Wet sand band at the waterline (darker, glossy), with a soft swash edge.
	float swash = 0.55 + 0.25 * sin(d * 0.9 - wave_time * 1.3 + n_mid * 4.0);
	float wet = 1.0 - smoothstep(swash, swash + 0.55, wp.y);
	col = mix(col, wet_sand * (0.9 + 0.15 * n_fine), wet * (1.0 - grass_m));

	// Underwater sand (lighter, cooler), dissolves into rock on slopes and sediment in the deep.
	float under = 1.0 - smoothstep(-1.2, -0.2, wp.y);
	vec3 usand = under_sand * (0.8 + 0.25 * n_mid + 0.1 * n_fine);
	usand = mix(usand, usand * vec3(0.86, 0.9, 0.82), smoothstep(0.55, 0.75, n_big)); // algae-stained patches
	col = mix(col, usand, under);

	float slope = 1.0 - wn.y;
	float rock_m = smoothstep(0.16, 0.32, slope + (n_mid - 0.5) * 0.18);
	vec3 rock = rock_color * (0.7 + 0.5 * n_fine) * mix(vec3(1.0), vec3(0.85, 0.9, 1.0), n_big);
	col = mix(col, rock, rock_m);

	float deep = smoothstep(-24.0, -48.0, wp.y);
	col = mix(col, sediment_color * (0.75 + 0.4 * n_mid), deep * (1.0 - rock_m * 0.5));

	// Light attenuation with depth.
	col *= wc_depth_tint(wp.y);
	ALBEDO = col;
	ROUGHNESS = mix(mix(0.95, 0.38, wet * (1.0 - under)), 0.85, rock_m);
	SPECULAR = 0.35;

	// Ripple detail (stronger under water and on dunes, faded with distance).
	float dist = length(VERTEX);
	float rs = ripple_strength * (1.0 - smoothstep(25.0, 110.0, dist)) * (0.5 + 0.5 * under);
	vec2 ruv = wp.xz * 0.23;
	vec3 rn = texture(ripple_normal, ruv).xyz;
	NORMAL_MAP = rn;
	NORMAL_MAP_DEPTH = rs * (1.0 - rock_m * 0.5);

	float c = wc_caustics(wp, wn);
	EMISSION = vec3(0.75, 0.95, 1.0) * c * 0.55 * wc_depth_tint(wp.y * 0.5);
}
