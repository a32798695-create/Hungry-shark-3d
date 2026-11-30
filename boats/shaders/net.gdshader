// v1.1 fishing net: diamond mesh cut out procedurally (alpha scissor via discard),
// swaying with the swell (more at the cod end), shivering where fish struggle, and
// up to four ragged tear holes (u, v, radius) opened by shark bites.
// UV.x = around the sack (0..1), UV.y = along it (0 mouth .. 1 cod end).
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

#include "res://core/shaders/waves.gdshaderinc"

uniform vec4 rope_color : source_color = vec4(0.16, 0.42, 0.36, 1.0);
uniform vec4 knot_color : source_color = vec4(0.08, 0.2, 0.18, 1.0);
uniform vec2 mesh_count = vec2(26.0, 16.0);
uniform float line_width = 0.09;
uniform float sway = 0.25;
uniform float struggle = 1.0;
uniform float phase = 0.0;
uniform vec4 tear0 = vec4(0.0, 0.0, -1.0, 0.0);
uniform vec4 tear1 = vec4(0.0, 0.0, -1.0, 0.0);
uniform vec4 tear2 = vec4(0.0, 0.0, -1.0, 0.0);
uniform vec4 tear3 = vec4(0.0, 0.0, -1.0, 0.0);

varying vec2 v_uv;

float nt_hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}

// Shared with netfish.gdshader: world-space sway of a point at sack parameter v.
vec3 net_sway_offset(float v, float t) {
	vec3 o = vec3(sin(t * 1.1 + v * 2.5 + phase), 0.0, sin(t * 0.8 + v * 3.1 + 1.3 + phase)) * sway * v * v;
	o.y = sin(t * 1.4 + v * 2.0 + phase) * 0.08 * v;
	return o;
}

void vertex() {
	v_uv = UV;
	float t = wave_time;
	vec3 off = net_sway_offset(UV.y, t);
	float bulge = smoothstep(0.4, 0.8, UV.y) * (1.0 - smoothstep(0.92, 1.0, UV.y));
	off += vec3(sin(t * 7.0 + VERTEX.y * 5.0 + UV.x * 30.0), sin(t * 9.0 + VERTEX.x * 6.0), cos(t * 8.0 + VERTEX.z * 5.0 + UV.x * 22.0)) * 0.035 * struggle * bulge;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off;
}

float tear_mask(vec4 tr, vec2 uv) {
	if (tr.z <= 0.0) {
		return 1.0;
	}
	float du = abs(fract(uv.x - tr.x + 0.5) - 0.5) * 1.6;
	float dv = uv.y - tr.y;
	float rag = tr.z * (0.7 + 0.6 * nt_hash(floor(uv * mesh_count * 2.0)));
	return step(rag, length(vec2(du, dv)));
}

void fragment() {
	vec2 d = vec2(v_uv.x * mesh_count.x + v_uv.y * mesh_count.y, v_uv.x * mesh_count.x - v_uv.y * mesh_count.y);
	vec2 q = fract(d);
	vec2 e = min(q, 1.0 - q);
	float m = min(e.x, e.y);
	if (m > line_width) {
		discard;
	}
	float keep = tear_mask(tear0, v_uv) * tear_mask(tear1, v_uv) * tear_mask(tear2, v_uv) * tear_mask(tear3, v_uv);
	if (keep < 0.5) {
		discard;
	}
	float knot = 1.0 - smoothstep(0.0, line_width * 1.2, max(e.x, e.y));
	ALBEDO = mix(rope_color.rgb, knot_color.rgb, knot * 0.8);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
