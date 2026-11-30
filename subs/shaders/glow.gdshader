// Additive camera-facing halo (lamp lenses, alarm beacons, diver torches).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

instance uniform float intensity = 1.0;
instance uniform vec4 glow_color : source_color = vec4(1.0, 0.9, 0.7, 1.0);

void vertex() {
	mat4 bb = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float g = pow(clamp(1.0 - d, 0.0, 1.0), 2.4);
	float core = pow(clamp(1.0 - d * 2.2, 0.0, 1.0), 2.0);
	ALBEDO = mix(glow_color.rgb, vec3(1.0), core * 0.6);
	ALPHA = clamp((g * 0.75 + core) * intensity, 0.0, 1.0);
}
