// Full-screen distortion ripple for an ultrasonic (sonic pulse) hit: a travelling ring
// that refracts the 3D view, slight chromatic split and a cold tint. The HUD only shows
// the rect while the effect runs (~1 s), so the screen copy costs nothing otherwise.
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 center = vec2(0.5, 0.5);
uniform float progress = 0.0;
uniform float strength = 1.0;
uniform float aspect = 1.7778;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - center;
	d.x *= aspect;
	float r = length(d);
	float fade = 1.0 - progress;
	float front = progress * 1.7;
	float ring = exp(-pow((r - front) * 7.0, 2.0));
	float waves = sin((r - front) * 70.0) * ring;
	vec2 dir = r > 0.0001 ? d / r : vec2(0.0);
	dir.x /= aspect;
	float s = strength * fade;
	vec2 off = dir * waves * 0.02 * s;
	off += vec2(sin(uv.y * 38.0 + TIME * 24.0), cos(uv.x * 31.0 + TIME * 19.0)) * 0.0035 * s;
	vec3 c;
	c.r = texture(screen_tex, uv + off * 1.3).r;
	c.g = texture(screen_tex, uv + off).g;
	c.b = texture(screen_tex, uv + off * 0.7).b;
	c = mix(c, c * vec3(0.8, 0.95, 1.15), 0.5 * s);
	c += vec3(0.35, 0.7, 1.0) * ring * 0.22 * s;
	COLOR = vec4(c, 1.0);
}
