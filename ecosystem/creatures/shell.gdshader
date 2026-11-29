// Turtle carapace: Voronoi scutes with radiating growth streaks.
shader_type spatial;
render_mode diffuse_burley;

uniform vec4 shell_dark : source_color = vec4(0.22, 0.16, 0.08, 1.0);
uniform vec4 shell_light : source_color = vec4(0.62, 0.45, 0.2, 1.0);
uniform vec4 seam_color : source_color = vec4(0.9, 0.82, 0.55, 1.0);
uniform vec4 plastron_color : source_color = vec4(0.86, 0.8, 0.55, 1.0);
uniform float cell_scale = 4.2;

varying vec3 obj;

vec2 hash22(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

void vertex() {
	obj = VERTEX;
}

void fragment() {
	vec2 p = obj.xz * cell_scale;
	vec2 ip = floor(p);
	vec2 fp = fract(p);
	float f1 = 8.0;
	float f2 = 8.0;
	vec2 best_cell = vec2(0.0);
	vec2 best_off = vec2(0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = 0.5 + 0.35 * (hash22(ip + g) - 0.5);
			vec2 r = g + o - fp;
			float d = dot(r, r);
			if (d < f1) {
				f2 = f1;
				f1 = d;
				best_cell = ip + g;
				best_off = r;
			} else if (d < f2) {
				f2 = d;
			}
		}
	}
	float edge = sqrt(f2) - sqrt(f1);
	float seam = 1.0 - smoothstep(0.03, 0.09, edge);
	float h = hash22(best_cell).x;
	float ang = atan(best_off.y, best_off.x);
	float streak = 0.5 + 0.5 * sin(ang * 9.0 + h * 20.0);
	float radial = smoothstep(0.0, 0.6, sqrt(f1));
	vec3 c = mix(shell_light.rgb, shell_dark.rgb, clamp(radial * 0.8 + streak * 0.35 + h * 0.25, 0.0, 1.0));
	c = mix(c, seam_color.rgb * 0.7, seam * 0.8);
	// underside → plastron colour
	float under = smoothstep(0.0, -0.04, obj.y);
	ALBEDO = mix(c, plastron_color.rgb, under);
	ROUGHNESS = 0.45 - seam * 0.1;
	SPECULAR = 0.55;
	RIM = 0.15;
}
