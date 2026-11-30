// Megalodon teeth: wet ivory blades, yellowed roots with a gum line, a few stained teeth.
// UV = (tooth id 0..1, height 0 base … 1 tip). Shares the head-lift deformation.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://boss/shaders/mega_deform.gdshaderinc"

uniform vec4 ivory : source_color = vec4(0.93, 0.9, 0.8, 1.0);
uniform vec4 root_color : source_color = vec4(0.52, 0.4, 0.28, 1.0);
uniform vec4 gum_color : source_color = vec4(0.45, 0.08, 0.1, 1.0);

void vertex() {
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	vec3 t = TANGENT;
	mega_deform(v, n, t);
	VERTEX = v;
	NORMAL = n;
	TANGENT = t;
}

void fragment() {
	float id = UV.x;
	float h = UV.y;
	vec3 col = mix(root_color.rgb, ivory.rgb, smoothstep(0.0, 0.38, h));
	col = mix(col, vec3(0.98, 0.97, 0.94), smoothstep(0.72, 1.0, h));
	float stain = step(0.8, fract(sin(id * 91.7) * 43758.5453));
	col = mix(col, col * vec3(0.72, 0.62, 0.48), stain * 0.75);
	col = mix(col, gum_color.rgb, 1.0 - smoothstep(0.0, 0.09, h));
	ALBEDO = col;
	ROUGHNESS = mix(0.32, 0.16, h);
	SPECULAR = 0.7;
	RIM = 0.15;
}
