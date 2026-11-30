// v1.1 ultrasonic repeller pulse: an expanding translucent shell with moving
// pressure bands. Additive, fades with progress and near the camera.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

instance uniform float progress = 0.0;
uniform vec4 color : source_color = vec4(0.45, 0.85, 1.0, 1.0);

void fragment() {
	vec3 n = normalize(NORMAL);
	float fres = 1.0 - abs(dot(n, normalize(VIEW)));
	fres = pow(fres, 2.2);
	float bands = 0.55 + 0.45 * sin(UV.y * 70.0 + UV.x * 6.2831853 * 3.0 - progress * 40.0);
	float fade = (1.0 - progress) * (1.0 - progress) * smoothstep(0.0, 0.06, progress);
	float near_fade = smoothstep(0.6, 4.0, length(VERTEX));
	ALBEDO = color.rgb * 1.6;
	ALPHA = clamp((fres * 0.85 + 0.06) * bands * fade * near_fade, 0.0, 1.0);
}
