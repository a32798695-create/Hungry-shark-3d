// Camera-facing particle quad for the subs module: style 0 = air bubble, 1 = murky
// underwater smoke, 2 = additive-looking spark (bright). COLOR comes from the
// ParticleProcessMaterial ramp (alpha = life fade). Hidden above the water surface.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform int style = 0;
uniform vec4 tint : source_color = vec4(0.8, 0.95, 1.0, 1.0);

varying float v_world_y;

void vertex() {
	v_world_y = MODEL_MATRIX[3].y;
	mat4 bb = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 p = UV - vec2(0.5);
	float d = length(p) * 2.0;
	float a = 0.0;
	vec3 c = tint.rgb * COLOR.rgb;
	if (style == 0) {
		float rim = smoothstep(0.62, 0.9, d) * (1.0 - smoothstep(0.9, 1.0, d));
		float hl = 1.0 - smoothstep(0.0, 0.22, length(p - vec2(-0.16, -0.16)));
		a = rim * 0.85 + hl * 0.9 + (1.0 - d) * 0.08;
		c = mix(c, vec3(1.0), hl);
	} else if (style == 1) {
		a = pow(clamp(1.0 - d, 0.0, 1.0), 1.6) * 0.75;
	} else {
		a = pow(clamp(1.0 - d, 0.0, 1.0), 2.0);
		c = mix(c, vec3(1.0, 1.0, 0.85), pow(clamp(1.0 - d * 1.8, 0.0, 1.0), 2.0));
	}
	a *= COLOR.a * step(v_world_y, -0.12) * step(d, 1.0);
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 1.0);
}
