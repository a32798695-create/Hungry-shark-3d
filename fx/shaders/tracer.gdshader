// Bullet tracer: a camera-facing ribbon from the node origin along its scaled
// basis Z (length = |basis.z|). A bright segment [head - seg, head] travels
// along it (head in 0..1+seg, driven per instance by the FX autoload).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, world_vertex_coords;

instance uniform float head = 0.0;
instance uniform float seg = 0.25;
instance uniform float intensity = 1.0;
uniform vec4 color : source_color = vec4(1.0, 0.82, 0.45, 1.0);
uniform float width = 0.07;

void vertex() {
	vec3 axis = MODEL_MATRIX[2].xyz;
	vec3 base = MODEL_MATRIX[3].xyz + axis * UV.y;
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - base);
	vec3 dir = normalize(axis);
	vec3 side = cross(dir, to_cam);
	float sl = length(side);
	side = sl > 0.0001 ? side / sl : vec3(1.0, 0.0, 0.0);
	VERTEX = base + side * (UV.x - 0.5) * width;
}

void fragment() {
	float t = UV.y;
	float tail = head - seg;
	float m = smoothstep(tail, head, t) * (1.0 - step(head, t));
	float across = 1.0 - abs(UV.x - 0.5) * 2.0;
	ALBEDO = color.rgb * (1.2 + 2.5 * across * across);
	ALPHA = clamp(m * across * intensity, 0.0, 1.0);
}
