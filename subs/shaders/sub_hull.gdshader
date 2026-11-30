// Submarine hull / fittings / interior. One shared material for every submarine part;
// per-sub state comes from instance uniforms (power, alarm flash, lamp, dents).
// UV2.x = part id (see sub_builder.gd). Hull livery (part 0) is computed from the
// model-space position so the hull mesh needs no texture.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

instance uniform float power = 1.0;     // 0 = electrics dead (no emission)
instance uniform float alarm = 0.0;     // current alarm flash brightness 0..1
instance uniform float lamp = 1.0;      // searchlight lens brightness
instance uniform float wear = 0.0;      // overall damage 0..1 (soot / scratches)
// Dents: xyz = model-space centre, w = radius (0 = unused).
instance uniform vec4 dent_0 = vec4(0.0);
instance uniform vec4 dent_1 = vec4(0.0);
instance uniform vec4 dent_2 = vec4(0.0);
instance uniform vec4 dent_3 = vec4(0.0);
instance uniform vec4 dent_4 = vec4(0.0);
instance uniform vec4 dent_5 = vec4(0.0);

uniform vec3 hull_top : source_color = vec3(0.19, 0.24, 0.29);
uniform vec3 hull_bottom : source_color = vec3(0.11, 0.13, 0.16);
uniform vec3 hazard : source_color = vec3(0.95, 0.45, 0.07);
uniform vec3 marking : source_color = vec3(0.86, 0.88, 0.86);
uniform float hull_radius = 1.35;

varying vec3 v_local;
varying float v_part;
varying float v_dent;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float dent_k(vec4 d, vec3 p) {
	if (d.w <= 0.0) {
		return 0.0;
	}
	float x = length(p - d.xyz) / d.w;
	return 1.0 - smoothstep(0.0, 1.0, x);
}

void apply_dent(vec4 d, inout vec3 vtx, inout vec3 nrm, inout float kmax) {
	float k = dent_k(d, vtx);
	if (k <= 0.0) {
		return;
	}
	vec3 g = vtx - d.xyz;
	vec3 gt = g - dot(g, nrm) * nrm;
	float slope = 4.0 * k * (1.0 - k) * 0.9;
	vtx -= nrm * k * d.w * 0.16;
	nrm = normalize(nrm - normalize(gt + vec3(1e-4)) * slope);
	kmax = max(kmax, k);
}

void vertex() {
	v_part = UV2.x;
	v_local = VERTEX;
	float k = 0.0;
	vec3 vtx = VERTEX;
	vec3 nrm = NORMAL;
	apply_dent(dent_0, vtx, nrm, k);
	apply_dent(dent_1, vtx, nrm, k);
	apply_dent(dent_2, vtx, nrm, k);
	apply_dent(dent_3, vtx, nrm, k);
	apply_dent(dent_4, vtx, nrm, k);
	apply_dent(dent_5, vtx, nrm, k);
	VERTEX = vtx;
	NORMAL = nrm;
	v_dent = k;
}

vec3 livery(vec3 p, out float rough, out float metal) {
	float ny = p.y / hull_radius;
	vec3 c = mix(hull_bottom, hull_top, smoothstep(-0.55, -0.25, ny));
	// Hazard rings near bow and stern.
	float z = p.z;
	float ring = step(-4.55, z) * step(z, -4.15) + step(3.55, z) * step(z, 3.8);
	c = mix(c, hazard, ring);
	// White chevron / stripe on the bow flanks.
	float stripe = step(abs(ny - 0.05 + (z + 3.2) * 0.18), 0.07) * step(-3.9, z) * step(z, -2.3);
	c = mix(c, marking, stripe * step(0.5, abs(p.x)));
	// Panel seams (rings every 1.3 m + longitudinal seams) and rivet dots.
	float seam_z = 1.0 - smoothstep(0.0, 0.025, abs(fract(z / 1.3) - 0.5) * 1.3 - 0.62);
	float ang = atan(p.y, p.x) * 6.0 / 6.2831853;
	float seam_a = 1.0 - smoothstep(0.0, 0.012, abs(fract(ang) - 0.5) - 0.485);
	float seams = clamp(seam_z + seam_a, 0.0, 1.0);
	c *= 1.0 - seams * 0.35;
	// Slight fouling towards the keel.
	float foul = smoothstep(-0.3, -0.95, ny) * (0.5 + 0.5 * hash3(floor(p * 3.0)));
	c = mix(c, vec3(0.12, 0.16, 0.1), foul * 0.35);
	rough = 0.55 + seams * 0.2;
	metal = 0.35;
	return c;
}

void fragment() {
	int part = int(v_part + 0.5);
	vec3 col = COLOR.rgb;
	float rough = 0.5;
	float metal = 0.2;
	float spec = 0.5;
	vec3 em = vec3(0.0);
	float t = TIME;
	float pw = clamp(power, 0.0, 1.0);
	if (part == 0) {
		col = livery(v_local, rough, metal);
	} else if (part == 1) { // dark metal fittings
		rough = 0.35;
		metal = 0.65;
	} else if (part == 2) { // painted parts
		rough = 0.5;
		metal = 0.15;
	} else if (part == 3) { // portholes (warm interior glow)
		col = vec3(0.08, 0.07, 0.05);
		rough = 0.08;
		spec = 0.9;
		em = vec3(1.0, 0.72, 0.38) * 2.4 * pw;
	} else if (part == 4) { // port nav light (blinking red)
		em = vec3(1.0, 0.06, 0.03) * 5.0 * pw * step(0.45, fract(t * 0.8));
	} else if (part == 5) { // starboard nav light (green)
		em = vec3(0.1, 1.0, 0.25) * 3.5 * pw;
	} else if (part == 6) { // white strobe
		em = vec3(1.0) * 9.0 * pw * step(0.93, fract(t * 0.65 + 0.3));
	} else if (part == 7) { // red alarm beacons
		col = vec3(0.35, 0.03, 0.02);
		rough = 0.15;
		em = vec3(1.0, 0.05, 0.02) * (0.25 + 7.0 * alarm) * pw;
	} else if (part == 8) { // console screens
		float scan = 0.82 + 0.18 * sin(v_local.y * 140.0 + t * 5.0);
		vec3 sc = mix(vec3(0.2, 0.85, 1.0), vec3(1.0, 0.15, 0.1), clamp(alarm * 1.5, 0.0, 1.0));
		col = vec3(0.02);
		em = sc * 1.8 * scan * pw;
	} else if (part == 9) { // interior (fake cabin lighting)
		rough = 0.7;
		metal = 0.0;
		vec3 cabin = mix(vec3(1.0, 0.92, 0.8), vec3(1.0, 0.3, 0.25), clamp(alarm, 0.0, 1.0));
		em = col * cabin * 0.75 * pw;
	} else if (part == 10) { // bronze propeller
		rough = 0.28;
		metal = 0.9;
	} else if (part == 11) { // searchlight lens
		col = vec3(0.9);
		rough = 0.05;
		em = vec3(1.0, 0.95, 0.82) * 7.0 * clamp(lamp, 0.0, 1.0) * pw;
	}
	// Dents: dark scorched bowls with bright scratched metal at the rim.
	float dk = v_dent;
	if (dk > 0.0) {
		float scratch = step(0.82, hash3(floor(v_local * 26.0))) * smoothstep(0.1, 0.5, dk);
		col = mix(col, vec3(0.035, 0.03, 0.028), smoothstep(0.15, 0.75, dk));
		col = mix(col, vec3(0.55, 0.56, 0.58), scratch * 0.6);
		rough = mix(rough, 0.85, dk);
		em *= 1.0 - smoothstep(0.3, 0.8, dk);
	}
	// General wear (soot streaks) once heavily damaged.
	if (wear > 0.0 && part <= 2) {
		float n = hash3(floor(v_local * vec3(2.0, 6.0, 1.5)));
		col *= 1.0 - wear * 0.45 * n;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	EMISSION = em;
}
