// Full-screen HUD overlay: damage vignette, low-HP heartbeat pulse, FRENZY flames,
// and a dry/orange tint while stranded on the beach.
shader_type canvas_item;

uniform float damage = 0.0;
uniform float low_hp = 0.0;
uniform float heartbeat = 0.0;
uniform float frenzy = 0.0;
uniform float land = 0.0;
uniform float aspect = 1.7778;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += vnoise(p) * a;
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 c = UV - 0.5;
	c.x *= aspect;
	float r = length(c) / length(vec2(0.5 * aspect, 0.5));
	vec4 col = vec4(0.0);

	// Damage: red edges.
	float vig = smoothstep(0.45, 1.0, r);
	col = mix(col, vec4(0.7, 0.0, 0.02, 0.85), vig * clamp(damage, 0.0, 1.0));

	// Low HP: pulsing dark-red vignette synced with the heartbeat.
	float lv = smoothstep(0.35, 1.0, r) * low_hp * (0.45 + 0.55 * heartbeat);
	col = mix(col, vec4(0.35, 0.0, 0.0, 0.8), lv);

	// Stranded on land: warm dry tint at the edges.
	float dv = smoothstep(0.3, 1.0, r) * land;
	col = mix(col, vec4(0.85, 0.45, 0.1, 0.45), dv);

	// FRENZY: animated flames licking in from the edges + golden glow.
	if (frenzy > 0.001) {
		vec2 p = vec2(UV.x * aspect * 3.0, UV.y * 3.0);
		float n = fbm(p + vec2(0.0, TIME * 1.7)) * 0.6 + fbm(p * 2.1 - vec2(TIME * 0.6, TIME * 2.4)) * 0.4;
		float edge = smoothstep(0.55, 1.05, r + (n - 0.5) * 0.35);
		vec3 fire = mix(vec3(1.0, 0.28, 0.02), vec3(1.0, 0.86, 0.3), clamp(n * 1.4 - 0.2, 0.0, 1.0));
		vec4 f = vec4(fire, edge * 0.85);
		col = mix(col, f, f.a * frenzy);
		col.rgb += vec3(1.0, 0.7, 0.2) * 0.05 * frenzy;
		col.a = max(col.a, 0.06 * frenzy);
	}
	COLOR = col;
}
