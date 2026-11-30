// Camera-facing particle quad with procedural shapes (no textures).
// shape: 0 soft disc, 1 noisy puff (smoke / mist / blood), 2 bubble ring,
//        3 droplet with highlight, 4 flare / star.
uniform int shape = 0;
uniform float softness = 1.5;
uniform float emission = 1.0;
uniform float depth_darken : hint_range(0.0, 1.0) = 0.6;
uniform vec4 tint : source_color = vec4(1.0);
// v1.1: particles fade out when close to the camera (relative to their size) so a
// splash right in front of the lens never covers the view.
uniform float near_fade = 1.6;
uniform float sparkle = 0.0;

varying float v_seed;
varying float v_age;
varying float v_light;
varying float v_near;

float fxb_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float fxb_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(fxb_hash(i), fxb_hash(i + vec2(1.0, 0.0)), u.x),
			mix(fxb_hash(i + vec2(0.0, 1.0)), fxb_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	mat4 mat_world = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	float ang = INSTANCE_CUSTOM.x;
	mat_world = mat_world * mat4(vec4(cos(ang), -sin(ang), 0.0, 0.0), vec4(sin(ang), cos(ang), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat_world;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	v_seed = fract(float(INSTANCE_ID) * 0.6180339);
	v_age = INSTANCE_CUSTOM.y;
	v_light = mix(1.0, 1.0 - depth_darken, clamp(-MODEL_MATRIX[3].y / 35.0, 0.0, 1.0));
	float size = length(MODEL_MATRIX[0].xyz);
	float cam_d = length((MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	v_near = smoothstep(near_fade * 0.35 + size * 0.5, near_fade + size * 1.6, cam_d);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = 0.0;
	vec3 col = COLOR.rgb * tint.rgb;
	if (shape == 1) {
		float n = fxb_noise(uv * 2.6 + vec2(v_seed * 17.0, v_age * 1.5)) * 0.6 + fxb_noise(uv * 5.3 - vec2(v_seed * 9.0, 0.0)) * 0.4;
		a = smoothstep(0.0, 0.55, (1.0 - r) * (0.55 + n * 0.9) - 0.08);
		col *= 0.8 + 0.35 * n;
	} else if (shape == 2) {
		float ring = smoothstep(0.68, 0.86, r) * (1.0 - smoothstep(0.9, 1.0, r));
		float hl = 1.0 - smoothstep(0.0, 0.28, length(uv - vec2(-0.35, 0.35)));
		a = max(ring * 0.9, hl) + 0.12 * (1.0 - smoothstep(0.85, 1.0, r));
		col = mix(col, vec3(1.0), hl);
	} else if (shape == 3) {
		// Translucent droplet: thin body, brighter refractive rim, twinkling highlight.
		float body = 1.0 - smoothstep(0.5, 1.0, r);
		float rim = smoothstep(0.45, 0.8, r) * (1.0 - smoothstep(0.8, 1.0, r));
		float hl = 1.0 - smoothstep(0.0, 0.3, length(uv - vec2(-0.25, 0.3)));
		float tw = 0.5 + 0.5 * sin(TIME * 23.0 + v_seed * 61.0 + v_age * 9.0);
		float spk = hl * (1.0 + sparkle * tw * tw * 2.5);
		a = body * 0.32 + rim * 0.38 + hl * 0.75;
		col = mix(col, vec3(1.0), clamp(hl * 0.8 + rim * 0.25, 0.0, 1.0)) * (1.0 + spk * sparkle * 0.9);
	} else if (shape == 4) {
		float core = pow(clamp(1.0 - r, 0.0, 1.0), 2.5);
		float streak = max(1.0 - smoothstep(0.0, 0.08, abs(uv.x)), 1.0 - smoothstep(0.0, 0.08, abs(uv.y)));
		streak *= 1.0 - smoothstep(0.3, 1.0, r);
		a = max(core, streak * 0.8);
	} else {
		a = pow(clamp(1.0 - r, 0.0, 1.0), softness);
	}
	ALBEDO = col * v_light * emission;
	float frag_near = smoothstep(0.12, near_fade * 0.45, length(VERTEX));
	ALPHA = clamp(a * COLOR.a * tint.a * v_near * frag_near, 0.0, 1.0);
}
