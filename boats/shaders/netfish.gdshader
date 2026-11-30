// v1.1 fish trapped in a net (one MultiMesh per net). Netted fish thrash in place
// and ride the net's sway (same formula as net.gdshader); an escaped fish
// (INSTANCE_CUSTOM.y = wave_time of escape) darts forward and fades out.
// INSTANCE_CUSTOM: x = sack parameter v, y = escape time (0 = netted), z = unused, w = phase.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://core/shaders/waves.gdshaderinc"

uniform vec3 back_color : source_color = vec3(0.18, 0.3, 0.38);
uniform vec3 belly_color : source_color = vec3(0.86, 0.88, 0.9);
uniform float sway = 0.25;
uniform float phase = 0.0;

varying float v_y;

vec3 net_sway_offset(float v, float t) {
	vec3 o = vec3(sin(t * 1.1 + v * 2.5 + phase), 0.0, sin(t * 0.8 + v * 3.1 + 1.3 + phase)) * sway * v * v;
	o.y = sin(t * 1.4 + v * 2.0 + phase) * 0.08 * v;
	return o;
}

void vertex() {
	float t = wave_time;
	float esc = INSTANCE_CUSTOM.y;
	float ph = INSTANCE_CUSTOM.w * 6.2831853;
	v_y = VERTEX.y;
	float tail = clamp(VERTEX.z * 2.0 + 0.35, 0.0, 1.6);
	float flap = esc > 0.0 ? 13.0 : 17.0 + 6.0 * sin(t * 0.7 + ph);
	VERTEX.x += sin(t * flap + ph + VERTEX.z * 5.0) * 0.14 * tail;
	if (esc > 0.0) {
		float dt = max(t - esc, 0.0);
		float fade = 1.0 - smoothstep(2.0, 3.2, dt);
		VERTEX = VERTEX * fade + vec3(0.0, 0.0, -(dt * 11.0 + dt * dt * 2.0));
	} else {
		VERTEX += vec3(sin(t * 11.0 + ph), sin(t * 13.0 + ph * 1.7), sin(t * 9.0 + ph * 2.3)) * 0.09;
		VERTEX += inverse(mat3(MODEL_MATRIX)) * net_sway_offset(INSTANCE_CUSTOM.x, t);
	}
}

void fragment() {
	float b = smoothstep(-0.05, 0.08, v_y);
	ALBEDO = mix(belly_color, back_color, b);
	METALLIC = 0.55;
	ROUGHNESS = 0.3;
	SPECULAR = 0.7;
}
