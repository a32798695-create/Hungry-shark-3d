shader_type sky;

// Bright tropical sky: vertical gradient, sun disk + halo, static stylised clouds.

uniform vec3 top_color : source_color = vec3(0.16, 0.42, 0.86);
uniform vec3 horizon_color : source_color = vec3(0.64, 0.82, 0.95);
uniform vec3 ground_color : source_color = vec3(0.32, 0.55, 0.7);
uniform vec3 sun_tint : source_color = vec3(1.0, 0.93, 0.78);
uniform float sun_disk_size = 0.022;
uniform float cloud_amount : hint_range(0.0, 1.0) = 0.55;
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 col = mix(horizon_color, top_color, pow(clamp(h, 0.0, 1.0), 0.5));
	col = mix(col, ground_color, smoothstep(0.0, -0.12, h));

	float sdot = 0.0;
	if (LIGHT0_ENABLED) {
		sdot = dot(d, LIGHT0_DIRECTION);
		float disk = smoothstep(cos(sun_disk_size * 1.25), cos(sun_disk_size), sdot);
		float halo = pow(max(sdot, 0.0), 48.0) * 0.55 + pow(max(sdot, 0.0), 6.0) * 0.16;
		col += sun_tint * (disk * 22.0 + halo) * (AT_CUBEMAP_PASS ? 0.4 : 1.0);
	}

	if (h > 0.0) {
		vec2 uv = d.xz / (h + 0.09) * 0.22;
		float c1 = texture(cloud_noise, uv * 0.5 + vec2(0.13, 0.05)).r;
		float c2 = texture(cloud_noise, uv * 1.6 + vec2(0.5, 0.21)).r;
		float shape = c1 * 0.78 + c2 * 0.34;
		float cl = smoothstep(1.02 - cloud_amount * 0.6, 1.2 - cloud_amount * 0.5, shape);
		cl *= smoothstep(0.0, 0.18, h);
		float shade = smoothstep(0.35, 0.8, c2);
		vec3 ccol = mix(vec3(1.0, 1.0, 1.0), vec3(0.74, 0.8, 0.9), shade * 0.7);
		ccol += sun_tint * pow(max(sdot, 0.0), 5.0) * 0.35;
		col = mix(col, ccol, cl * 0.92);
	}
	COLOR = col;
}
