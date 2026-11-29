// PBR textured fish (used for the CC0 barramundi model) with the same swim
// wiggle as fish.gdshader. Head at -Z, tail at +Z.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform bool use_normal = true;
uniform bool use_orm = true;
uniform float body_length = 1.0;
uniform float wiggle_amp = 0.07;
uniform float wiggle_freq = 4.5;
uniform float wiggle_speed = 5.5;
uniform vec4 tint : source_color = vec4(1.0);

void vertex() {
	float phase = INSTANCE_CUSTOM.x * 6.2831853;
	float speed = INSTANCE_CUSTOM.y;
	float t = clamp(VERTEX.z / body_length + 0.5, 0.0, 1.0);
	float amp = wiggle_amp * body_length * (0.1 + 0.9 * t * t) * (0.45 + speed);
	VERTEX.x += sin(TIME * wiggle_speed * (0.55 + speed * 0.9) + phase - t * wiggle_freq) * amp;
}

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	ALBEDO = a.rgb * tint.rgb;
	if (use_orm) {
		vec3 orm = texture(orm_tex, UV).rgb;
		ROUGHNESS = orm.g;
		METALLIC = orm.b;
	} else {
		ROUGHNESS = 0.5;
		METALLIC = 0.1;
	}
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
	RIM = 0.2;
}
