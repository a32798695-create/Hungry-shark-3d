// Transparent acrylic dome: faint blue tint, strong fresnel and a fake environment
// reflection (bright "surface" above, dark water below) so it reads as glass underwater.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform vec3 tint : source_color = vec3(0.55, 0.75, 0.85);
uniform float base_alpha = 0.1;

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 3.0);
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	vec3 env = mix(vec3(0.02, 0.08, 0.12), vec3(0.45, 0.75, 0.9), smoothstep(-0.2, 0.9, r.y));
	ALBEDO = tint * 0.25;
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.9;
	EMISSION = env * (0.12 + 0.7 * fres);
	ALPHA = clamp(base_alpha + 0.65 * fres, 0.0, 0.85);
}
