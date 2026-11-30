// Fake volumetric light beam: additive open cone (apex at the lamp, UV.y = 0 → 1 along
// the beam). Soft edges from N·V, fades along its length and near the camera.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

instance uniform float intensity = 1.0;
instance uniform vec4 beam_color : source_color = vec4(1.0, 0.93, 0.78, 1.0);

varying float v_along;

void vertex() {
	v_along = UV.y;
}

void fragment() {
	float edge = abs(dot(normalize(NORMAL), normalize(VIEW)));
	edge = pow(edge, 2.6);
	float along = clamp(v_along, 0.0, 1.0);
	float fade = pow(1.0 - along, 1.6) * smoothstep(0.0, 0.05, along + 0.01);
	float dist = length(VERTEX);
	float near_f = smoothstep(0.4, 3.5, dist) * (1.0 - smoothstep(45.0, 95.0, dist));
	ALBEDO = beam_color.rgb;
	ALPHA = clamp(intensity * edge * fade * near_f * 0.17, 0.0, 1.0);
}
