// Painted fibreglass / wooden-plank hull with stripes, antifouling bottom,
// waterline grime and progressive damage (soot + cracks). Works in the boat's
// local space so the paint scheme sticks to the hull while it rolls and sinks.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 base_color : source_color = vec3(0.92, 0.93, 0.95);
uniform vec3 stripe_color : source_color = vec3(0.1, 0.25, 0.6);
uniform float stripe_y = 0.45;
uniform float stripe_h = 0.0;
uniform vec3 stripe2_color : source_color = vec3(0.95, 0.75, 0.1);
uniform float stripe2_y = 0.3;
uniform float stripe2_h = 0.0;
uniform vec3 bottom_color : source_color = vec3(0.45, 0.08, 0.08);
uniform float waterline_y = 0.04;
uniform float wood = 0.0;
uniform float plank_h = 0.16;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.28;
uniform float grime = 0.35;
uniform float damage : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_local;
varying vec3 v_local_n;

float hb_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float hb_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hb_hash(i), hb_hash(i + vec2(1.0, 0.0)), u.x),
			mix(hb_hash(i + vec2(0.0, 1.0)), hb_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float hb_fbm(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * hb_noise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	v_local = VERTEX;
	v_local_n = NORMAL;
}

void fragment() {
	vec3 p = v_local;
	float up = abs(v_local_n.y);
	float horizontal = step(0.7, up);
	// side surfaces: (length, height); decks / floors: (length, width)
	vec2 q = mix(vec2(p.z, p.y), vec2(p.z, p.x), horizontal);
	vec3 col = base_color;
	float rough = roughness_base;
	float spec = 0.55;

	if (wood > 0.5) {
		float band = q.y / plank_h;
		float idx = floor(band);
		float f = fract(band);
		float tone = hb_hash(vec2(idx, 7.0)) * 0.24 - 0.1;
		float grain = hb_fbm(vec2(q.x * 1.6 + idx * 5.1, f * 5.0 + idx * 3.0));
		float fine = hb_noise(vec2(q.x * 34.0, f * 3.0 + idx * 13.0));
		col = base_color * (0.82 + tone + grain * 0.32 + fine * 0.07);
		float seam = smoothstep(0.0, 0.07, f) * (1.0 - smoothstep(0.93, 1.0, f));
		col *= mix(0.42, 1.0, seam);
		rough = mix(0.88, 0.62, grain);
		spec = 0.3;
	}

	if (horizontal < 0.5) {
		if (stripe_h > 0.0 && abs(p.y - stripe_y) < stripe_h * 0.5) {
			col = stripe_color;
			rough = min(rough, 0.3);
		}
		if (stripe2_h > 0.0 && abs(p.y - stripe2_y) < stripe2_h * 0.5) {
			col = stripe2_color;
			rough = min(rough, 0.3);
		}
	}

	if (p.y < waterline_y) {
		col = bottom_color * (0.85 + 0.2 * hb_fbm(q * 3.0));
		rough = 0.7;
		spec = 0.35;
		float algae = smoothstep(waterline_y - 0.3, waterline_y, p.y) * hb_fbm(q * 6.0);
		col = mix(col, vec3(0.16, 0.28, 0.1), algae * 0.45 * grime);
	} else {
		float streak = (1.0 - smoothstep(waterline_y, waterline_y + 0.4, p.y)) * hb_fbm(vec2(q.x * 4.0, q.y * 0.6));
		col = mix(col, col * vec3(0.72, 0.7, 0.58), streak * grime);
	}

	if (damage > 0.01) {
		float n = hb_fbm(q * 1.7 + vec2(3.1, 7.7));
		float lo = 1.0 - damage * 0.95;
		float soot = smoothstep(lo, lo + 0.18, n);
		col = mix(col, vec3(0.06, 0.05, 0.045), soot * 0.85);
		float c1 = abs(hb_fbm(q * 4.2 + vec2(11.0, 2.0)) - 0.5);
		float crack = (1.0 - smoothstep(0.0, 0.022, c1)) * smoothstep(0.25, 0.6, damage);
		crack *= step(0.55 - damage * 0.35, hb_fbm(q * 0.9 + vec2(2.0, 5.0)));
		col = mix(col, vec3(0.02), crack);
		rough = mix(rough, 0.92, soot);
	}

	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = 0.0;
}
