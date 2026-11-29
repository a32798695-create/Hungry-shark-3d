// Simple stand-in ocean for module-4 test scenes (the real water belongs to module 1).
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://core/shaders/waves.gdshaderinc"

uniform vec3 deep : source_color = vec3(0.02, 0.2, 0.35);
uniform vec3 shallow : source_color = vec3(0.06, 0.48, 0.58);

varying vec3 v_world;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += wi_wave_height(w.xz);
	v_world = w;
	NORMAL = (inverse(MODEL_MATRIX) * vec4(wi_wave_normal(w.xz), 0.0)).xyz;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mix(shallow, deep, 0.6) * (1.0 - fres * 0.5);
	ROUGHNESS = 0.08;
	SPECULAR = 0.6;
	ALPHA = mix(0.82, 0.97, fres);
}
