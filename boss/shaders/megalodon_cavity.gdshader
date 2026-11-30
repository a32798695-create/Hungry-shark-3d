// Megalodon mouth interior / throat: wet dark-red tissue fading to black deep inside.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://boss/shaders/mega_deform.gdshaderinc"

uniform vec4 flesh : source_color = vec4(0.4, 0.06, 0.08, 1.0);
uniform vec4 throat : source_color = vec4(0.04, 0.0, 0.01, 1.0);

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
	float u = UV.x;
	float deep = smoothstep(0.07, 0.2, u);
	vec3 col = mix(flesh.rgb, throat.rgb, deep);
	col *= 0.45 + 0.55 * clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = col;
	ROUGHNESS = 0.3;
	SPECULAR = 0.6;
}
