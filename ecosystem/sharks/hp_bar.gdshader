// Billboarded health bar drawn on top of everything.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float fill : hint_range(0.0, 1.0) = 1.0;
uniform float alpha : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fill_color : source_color = vec4(0.2, 0.9, 0.3, 1.0);
uniform vec4 back_color : source_color = vec4(0.05, 0.05, 0.08, 0.65);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 uv = UV;
	float bx = 0.012;
	float by = 0.12;
	bool border = uv.x < bx || uv.x > 1.0 - bx || uv.y < by || uv.y > 1.0 - by;
	float inner_x = (uv.x - bx) / (1.0 - 2.0 * bx);
	vec3 col = back_color.rgb;
	float a = back_color.a;
	if (inner_x <= fill) {
		col = fill_color.rgb * mix(1.25, 0.7, uv.y);
		a = 1.0;
	}
	if (border) {
		col = vec3(0.01);
		a = 1.0;
	}
	ALBEDO = col;
	ALPHA = a * alpha;
}
