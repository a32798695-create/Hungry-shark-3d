// Megalodon skin (original design): dark countershading with a ragged, mottled belly line,
// six deep gill slits (dark interior, lit septa, tilted normals), healed scars, rake marks
// and old bite rings, fresh wounds that spread with the damage taken (`wounds` 0..1),
// dark fin tips, snout pores, wet clear-coat specular and a damage flash.
// Geometry is normalised body space (see res://boss/visual/megalodon_mesh_builder.gd).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://boss/shaders/mega_deform.gdshaderinc"

uniform vec4 top_color : source_color = vec4(0.085, 0.1, 0.115, 1.0);
uniform vec4 mid_color : source_color = vec4(0.24, 0.26, 0.28, 1.0);
uniform vec4 belly_color : source_color = vec4(0.76, 0.75, 0.7, 1.0);
uniform vec4 mouth_color : source_color = vec4(0.38, 0.05, 0.07, 1.0);
uniform vec4 gill_color : source_color = vec4(0.1, 0.012, 0.02, 1.0);
uniform vec4 scar_color : source_color = vec4(0.6, 0.59, 0.57, 1.0);
uniform vec4 wound_color : source_color = vec4(0.5, 0.02, 0.035, 1.0);
uniform vec4 fin_tip_color : source_color = vec4(0.035, 0.04, 0.045, 1.0);
uniform vec4 flash_color : source_color = vec4(1.0, 0.3, 0.22, 1.0);
uniform float belly_line = 0.6;
uniform float gill_u0 = 0.212;
uniform float gill_sp = 0.019;
uniform float gill_slant = 0.022;
uniform float wounds = 0.0;
uniform float flash = 0.0;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D pattern_noise : hint_default_white, filter_linear_mipmap, repeat_enable;

varying float v_side;

float gill_u(int i, float v) {
	float dv = v - 0.42;
	return gill_u0 + float(i) * gill_sp + dv * gill_slant + dv * dv * 0.03;
}

float gill_band(int i, float v) {
	float top = 0.2 + 0.012 * float(i);
	float bot = 0.63 - 0.018 * float(i);
	return smoothstep(top, top + 0.035, v) * (1.0 - smoothstep(bot - 0.035, bot, v));
}

// Skin height profile across a slit (dk in slit spacings): groove + raised septum behind.
float gill_h(float dk) {
	return -exp(-dk * dk / 0.0256) + 0.45 * exp(-pow((dk - 0.28) / 0.2, 2.0));
}

// Parallel rake scratches inside an elliptical patch (isotropic body coordinates).
float rake(vec2 p, vec2 c, float ang, vec2 size, float lines, float width) {
	vec2 d = p - c;
	float ca = cos(ang);
	float sa = sin(ang);
	vec2 q = vec2(ca * d.x + sa * d.y, -sa * d.x + ca * d.y);
	float e = length(q / size);
	float mask = 1.0 - smoothstep(0.5, 1.0, e);
	float k = q.y / size.y * lines * 0.5 + 0.5;
	float l = abs(fract(k) - 0.5) * 2.0;
	return (1.0 - smoothstep(width * 0.5, width, l)) * mask;
}

// Elliptical ring of tooth punctures (a bite from another giant). x = pits, y = outline.
vec2 bite_ring(vec2 p, vec2 c, vec2 r, float rot) {
	vec2 d = p - c;
	float ca = cos(rot);
	float sa = sin(rot);
	d = vec2(ca * d.x + sa * d.y, -sa * d.x + ca * d.y);
	vec2 q = d / r;
	float rr = length(q);
	if (rr > 1.6) {
		return vec2(0.0);
	}
	float a = atan(q.y, q.x);
	float gap = 1.0 - smoothstep(0.8, 0.93, abs(cos(a)));
	float rm = 0.5 * (r.x + r.y);
	float ringd = abs(rr - 1.0) * rm;
	float f = fract(a / 6.2831853 * 24.0);
	float step_len = 6.2831853 * rm / 24.0;
	float pd = length(vec2((f - 0.5) * step_len, ringd));
	float pits = (1.0 - smoothstep(0.0022, 0.0036, pd)) * gap;
	float outline = (1.0 - smoothstep(0.0008, 0.0022, ringd)) * gap;
	return vec2(pits, outline);
}

void vertex() {
	v_side = VERTEX.x >= 0.0 ? 1.0 : -1.0;
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	vec3 t = TANGENT;
	mega_deform(v, n, t);
	VERTEX = v;
	NORMAL = n;
	TANGENT = t;
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float fin = COLOR.r;
	float fin_span = COLOR.g;
	float mouth = COLOR.b;
	float ao = COLOR.a;
	bool right = v_side > 0.0;
	float so = right ? 0.0 : 0.37;

	// ---- countershading
	float n1 = texture(pattern_noise, vec2(u * 2.0 + so, v * 0.7)).r;
	float n2 = texture(pattern_noise, vec2(u * 7.0 + 0.31, v * 3.0 + 0.17 + so)).r;
	float line = belly_line + (n1 - 0.5) * 0.16 + (n2 - 0.5) * 0.06;
	float belly = smoothstep(line - 0.015, line + 0.015, v);
	vec3 col = mix(top_color.rgb, mid_color.rgb, smoothstep(0.05, line, v));
	col *= 0.85 + 0.3 * texture(pattern_noise, vec2(u * 11.0 + so, v * 4.0)).r;
	float blot = smoothstep(0.6, 0.68, texture(pattern_noise, vec2(u * 16.0 + so, v * 6.0 + 0.4)).r);
	float near_line = exp(-pow((v - line) / 0.06, 2.0));
	col = mix(col, top_color.rgb * 0.55, blot * near_line * 0.75 * (1.0 - fin * 0.5));
	vec3 bel = belly_color.rgb * (0.9 + 0.12 * n2);
	col = mix(col, bel, belly);
	float bspeck = step(0.7, texture(pattern_noise, vec2(u * 30.0 + so, v * 12.0)).r)
		* belly * (1.0 - smoothstep(line + 0.02, line + 0.12, v));
	col = mix(col, mid_color.rgb, bspeck * 0.55);
	col *= mix(1.0, ao, 0.85);

	// ---- gill slits
	float gill_core = 0.0;
	float gill_tilt = 0.0;
	float gill_lit = 0.0;
	if (fin < 0.5 && mouth < 0.5 && u > gill_u0 - 0.03 && u < gill_u0 + 6.0 * gill_sp + 0.02) {
		for (int i = 0; i < 6; i++) {
			float band = gill_band(i, v);
			if (band <= 0.0) {
				continue;
			}
			float dk = (u - gill_u(i, v)) / gill_sp;
			if (abs(dk) > 0.8) {
				continue;
			}
			gill_core = max(gill_core, (1.0 - smoothstep(0.045, 0.11, abs(dk))) * band);
			float e = 0.04;
			gill_tilt += (gill_h(dk + e) - gill_h(dk - e)) / (2.0 * e) * band;
			gill_lit = max(gill_lit, smoothstep(0.1, 0.18, dk) * (1.0 - smoothstep(0.3, 0.5, dk)) * band);
		}
	}

	// ---- healed scars, rake marks, old bites
	vec2 P = vec2(u, v * 0.34);
	float s1 = texture(pattern_noise, vec2(u * 6.0 + 0.3 + so, v * 2.6 + 0.7)).r;
	float m1 = smoothstep(0.56, 0.68, texture(pattern_noise, vec2(u * 1.3 + 0.5 + so, v * 0.8 + 0.2)).r);
	float scar = (1.0 - smoothstep(0.0, 0.014, abs(s1 - 0.5))) * m1;
	float s2 = texture(pattern_noise, vec2(u * 13.0 + 0.8 + so, v * 4.5 + 0.1)).r;
	float m2 = smoothstep(0.58, 0.7, texture(pattern_noise, vec2(u * 2.4 + 0.15 + so, v * 1.4 + 0.65)).r);
	scar = max(scar, (1.0 - smoothstep(0.0, 0.01, abs(s2 - 0.5))) * m2 * 0.8);
	float rk = 0.0;
	vec2 old_bite;
	if (right) {
		rk = max(rk, rake(P, vec2(0.34, 0.082), 0.5, vec2(0.05, 0.012), 4.0, 0.22));
		rk = max(rk, rake(P, vec2(0.68, 0.136), -0.3, vec2(0.04, 0.01), 3.0, 0.22));
		old_bite = bite_ring(P, vec2(0.56, 0.122), vec2(0.036, 0.026), 0.4);
	} else {
		rk = max(rk, rake(P, vec2(0.47, 0.143), 0.35, vec2(0.06, 0.014), 4.0, 0.2));
		rk = max(rk, rake(P, vec2(0.25, 0.102), -0.6, vec2(0.035, 0.009), 3.0, 0.24));
		old_bite = bite_ring(P, vec2(0.4, 0.095), vec2(0.03, 0.022), -0.3);
	}
	// Long healed gash across the top of the head (symmetric across the midline).
	rk = max(rk, rake(P, vec2(0.085, 0.0), 0.12, vec2(0.055, 0.0035), 1.0, 0.6));
	float scar_all = clamp(scar + rk * 0.9 + old_bite.y * 0.6, 0.0, 1.0)
		* (1.0 - belly * 0.6) * (1.0 - mouth) * (1.0 - fin * 0.4);
	col = mix(col, scar_color.rgb * (0.85 + 0.3 * n2), scar_all * 0.72);
	col = mix(col, top_color.rgb * 0.35, old_bite.x * 0.9 * (1.0 - mouth));

	// ---- fresh battle wounds (grow with the damage taken)
	float fresh = 0.0;
	float halo = 0.0;
	if (wounds > 0.01) {
		float nw = texture(pattern_noise, vec2(u * 5.0 + 0.71 + so, v * 2.2 + 0.13)).r;
		float mw = texture(pattern_noise, vec2(u * 1.7 + 0.37 + so, v * 0.9 + 0.55)).r;
		float thr = mix(0.78, 0.36, wounds);
		float area = smoothstep(thr, thr + 0.06, mw);
		float dl = abs(nw - 0.5);
		fresh = (1.0 - smoothstep(0.0, 0.012, dl)) * area;
		halo = (1.0 - smoothstep(0.0, 0.035, dl)) * area;
		vec2 c1 = right ? vec2(0.3, 0.1) : vec2(0.62, 0.112);
		vec2 c2 = right ? vec2(0.47, 0.06) : vec2(0.2, 0.13);
		vec2 c3 = right ? vec2(0.72, 0.09) : vec2(0.5, 0.07);
		vec2 fb = bite_ring(P, c1, vec2(0.024, 0.017), 0.2) * smoothstep(0.15, 0.3, wounds);
		fb = max(fb, bite_ring(P, c2, vec2(0.02, 0.015), -0.4) * smoothstep(0.45, 0.6, wounds));
		fb = max(fb, bite_ring(P, c3, vec2(0.022, 0.016), 0.7) * smoothstep(0.7, 0.85, wounds));
		fresh = max(fresh, max(fb.x, fb.y * 0.8));
		halo = max(halo, fb.y);
		float fm = (1.0 - mouth) * (1.0 - fin * 0.5);
		fresh *= fm;
		halo *= fm;
	}
	col = mix(col, vec3(0.5, 0.26, 0.26), halo * 0.35);
	col = mix(col, wound_color.rgb, fresh);

	// ---- fins, snout pores, mouth interior
	float tip = smoothstep(0.62, 0.95, fin_span) * fin;
	col = mix(col, fin_tip_color.rgb, tip * (0.45 + 0.4 * belly));
	float pores = step(0.78, texture(pattern_noise, vec2(u * 60.0, v * 26.0)).r)
		* (1.0 - smoothstep(0.04, 0.1, u)) * (1.0 - fin) * (1.0 - mouth);
	col *= 1.0 - pores * 0.4;
	col = mix(col, gill_color.rgb, gill_core * 0.95);
	col += vec3(0.035) * gill_lit;
	vec3 mc = mix(mouth_color.rgb, mouth_color.rgb * 0.22, smoothstep(0.06, 0.19, u));
	col = mix(col, mc, mouth);
	col = mix(col, flash_color.rgb, flash * 0.45);

	ALBEDO = col;
	float rough = mix(0.2, 0.32, belly);
	rough = mix(rough, 0.5, scar_all * 0.6);
	rough = mix(rough, 0.12, fresh);
	rough = mix(rough, 0.6, gill_core);
	rough = mix(rough, 0.3, mouth);
	rough += (n2 - 0.5) * 0.08;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	SPECULAR = 0.6;
	METALLIC = 0.0;
	CLEARCOAT = 0.5 * (1.0 - mouth) * (1.0 - gill_core);
	CLEARCOAT_ROUGHNESS = 0.2;
	vec3 nm = texture(detail_normal, vec2(u * 44.0, v * 12.0)).rgb * 2.0 - 1.0;
	nm.xy *= (1.0 - mouth) * (1.0 - fresh * 0.6) * 0.8;
	nm.x -= clamp(gill_tilt * 0.3, -0.7, 0.7);
	nm.z = max(nm.z, 0.2);
	NORMAL_MAP = normalize(nm) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
	AO = ao;
	AO_LIGHT_AFFECT = 0.4;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	RIM = 0.22 * (1.0 - mouth);
	RIM_TINT = 0.4;
	EMISSION = flash_color.rgb * flash * (0.3 + fres);
}
