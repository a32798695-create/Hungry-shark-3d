// Stylised title text: vertical gradient on the glyph fill, a moving light shine,
// outline / shadow glyphs (dark vertex colour) are left untouched.
shader_type canvas_item;

uniform vec4 color_top : source_color = vec4(1.0, 0.98, 0.92, 1.0);
uniform vec4 color_mid : source_color = vec4(1.0, 0.78, 0.38, 1.0);
uniform vec4 color_bottom : source_color = vec4(1.0, 0.36, 0.12, 1.0);
uniform vec2 text_size = vec2(600.0, 140.0);
uniform float shine_speed = 0.28;
uniform float shine_width = 0.07;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec4 c = COLOR;
	float lum = max(c.r, max(c.g, c.b));
	if (lum > 0.55) {
		float t = clamp(local_pos.y / text_size.y, 0.0, 1.0);
		vec3 grad = mix(color_top.rgb, color_mid.rgb, smoothstep(0.15, 0.55, t));
		grad = mix(grad, color_bottom.rgb, smoothstep(0.55, 0.95, t));
		float x = local_pos.x / text_size.x - t * 0.25;
		float phase = fract(TIME * shine_speed) * 2.4 - 0.6;
		float shine = 1.0 - smoothstep(0.0, shine_width, abs(x - phase));
		grad += vec3(1.0, 0.95, 0.85) * shine * 0.75;
		c.rgb = grad;
	}
	COLOR = c;
}
