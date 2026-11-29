shader_type canvas_item;

// Full-screen underwater look: gentle wobble, slight chromatic split, edge blur, tint, vignette.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform vec3 tint : source_color = vec3(0.35, 0.85, 0.9);
uniform float depth_factor : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME;
	vec2 wob = vec2(sin(uv.y * 19.0 + t * 1.9) + 0.5 * sin(uv.y * 7.0 - t * 1.1),
		cos(uv.x * 15.0 + t * 1.6) + 0.5 * cos(uv.x * 5.0 + t * 0.7)) * 0.0018 * strength;
	vec2 c = uv - 0.5;
	float r = length(c * vec2(1.2, 1.0));
	vec2 suv = clamp(uv + wob, vec2(0.002), vec2(0.998));
	vec3 col;
	col.r = textureLod(screen_tex, clamp(suv + c * 0.004 * strength, vec2(0.002), vec2(0.998)), 0.0).r;
	col.g = textureLod(screen_tex, suv, 0.0).g;
	col.b = textureLod(screen_tex, clamp(suv - c * 0.004 * strength, vec2(0.002), vec2(0.998)), 0.0).b;
	vec3 blur = textureLod(screen_tex, suv, 2.5).rgb;
	col = mix(col, blur, smoothstep(0.32, 0.78, r) * 0.65 * strength);
	col = mix(col, col * tint * 1.35, 0.16 * strength);
	col *= 1.0 - smoothstep(0.28, 0.92, r) * (0.32 + 0.4 * depth_factor) * strength;
	COLOR = vec4(col, 1.0);
}
