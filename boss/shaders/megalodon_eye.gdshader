// Megalodon eye: glossy black globe with a glowing ember iris and a vertical slit pupil.
// Object space: the eye looks along +X (the visual rotates each eye outwards).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 iris_color : source_color = vec4(1.0, 0.36, 0.06, 1.0);
uniform vec4 core_color : source_color = vec4(1.0, 0.86, 0.4, 1.0);
uniform float glow = 1.0;
uniform float energy = 4.0;

varying vec3 obj;

void vertex() {
	obj = normalize(VERTEX);
}

void fragment() {
	vec3 o = normalize(obj);
	float front = smoothstep(0.25, 0.45, o.x);
	vec2 q = o.yz;
	float r = length(q);
	float ang = atan(q.x, q.y);
	float fibers = 0.65 + 0.35 * sin(ang * 34.0 + r * 30.0);
	float pupil_w = 0.075 * (1.0 - smoothstep(0.0, 0.75, abs(q.x) / 0.8)) + 0.012;
	float pupil = (1.0 - smoothstep(pupil_w * 0.7, pupil_w, abs(q.y))) * front;
	float rim = smoothstep(0.55, 0.85, r);
	float iris = front * (1.0 - pupil) * (1.0 - rim * 0.7);
	vec3 e = mix(iris_color.rgb, core_color.rgb, (1.0 - smoothstep(0.05, 0.3, r)) * 0.8) * fibers;
	ALBEDO = vec3(0.01, 0.008, 0.008) + e * iris * 0.15;
	ROUGHNESS = 0.04;
	SPECULAR = 0.9;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.02;
	EMISSION = e * iris * energy * glow;
}
