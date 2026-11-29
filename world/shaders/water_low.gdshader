shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Cheap ocean for the LOW preset: no screen/depth texture reads, plain alpha blending.

#include "res://core/shaders/waves.gdshaderinc"

uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D foam_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_color : source_color = vec3(0.1, 0.78, 0.74);
uniform vec3 deep_color : source_color = vec3(0.01, 0.2, 0.4);
uniform vec3 under_color : source_color = vec3(0.04, 0.32, 0.44);
uniform vec3 foam_color : source_color = vec3(0.96, 0.99, 1.0);

varying vec3 v_world;
varying vec3 v_wnormal;

// Distant vertices keep only the two long swells (avoids aliasing on the coarse far grid).
float wave_h_lod(vec2 p, float f) {
	float full = wi_wave_height(p);
	if (f <= 0.0) {
		return full;
	}
	float big = (wi_wave_single(p, vec2(0.15, -1.0), 0.32, 38.0, 1.0, wave_time)
		+ wi_wave_single(p, vec2(-0.45, -0.9), 0.20, 21.0, 1.1, wave_time)) * wi_wave_attenuation(p);
	return mix(full, big, f);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float f = smoothstep(55.0, 150.0, length(wp.xz - CAMERA_POSITION_WORLD.xz));
	float h = wave_h_lod(wp.xz, f);
	VERTEX.y += h;
	float e = mix(0.35, 1.5, f);
	vec3 n = normalize(vec3(wave_h_lod(wp.xz - vec2(e, 0.0), f) - wave_h_lod(wp.xz + vec2(e, 0.0), f), 2.0 * e,
		wave_h_lod(wp.xz - vec2(0.0, e), f) - wave_h_lod(wp.xz + vec2(0.0, e), f)));
	NORMAL = n;
	v_world = wp + vec3(0.0, h, 0.0);
	v_wnormal = n;
}

void fragment() {
	vec3 wp = v_world;
	vec2 na = texture(normal_a, wp.xz * 0.05 + vec2(wave_time * 0.02, wave_time * 0.013)).rg * 2.0 - 1.0;
	vec3 wn = normalize(v_wnormal + vec3(na.x, 0.0, na.y) * 0.45);
	bool above = CAMERA_POSITION_WORLD.y > v_world.y;
	vec3 n_world = above ? wn : -wn;
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	float sd = wi_shore_distance(wp.xz);
	// Depth below the surface estimated from shore distance (no depth texture on LOW).
	float approx_depth = clamp(sd / 60.0, 0.0, 1.0);
	float NdotV = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - NdotV, 5.0);
	if (above) {
		vec3 col = mix(shallow_color, deep_color, smoothstep(0.0, 1.0, approx_depth));
		float foam_n = texture(foam_tex, wp.xz * 0.2 + vec2(wave_time * 0.02, 0.0)).r;
		float surf_band = smoothstep(-3.0, 0.0, sd) * (1.0 - smoothstep(4.0, 14.0, sd));
		float foam = surf_band * smoothstep(0.45, 0.7, foam_n + 0.25 * sin(sd * 0.9 + wave_time * 1.6));
		EMISSION = col * (1.0 - fres) * (1.0 - foam) * 0.9;
		ALBEDO = foam_color * foam;
		ALPHA = mix(mix(0.55, 0.96, smoothstep(0.0, 0.5, approx_depth)), 1.0, max(fres, foam));
		ROUGHNESS = 0.06;
		SPECULAR = 0.4;
	} else {
		float window = smoothstep(0.6, 0.74, NdotV);
		EMISSION = mix(under_color * 0.85, vec3(0.55, 0.85, 0.95), window);
		ALBEDO = vec3(0.0);
		ALPHA = mix(1.0, 0.75, window);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
	}
}
