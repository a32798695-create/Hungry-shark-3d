shader_type spatial;
render_mode blend_mix, cull_back, specular_schlick_ggx;

// Glowing cave crystals (MultiMesh). INSTANCE_CUSTOM: rgb = glow colour, a = phase.
// COLOR.rgb = per-prism brightness, UV2.x = 0 at the base … 1 at the tip.

uniform float energy = 3.2;

varying vec4 v_custom;
varying float v_h;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	v_h = UV2.x;
}

void fragment() {
	vec3 c = v_custom.rgb;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	float pulse = 0.68 + 0.32 * sin(TIME * 1.15 + v_custom.a * 6.2831853 + v_h * 2.0);
	ALBEDO = c * 0.16 * COLOR.rgb;
	ROUGHNESS = 0.1;
	SPECULAR = 0.9;
	RIM = 0.35;
	EMISSION = c * energy * pulse * COLOR.rgb * (0.22 + 0.95 * v_h * v_h + fres * 0.8);
}
