// Shared helpers for the FX particle shaders (module 4).
uint fx_hash(uint x) {
	x = ((x >> uint(16)) ^ x) * uint(73244475);
	x = ((x >> uint(16)) ^ x) * uint(73244475);
	x = (x >> uint(16)) ^ x;
	return x;
}

float fx_rand(inout uint seed) {
	seed = fx_hash(seed + uint(1013904223));
	return float(seed % uint(65536)) / 65535.0;
}

vec3 fx_rand_dir(inout uint seed) {
	float z = fx_rand(seed) * 2.0 - 1.0;
	float a = fx_rand(seed) * 6.2831853;
	float r = sqrt(max(0.0, 1.0 - z * z));
	return vec3(r * cos(a), z, r * sin(a));
}

mat3 fx_axis_angle(vec3 axis, float angle) {
	vec3 a = normalize(axis);
	float c = cos(angle);
	float s = sin(angle);
	float t = 1.0 - c;
	return mat3(
		vec3(t * a.x * a.x + c, t * a.x * a.y + s * a.z, t * a.x * a.z - s * a.y),
		vec3(t * a.x * a.y - s * a.z, t * a.y * a.y + c, t * a.y * a.z + s * a.x),
		vec3(t * a.x * a.z + s * a.y, t * a.y * a.z - s * a.x, t * a.z * a.z + c));
}

mat4 fx_scaled_at(vec3 pos, float s) {
	return mat4(vec4(s, 0.0, 0.0, 0.0), vec4(0.0, s, 0.0, 0.0), vec4(0.0, 0.0, s, 0.0), vec4(pos, 1.0));
}
