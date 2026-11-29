shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Ocean surface. Vertex displacement = res://core/shaders/waves.gdshaderinc (identical to WorldInfo).
// Lit only through specular/reflections (ALBEDO = 0, foam excepted); the refracted / absorbed
// colour is emitted, scaled by (1 - fresnel). Correct from above and from below.

#include "res://core/shaders/waves.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D foam_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 shallow_color : source_color = vec3(0.1, 0.78, 0.74);
uniform vec3 mid_color : source_color = vec3(0.03, 0.47, 0.62);
uniform vec3 deep_color : source_color = vec3(0.01, 0.16, 0.34);
uniform vec3 under_color : source_color = vec3(0.04, 0.32, 0.44);
uniform vec3 foam_color : source_color = vec3(0.96, 0.99, 1.0);
uniform vec3 sss_color : source_color = vec3(0.1, 0.9, 0.75);
uniform float absorption = 0.22;
uniform float refraction_strength = 0.035;
uniform float normal_strength = 0.55;
uniform int quality = 2;        // 1..3 (0 uses water_low.gdshader)
uniform bool ssr_enabled = false;
uniform float ssr_steps = 20.0;

varying vec3 v_world;
varying vec3 v_wnormal;
varying float v_height;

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
	v_height = h;
}

float linear_view_z(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return v.z / v.w;   // negative in front of the camera
}

void fragment() {
	vec3 wp = v_world;
	float dist = length(VERTEX);
	float detail_fade = 1.0 - smoothstep(25.0, 220.0, dist);

	// Detail normals: two scrolling normal maps (world space xz).
	vec2 uv1 = wp.xz * 0.045 + vec2(wave_time * 0.021, wave_time * 0.013);
	vec2 uv2 = wp.xz * 0.12 + vec2(-wave_time * 0.017, wave_time * 0.024);
	vec2 na = texture(normal_a, uv1).rg * 2.0 - 1.0;
	vec2 nb = texture(normal_b, uv2).rg * 2.0 - 1.0;
	vec2 detail = (na + nb * 0.7) * normal_strength * mix(0.35, 1.0, detail_fade);
	if (quality >= 3) {
		vec2 nc = texture(normal_b, wp.xz * 0.31 + vec2(wave_time * 0.05, -wave_time * 0.03)).rg * 2.0 - 1.0;
		detail += nc * 0.25 * normal_strength * detail_fade;
	}
	vec3 wn = normalize(v_wnormal + vec3(detail.x, 0.0, detail.y));
	bool above = CAMERA_POSITION_WORLD.y > v_world.y;
	vec3 n_world = above ? wn : -wn;
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	float surf_z = VERTEX.z;
	float scene_z = linear_view_z(SCREEN_UV, INV_PROJECTION_MATRIX);
	float thickness = max(surf_z - scene_z, 0.0);   // along view z

	// Refraction with "object in front" rejection.
	vec2 ref_off = n_world.xz * refraction_strength * clamp(thickness * 0.5, 0.0, 1.0) * mix(0.4, 1.0, detail_fade);
	vec2 ruv = clamp(SCREEN_UV + ref_off, vec2(0.001), vec2(0.999));
	float rz = linear_view_z(ruv, INV_PROJECTION_MATRIX);
	if (rz > surf_z) {
		ruv = SCREEN_UV;
		rz = scene_z;
	}
	float r_thick = max(surf_z - rz, 0.0);
	vec3 refr = textureLod(screen_tex, ruv, 0.0).rgb;

	float NdotV = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - NdotV, 5.0);

	if (above) {
		// Water colour by optical thickness.
		float k = 1.0 - exp(-r_thick * 0.045);
		vec3 body = mix(shallow_color, mid_color, smoothstep(0.0, 0.55, k));
		body = mix(body, deep_color, smoothstep(0.45, 1.0, k));
		float trans = exp(-r_thick * absorption);
		vec3 tinted = refr * mix(vec3(1.0), shallow_color * 1.35, 0.45);
		vec3 col = mix(body, tinted, trans);
		// Subsurface glow on wave flanks facing the sun-ish direction.
		float sss = clamp(v_height * 1.6 + 0.2, 0.0, 1.0) * (1.0 - NdotV) * 0.35;
		col += sss_color * sss * (1.0 - trans);

		// Foam: shoreline contact + breaking surf lines + wave crests.
		float t = wave_time;
		float foam_n = texture(foam_tex, wp.xz * 0.21 + vec2(t * 0.02, -t * 0.015)).r;
		float foam_n2 = texture(foam_tex, wp.xz * 0.07 - vec2(t * 0.01, t * 0.012)).r;
		float contact = 1.0 - smoothstep(0.0, 1.1 + foam_n * 0.8, thickness);
		float sd = wi_shore_distance(wp.xz);
		float surf_band = smoothstep(-3.0, 0.0, sd) * (1.0 - smoothstep(6.0, 18.0, sd));
		float surf_lines = smoothstep(0.72, 0.95, sin(sd * 0.85 + t * 1.6 + foam_n2 * 3.0) * 0.5 + 0.5);
		float foam = max(contact, surf_lines * surf_band * 0.8);
		if (quality >= 2) {
			float crest = smoothstep(0.42, 0.62, v_height + (foam_n2 - 0.5) * 0.3);
			foam = max(foam, crest * 0.45);
		}
		foam *= smoothstep(0.35, 0.65, foam_n + foam * 0.35);
		foam = clamp(foam, 0.0, 1.0) * mix(0.5, 1.0, detail_fade);

		// Screen-space reflections (Mobile fallback for Environment SSR).
		float ssr_w = 0.0;
		vec3 ssr_col = vec3(0.0);
		if (ssr_enabled && quality >= 2 && dist < 260.0) {
			vec3 rd = reflect(normalize(VERTEX), NORMAL);
			if (rd.y > -0.2) {
				vec3 p = VERTEX;
				float stp = 0.4 + dist * 0.015;
				int steps = int(ssr_steps);
				for (int i = 0; i < 48; i++) {
					if (i >= steps) {
						break;
					}
					p += rd * stp;
					stp *= 1.18;
					vec4 cp = PROJECTION_MATRIX * vec4(p, 1.0);
					vec2 suv = cp.xy / cp.w * 0.5 + 0.5;
					if (suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0 || p.z > -0.05) {
						break;
					}
					float sz = linear_view_z(suv, INV_PROJECTION_MATRIX);
					if (sz > p.z && sz - p.z < stp * 2.5 + 0.6) {
						vec2 e = smoothstep(vec2(0.0), vec2(0.12), suv) * (1.0 - smoothstep(vec2(0.88), vec2(1.0), suv));
						ssr_w = e.x * e.y * (1.0 - float(i) / float(steps));
						ssr_col = textureLod(screen_tex, suv, 0.0).rgb;
						break;
					}
				}
			}
		}

		EMISSION = col * (1.0 - fres) * (1.0 - foam) + ssr_col * fres * ssr_w * 0.9;
		ALBEDO = foam_color * foam;
		ROUGHNESS = mix(0.035, 0.6, foam);
		SPECULAR = mix(0.36, 0.08, ssr_w) * (1.0 - foam * 0.7);
	} else {
		// Seen from below: Snell's window + total internal reflection.
		float cosv = NdotV;
		float window = smoothstep(0.6, 0.74, cosv);
		vec3 sky_side = textureLod(screen_tex, clamp(SCREEN_UV + n_world.xz * 0.06, vec2(0.001), vec2(0.999)), 0.0).rgb;
		vec3 col = mix(under_color * 0.85, sky_side * 1.25 + vec3(0.04, 0.09, 0.1), window);
		float ring = 1.0 - abs(window * 2.0 - 1.0);
		col += vec3(0.55, 0.9, 1.0) * ring * 0.22;
		EMISSION = col;
		ALBEDO = vec3(0.0);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
	}
}
