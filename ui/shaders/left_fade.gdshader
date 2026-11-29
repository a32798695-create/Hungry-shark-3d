// Soft dark gradient behind the left-aligned menu for readability.
shader_type canvas_item;

uniform vec4 color : source_color = vec4(0.0, 0.04, 0.09, 0.82);
uniform float power = 1.5;

void fragment() {
	float a = pow(clamp(1.0 - UV.x, 0.0, 1.0), power);
	a *= 0.85 + 0.15 * (1.0 - UV.y);
	COLOR = vec4(color.rgb, color.a * a);
}
