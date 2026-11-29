// Crab: vertex-coloured shell, legs scuttle in the vertex shader.
// UV2.x: 0 body, 1 legs (UV2.y = leg phase), 2 claws.
shader_type spatial;
render_mode diffuse_burley;

uniform float scuttle = 0.0;
uniform float time_offset = 0.0;

void vertex() {
	if (UV2.x > 0.5 && UV2.x < 1.5) {
		float reach = clamp(abs(VERTEX.x) - 0.08, 0.0, 1.0);
		float w = sin(TIME * 16.0 * scuttle + time_offset + UV2.y * 6.2831);
		VERTEX.z += w * 0.05 * reach * scuttle;
		VERTEX.y += max(w, 0.0) * 0.03 * reach * scuttle;
	} else if (UV2.x > 1.5) {
		VERTEX.y += sin(TIME * 2.0 + time_offset) * 0.01 * abs(VERTEX.x);
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.4;
	SPECULAR = 0.6;
}
