shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Underwater light shafts. Each shaft is a strip (VERTEX.x = -1..1 across, VERTEX.y = 0..1 along),
// UV2 = anchor xz inside a tile that wraps around the camera, COLOR = (width, phase, length, -).

uniform float tile = 70.0;
uniform float intensity = 0.3;
uniform vec3 ray_color : source_color = vec3(0.62, 0.95, 1.0);
uniform vec3 light_dir = vec3(0.2, -1.0, -0.35);
uniform float shaft_length = 36.0;

varying float v_alpha;
varying float v_across;

void vertex() {
	vec2 cam = CAMERA_POSITION_WORLD.xz;
	vec2 rel = mod(UV2 - cam + tile * 0.5, vec2(tile)) - tile * 0.5;
	vec3 top = vec3(cam.x + rel.x, -0.2, cam.y + rel.y);
	vec3 dir = normalize(light_dir);
	float along = VERTEX.y;
	float across = VERTEX.x;
	vec3 line_p = top + dir * (along * shaft_length * COLOR.b);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - line_p);
	vec3 side = normalize(cross(dir, to_cam));
	float w = COLOR.r * mix(0.55, 1.6, along);
	vec3 world_p = line_p + side * across * w;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world_p, 1.0)).xyz;
	float fade_len = smoothstep(0.0, 0.12, along) * (1.0 - smoothstep(0.35, 1.0, along));
	float tile_fade = 1.0 - smoothstep(tile * 0.26, tile * 0.46, length(rel));
	float cam_fade = smoothstep(1.5, 7.0, length(CAMERA_POSITION_WORLD - line_p));
	float flick = 0.55 + 0.45 * sin(TIME * 0.6 + COLOR.g * 6.2831) * sin(TIME * 0.37 + COLOR.g * 11.0);
	v_alpha = fade_len * tile_fade * cam_fade * flick;
	v_across = across;
}

void fragment() {
	float e = 1.0 - abs(v_across);
	e = e * e * (3.0 - 2.0 * e);
	ALBEDO = ray_color;
	ALPHA = clamp(v_alpha * e * intensity, 0.0, 1.0);
}
