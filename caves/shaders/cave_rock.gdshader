shader_type spatial;
render_mode blend_mix, cull_back, diffuse_burley, specular_schlick_ggx;

// Triplanar cave rock. Per-vertex UV2 = (height above the seabed, exposure) for the meshed rock;
// instanced props (stalactites) pass the exposure in INSTANCE_CUSTOM.a.
// exposure: 1 = open water (sun, caustics) … 0 = deep inside (no sunlight, glowing moss).
// Darkened by depth (wc_depth_tint) and by the global cave_darkness (camera inside a cave).

#include "res://world/shaders/world_common.gdshaderinc"

uniform sampler2D detail_noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 rock_dark : source_color = vec3(0.17, 0.16, 0.17);
uniform vec3 rock_light : source_color = vec3(0.45, 0.41, 0.37);
uniform vec3 rock_tint : source_color = vec3(0.3, 0.36, 0.44);
uniform vec3 sand_color : source_color = vec3(0.66, 0.6, 0.47);
uniform vec3 sediment_color : source_color = vec3(0.31, 0.32, 0.34);
uniform vec3 moss_color : source_color = vec3(0.12, 1.0, 0.72);
uniform vec3 moss_color2 : source_color = vec3(0.5, 0.42, 1.0);
uniform float moss_glow = 1.5;
uniform float normal_strength = 0.75;
uniform bool instanced = false;

varying vec3 v_world;
varying vec3 v_wn;
varying float v_exposure;
varying float v_above;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	if (instanced) {
		v_exposure = INSTANCE_CUSTOM.a;
		v_above = 50.0;
	} else {
		v_exposure = UV2.y;
		v_above = UV2.x;
	}
}

float tri_noise(vec3 p, vec3 w, float s) {
	return texture(detail_noise, p.zy * s).r * w.x + texture(detail_noise, p.xz * s).r * w.y
		+ texture(detail_noise, p.xy * s).r * w.z;
}

void fragment() {
	vec3 wp = v_world;
	vec3 wn = normalize(v_wn);
	vec3 w = pow(abs(wn), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float n1 = tri_noise(wp, w, 0.045);
	float n2 = tri_noise(wp, w, 0.19);
	float n3 = tri_noise(wp, w, 0.83);
	float ex = clamp(v_exposure, 0.0, 1.0);

	float strata = 0.5 + 0.5 * sin(wp.y * 1.9 + n1 * 7.0 + n2 * 2.0);
	vec3 col = mix(rock_dark, rock_light, smoothstep(0.25, 0.75, n1 * 0.7 + n2 * 0.5));
	col = mix(col, rock_tint * (0.7 + 0.5 * n2), smoothstep(0.55, 0.85, strata) * 0.35);
	col *= 0.78 + 0.32 * n3;
	col *= mix(0.55, 1.0, smoothstep(0.25, 0.5, n3 + n2 * 0.3));
	// sediment on ledges and where the rock meets the seabed
	vec3 ground = mix(sand_color, sediment_color, smoothstep(-22.0, -45.0, wp.y));
	float ledge = smoothstep(0.55, 0.9, wn.y) * smoothstep(0.35, 0.6, n2) * (0.4 + 0.6 * ex);
	col = mix(col, ground * (0.8 + 0.3 * n3), ledge * 0.75);
	col = mix(col, ground * (0.85 + 0.25 * n2), (1.0 - smoothstep(0.0, 2.2, v_above)) * 0.85);
	col *= mix(0.6, 1.0, ex);
	col *= wc_depth_tint(wp.y);
	ALBEDO = col;
	ROUGHNESS = mix(0.95, 0.6, (1.0 - ex) * 0.6);
	SPECULAR = 0.3;

	// triplanar normal (UDN blend), converted to view space
	vec3 tx = texture(rock_normal, wp.zy * 0.21).xyz * 2.0 - 1.0;
	vec3 ty = texture(rock_normal, wp.xz * 0.21).xyz * 2.0 - 1.0;
	vec3 tz = texture(rock_normal, wp.xy * 0.21).xyz * 2.0 - 1.0;
	tx = vec3(tx.xy * normal_strength + wn.zy, wn.x);
	ty = vec3(ty.xy * normal_strength + wn.xz, wn.y);
	tz = vec3(tz.xy * normal_strength + wn.xy, wn.z);
	vec3 bn = normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(bn, 0.0)).xyz);

	AO = mix(0.07, 1.0, ex) * (1.0 - 0.5 * cave_darkness * (1.0 - ex));
	AO_LIGHT_AFFECT = 0.0;

	float c = wc_caustics(wp, wn) * ex;
	vec3 em = vec3(0.75, 0.95, 1.0) * c * 0.5 * wc_depth_tint(wp.y * 0.5);
	// bioluminescent moss: only where little daylight reaches
	float moss = smoothstep(0.64, 0.8, n2 * 0.65 + n3 * 0.45) * (1.0 - ex) * smoothstep(-0.4, 0.4, wn.y + 0.35 * n1);
	float spots = smoothstep(0.74, 0.9, texture(detail_noise, wp.xz * 1.7 + vec2(wp.y * 0.6)).r);
	float pulse = 0.7 + 0.3 * sin(TIME * 0.9 + n1 * 12.0);
	vec3 mc = mix(moss_color, moss_color2, smoothstep(0.42, 0.62, n1));
	em += mc * moss * (0.3 + spots * 1.5) * moss_glow * pulse * (0.8 + 0.5 * cave_darkness);
	EMISSION = em;
}

void light() {
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	// no direct sunlight where the cave hides the sky; cave lights work everywhere
	float mask = LIGHT_IS_DIRECTIONAL ? clamp(v_exposure * 1.15 - 0.05, 0.0, 1.0) : 1.0;
	DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR * mask / PI;
	vec3 h = normalize(LIGHT + VIEW);
	SPECULAR_LIGHT += pow(max(dot(NORMAL, h), 0.0), 28.0) * ndl * ATTENUATION * LIGHT_COLOR * mask * 0.05;
}
