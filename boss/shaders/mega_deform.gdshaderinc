// Shared megalodon deformation (skin, jaw, teeth, mouth interior):
//  * upper-head lift around the jaw hinge when the mouth gapes (head_lift, radians),
//  * travelling-wave swimming + lateral turn bend (heavy, slow body).
// Geometry is in normalised body space (length 1, snout at z = -0.5, u = z + 0.5).
uniform float swim_phase = 0.0;
uniform float swim_amp = 0.035;
uniform float turn_bend = 0.0;
uniform float wave_number = 5.2;
uniform float head_lift = 0.0;
// 0 for parts that hang on the lower jaw (they rotate with the jaw node instead).
uniform float lift_enable = 1.0;
uniform vec2 hinge_yz = vec2(-0.03, -0.32);
// u range over which the lift fades out (full lift in front, none behind).
uniform vec2 lift_range = vec2(0.14, 0.235);

float mega_body_offset(float u) {
	float env = smoothstep(0.24, 1.0, u);
	env = env * env * (0.5 + 0.5 * env);
	float wave = sin(u * wave_number - swim_phase) * swim_amp * env;
	float b = max(u - 0.38, 0.0);
	return wave + turn_bend * b * b * 0.6;
}

void mega_deform(inout vec3 v, inout vec3 n, inout vec3 t) {
	float u = v.z + 0.5;
	float w = (1.0 - smoothstep(lift_range.x, lift_range.y, u)) * lift_enable;
	float a = head_lift * w;
	float ca = cos(a);
	float sa = sin(a);
	vec2 d = v.yz - hinge_yz;
	// Rotation about the X axis through the hinge: the snout (-Z) rises for a > 0.
	v.yz = hinge_yz + vec2(d.x * ca - d.y * sa, d.x * sa + d.y * ca);
	n.yz = vec2(n.y * ca - n.z * sa, n.y * sa + n.z * ca);
	t.yz = vec2(t.y * ca - t.z * sa, t.y * sa + t.z * ca);
	float off = mega_body_offset(u);
	float slope = (mega_body_offset(u + 0.01) - off) / 0.01;
	v.x += off;
	n = normalize(vec3(n.x, n.y, n.z - slope * n.x));
	t = normalize(vec3(t.x + slope * t.z, t.y, t.z));
}
