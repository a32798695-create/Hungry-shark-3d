// Procedural fish skin: countershading, stripes / mottling, scale pattern,
// iridescence, fins, eyes and emissive photophores. Swimming wiggle in the
// vertex shader (per-instance phase/speed from MultiMesh INSTANCE_CUSTOM).
// Mesh convention: head at -Z, tail at +Z, length = body_length.
// UV.x: 0 head → 1 tail, UV.y: 0 back → 1 belly. UV2.x = part id:
// 0 body, 1 fin, 2 eye, 3 glow (lure / photophore organ).
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float body_length = 0.5;
uniform float wiggle_amp = 0.09;
uniform float wiggle_freq = 5.0;
uniform float wiggle_speed = 9.0;

uniform vec4 color_top : source_color = vec4(0.12, 0.3, 0.45, 1.0);
uniform vec4 color_side : source_color = vec4(0.7, 0.75, 0.8, 1.0);
uniform vec4 color_belly : source_color = vec4(0.95, 0.95, 0.95, 1.0);
uniform vec4 color_fin : source_color = vec4(0.5, 0.55, 0.6, 1.0);
uniform vec4 color_stripe : source_color = vec4(0.05, 0.05, 0.05, 1.0);
// 0 none, 1 vertical bands, 2 lateral stripe, 3 mottled spots, 4 dorsal spots
uniform int stripe_mode = 0;
uniform float stripe_count = 4.0;
uniform float stripe_width = 0.35;
uniform float scale_density = 26.0;
uniform float iridescence = 0.0;
uniform float metallic_amount = 0.2;
uniform float roughness_amount = 0.45;
uniform vec4 glow_color : source_color = vec4(0.3, 0.9, 1.0, 1.0);
uniform float glow_strength = 0.0;
uniform float photophores = 0.0;
// v1.1: glowing lateral stripe / fin edges (rare cave fish) and lure pulse (anglerfish)
uniform float glow_stripe = 0.0;
uniform float glow_fins = 0.0;
uniform float glow_pulse = 0.0;

varying float v_part;
varying vec2 v_uv;
varying float v_phase;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	float phase = INSTANCE_CUSTOM.x * 6.2831853;
	float speed = INSTANCE_CUSTOM.y;
	float t = clamp(VERTEX.z / body_length + 0.5, 0.0, 1.0);
	float amp = wiggle_amp * body_length * (0.12 + 0.88 * t * t) * (0.45 + speed);
	float w = sin(TIME * wiggle_speed * (0.55 + speed * 0.9) + phase - t * wiggle_freq);
	VERTEX.x += w * amp;
	// tiny body roll with the beat
	VERTEX.y += w * amp * 0.08 * VERTEX.x;
	v_part = UV2.x;
	v_uv = UV;
	v_phase = phase;
}

void fragment() {
	vec2 uv = v_uv;
	float fin = step(0.5, v_part) * (1.0 - step(1.5, v_part));
	float eye = step(1.5, v_part) * (1.0 - step(2.5, v_part));
	float glow = step(2.5, v_part);

	vec3 base = mix(color_top.rgb, color_side.rgb, smoothstep(0.12, 0.42, uv.y));
	base = mix(base, color_belly.rgb, smoothstep(0.55, 0.82, uv.y));

	float s = 0.0;
	if (stripe_mode == 1) {
		float band = fract(uv.x * stripe_count + 0.25);
		s = (1.0 - smoothstep(stripe_width - 0.06, stripe_width, band)) * smoothstep(0.08, 0.16, uv.x) * (1.0 - smoothstep(0.88, 0.95, uv.x));
		s *= 1.0 - smoothstep(0.7, 0.9, uv.y);
	} else if (stripe_mode == 2) {
		s = 1.0 - smoothstep(0.0, stripe_width * 0.1, abs(uv.y - 0.42));
		s *= smoothstep(0.1, 0.2, uv.x);
	} else if (stripe_mode == 3) {
		vec2 cell = floor(uv * vec2(stripe_count * 3.0, stripe_count * 1.5));
		vec2 f = fract(uv * vec2(stripe_count * 3.0, stripe_count * 1.5)) - 0.5;
		float h = hash21(cell);
		s = (1.0 - smoothstep(0.18, 0.38, length(f))) * step(0.45, h);
		s *= 1.0 - smoothstep(0.6, 0.85, uv.y);
	} else if (stripe_mode == 4) {
		vec2 cell = floor(uv * vec2(stripe_count * 4.0, stripe_count * 2.0));
		vec2 f = fract(uv * vec2(stripe_count * 4.0, stripe_count * 2.0)) - 0.5;
		s = (1.0 - smoothstep(0.12, 0.25, length(f))) * step(0.5, hash21(cell)) * (1.0 - smoothstep(0.2, 0.45, uv.y));
	}
	base = mix(base, color_stripe.rgb, s);

	// overlapping scales
	vec2 sc = uv * vec2(scale_density, scale_density * 0.45);
	sc.x += 0.5 * mod(floor(sc.y), 2.0);
	vec2 f = fract(sc) - 0.5;
	float scale_edge = smoothstep(0.32, 0.5, length(f * vec2(1.0, 1.3)));
	base *= 1.0 - scale_edge * 0.18 * (1.0 - fin);

	// fins: translucent-looking with rays
	float rays = 0.5 + 0.5 * sin(uv.x * 90.0);
	vec3 fin_col = color_fin.rgb * (0.8 + 0.25 * rays);
	base = mix(base, fin_col, fin);
	base = mix(base, vec3(0.015, 0.015, 0.02), eye);

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	vec3 irid = 0.5 + 0.5 * cos(6.2831853 * (fres * 1.3 + uv.x * 0.6 + vec3(0.0, 0.33, 0.67)));
	base = mix(base, base * irid * 1.7, iridescence * (0.35 + fres) * (1.0 - fin) * (1.0 - eye));

	// photophores: rows of glowing dots along the belly
	float ph = 0.0;
	if (photophores > 0.5) {
		vec2 pp = vec2(uv.x * 16.0, uv.y * 9.0);
		vec2 pf = fract(pp) - 0.5;
		float row = step(4.5, pp.y) * (1.0 - step(7.5, pp.y)) * step(0.12, uv.x) * (1.0 - step(0.86, uv.x));
		ph = (1.0 - smoothstep(0.16, 0.32, length(pf))) * row;
	}

	ALBEDO = base;
	METALLIC = metallic_amount * (1.0 - fin) * (1.0 - eye);
	ROUGHNESS = mix(mix(roughness_amount, 0.6, fin), 0.08, eye);
	SPECULAR = 0.5 + eye * 0.4;
	RIM = 0.25;
	RIM_TINT = 0.6;
	float pulse = 1.0 - glow_pulse * (0.5 + 0.5 * sin(TIME * 2.4 + v_phase));
	float extra = s * glow_stripe * (1.0 - fin) + fin * glow_fins * (0.45 + 0.55 * rays) * smoothstep(0.3, 1.0, uv.x + 0.4);
	EMISSION = glow_color.rgb * glow_strength * (glow * pulse + ph + extra * (0.75 + 0.25 * pulse)) + base * 0.04;
}
