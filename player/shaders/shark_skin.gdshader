// Shark skin: countershading, denticles, gill slits, scars, stripes, wet specular,
// rim light, damage flash and frenzy glow + travelling-wave swimming deformation.
// Geometry is in normalised body space (length 1, snout at z = -0.5).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float swim_phase = 0.0;
uniform float swim_amp = 0.06;      // lateral tail amplitude (body lengths)
uniform float turn_bend = 0.0;      // -1..1
uniform float wave_number = 6.0;    // radians per body length

uniform vec4 top_color : source_color = vec4(0.30, 0.35, 0.40, 1.0);
uniform vec4 mid_color : source_color = vec4(0.47, 0.52, 0.57, 1.0);
uniform vec4 belly_color : source_color = vec4(0.94, 0.94, 0.91, 1.0);
uniform vec4 mouth_color : source_color = vec4(0.40, 0.06, 0.08, 1.0);
uniform vec4 fin_tip_color : source_color = vec4(0.05, 0.06, 0.08, 1.0);
uniform vec4 tint : source_color = vec4(1.0);
uniform float belly_line = 0.56;
uniform float belly_noise = 0.1;
uniform float stripe_strength = 0.0;
uniform float scar_amount = 0.5;
uniform float metallic_amount = 0.0;
uniform float roughness_base = 0.36;
uniform float gill_start = 0.165;
uniform float gill_spacing = 0.016;
uniform float flash = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 0.28, 0.22, 1.0);
uniform float glow = 0.0;
uniform vec4 glow_color : source_color = vec4(1.0, 0.62, 0.12, 1.0);
uniform sampler2D denticle_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D pattern_noise : hint_default_white, filter_linear_mipmap, repeat_enable;

float body_offset(float u) {
	float env = smoothstep(0.26, 1.0, u);
	env = env * env * (0.55 + 0.45 * env);
	float wave = sin(u * wave_number - swim_phase) * swim_amp * env;
	float b = max(u - 0.4, 0.0);
	return wave + turn_bend * b * b * 0.75;
}

void vertex() {
	float u = VERTEX.z + 0.5;
	float off = body_offset(u);
	float slope = (body_offset(u + 0.01) - off) / 0.01;
	VERTEX.x += off;
	NORMAL = normalize(vec3(NORMAL.x, NORMAL.y, NORMAL.z - slope * NORMAL.x));
	TANGENT = normalize(vec3(TANGENT.x + slope * TANGENT.z, TANGENT.y, TANGENT.z));
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float fin = COLOR.r;
	float fin_span = COLOR.g;
	float mouth = COLOR.b;

	float n1 = texture(pattern_noise, vec2(u * 2.0, v * 0.7)).r;
	float n2 = texture(pattern_noise, vec2(u * 7.0 + 0.31, v * 3.0 + 0.17)).r;
	float line = belly_line + (n1 - 0.5) * belly_noise * 2.0 + (n2 - 0.5) * belly_noise * 0.7;
	float belly = smoothstep(line - 0.012, line + 0.012, v);

	vec3 col = mix(top_color.rgb, mid_color.rgb, smoothstep(0.04, line, v));
	col *= 0.9 + 0.18 * texture(pattern_noise, vec2(u * 13.0, v * 5.0)).r;

	float stripes = smoothstep(0.58, 0.82, sin(u * 75.0 + n1 * 10.0 + v * 6.0) * 0.5 + 0.5);
	stripes *= (1.0 - belly) * smoothstep(0.18, 0.32, u) * (1.0 - smoothstep(0.88, 1.0, u)) * (1.0 - smoothstep(0.25, 0.6, v));
	col = mix(col, col * 0.42, stripes * stripe_strength);

	col = mix(col, belly_color.rgb, belly);
	col *= tint.rgb;

	// Dark fin tips (strongest on the underside of the pectorals).
	float tip = smoothstep(0.68, 0.96, fin_span) * fin;
	col = mix(col, fin_tip_color.rgb, tip * (0.3 + 0.55 * belly));
	// Fin trailing translucency hint: slightly lighter edges on the back fins.
	col = mix(col, col * 1.15, fin * (1.0 - belly) * 0.15);

	// Gill slits (body only, both flanks).
	float gills = 0.0;
	if (fin < 0.5) {
		for (int i = 0; i < 5; i++) {
			float fi = float(i);
			float gu = gill_start + fi * gill_spacing + (v - 0.42) * 0.014;
			float band = smoothstep(0.2 + fi * 0.008, 0.27 + fi * 0.008, v) * (1.0 - smoothstep(0.55, 0.63, v));
			float lw = 0.0022 + fi * 0.00012;
			gills = max(gills, (1.0 - smoothstep(lw * 0.35, lw, abs(u - gu))) * band);
		}
	}
	col = mix(col, top_color.rgb * 0.16, gills * 0.9 * (1.0 - mouth));

	// Healed scars on the back and flanks.
	float s = texture(pattern_noise, vec2(u * 6.0 + 0.3, v * 2.6 + 0.7)).r;
	float scar_mask = smoothstep(0.6, 0.72, texture(pattern_noise, vec2(u * 1.3 + 0.5, v * 0.8 + 0.2)).r);
	float scar = (1.0 - smoothstep(0.0, 0.012, abs(s - 0.5))) * scar_mask * (1.0 - belly) * (1.0 - fin);
	col = mix(col, col * 1.5 + 0.07, scar * scar_amount);

	// Ampullae pores on the snout.
	float pores = step(0.8, texture(pattern_noise, vec2(u * 60.0, v * 26.0)).r) * (1.0 - smoothstep(0.05, 0.11, u)) * (1.0 - fin);
	col *= 1.0 - pores * 0.35;

	col = mix(col, mouth_color.rgb, mouth);
	col = mix(col, flash_color.rgb, flash * 0.45);

	ALBEDO = col;
	METALLIC = metallic_amount * (1.0 - belly) * (1.0 - mouth);
	ROUGHNESS = clamp(mix(roughness_base, 0.6, mouth) + gills * 0.35 + scar * 0.1, 0.05, 1.0);
	SPECULAR = 0.55;
	NORMAL_MAP = texture(denticle_normal, vec2(u * 34.0, v * 9.0)).rgb;
	NORMAL_MAP_DEPTH = 0.5 * (1.0 - mouth);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	RIM = 0.3 * (1.0 - mouth);
	RIM_TINT = 0.55;
	EMISSION = flash_color.rgb * flash * (0.35 + fres) + glow_color.rgb * glow * (0.18 + 1.8 * fres);
}
