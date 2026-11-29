// Ray / manta wing undulation + skin. Mesh: span along X, head at -Z.
// UV: x = -1..1 across the span, y = 0..1 nose→tail. UV2.x part: 0 top, 1 belly, 2 eye, 3 tail.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform float half_span = 0.5;
uniform float flap_speed = 3.0;
uniform float flap_amp = 0.12;
uniform float phase = 0.0;
uniform float wave_len = 1.6;
uniform vec4 top_color : source_color = vec4(0.45, 0.38, 0.28, 1.0);
uniform vec4 spot_color : source_color = vec4(0.2, 0.15, 0.1, 1.0);
uniform vec4 belly_color : source_color = vec4(0.95, 0.93, 0.9, 1.0);
uniform vec4 patch_color : source_color = vec4(0.92, 0.92, 0.95, 1.0);
uniform int pattern = 0; // 0 spotted stingray, 1 manta shoulder patches
uniform float flap_intensity = 1.0;

varying float v_part;
varying vec2 v_uv;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void vertex() {
	float ax = abs(VERTEX.x) / half_span;
	float w = sin(TIME * flap_speed + phase - VERTEX.z * wave_len);
	VERTEX.y += w * flap_amp * flap_intensity * pow(clamp(ax, 0.0, 1.2), 1.6);
	// tail whip
	if (UV2.x > 2.5) {
		VERTEX.x += sin(TIME * flap_speed * 0.7 + phase - VERTEX.z * 3.0) * 0.06 * max(VERTEX.z, 0.0);
	}
	v_part = UV2.x;
	v_uv = UV;
}

void fragment() {
	float belly = step(0.5, v_part) * (1.0 - step(1.5, v_part));
	float eye = step(1.5, v_part) * (1.0 - step(2.5, v_part));
	vec3 c = top_color.rgb;
	if (pattern == 0) {
		vec2 g = v_uv * vec2(9.0, 7.0);
		vec2 f = fract(g) - 0.5;
		float spot = (1.0 - smoothstep(0.12, 0.3, length(f))) * step(0.45, hash21(floor(g)));
		c = mix(c, spot_color.rgb, spot * 0.8);
		c *= 0.85 + 0.3 * smoothstep(0.9, 0.2, abs(v_uv.x));
	} else {
		float sh = (1.0 - smoothstep(0.1, 0.35, length(vec2(abs(v_uv.x) - 0.32, v_uv.y - 0.3) * vec2(1.6, 2.2))));
		c = mix(c, patch_color.rgb * 0.75, sh * 0.85);
	}
	c = mix(c, belly_color.rgb, belly);
	c = mix(c, vec3(0.02), eye);
	ALBEDO = c;
	ROUGHNESS = mix(0.6, 0.15, eye);
	SPECULAR = 0.45;
	RIM = 0.2;
}
