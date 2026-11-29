// Human skin + clothing. One shared material for every person; colours and
// which body zones are covered by the top / bottom garment come from per-instance
// uniforms, so meshes can be shared between people.
// UV2.x = zone id (see human_builder.gd), UV.y = rest-pose height (for stripes).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

instance uniform vec4 skin_color : source_color = vec4(0.86, 0.66, 0.52, 1.0);
instance uniform vec4 top_color : source_color = vec4(0.9, 0.2, 0.2, 1.0);
instance uniform vec4 bottom_color : source_color = vec4(0.1, 0.3, 0.8, 1.0);
instance uniform vec4 hair_color : source_color = vec4(0.2, 0.12, 0.06, 1.0);
instance uniform vec4 hat_color : source_color = vec4(0.95, 0.9, 0.7, 1.0);
instance uniform vec4 accent_color : source_color = vec4(0.95, 0.78, 0.2, 1.0);
instance uniform vec4 shoe_color : source_color = vec4(0.08, 0.08, 0.1, 1.0);
instance uniform float top_mask = 0.0;
instance uniform float bottom_mask = 0.0;
// 0 plain, 1 horizontal stripes, 2 polka dots, 3 floral
instance uniform float top_pattern = 0.0;
instance uniform float bottom_pattern = 0.0;
instance uniform float flash = 0.0;

varying float v_zone;
varying vec2 v_uv;

float pattern_mask(float kind, vec2 uv) {
	if (kind < 0.5) {
		return 0.0;
	} else if (kind < 1.5) {
		return step(0.5, fract(uv.y * 22.0));
	} else if (kind < 2.5) {
		vec2 g = fract(vec2(uv.x * 10.0, uv.y * 16.0)) - 0.5;
		return 1.0 - smoothstep(0.16, 0.24, length(g));
	}
	vec2 g2 = vec2(uv.x * 7.0, uv.y * 11.0);
	vec2 f = fract(g2) - 0.5;
	float petals = abs(sin(atan(f.y, f.x) * 2.5));
	return 1.0 - smoothstep(0.18 * petals + 0.05, 0.22 * petals + 0.1, length(f));
}

void vertex() {
	v_zone = UV2.x;
	v_uv = UV;
}

void fragment() {
	int z = int(v_zone + 0.5);
	int bit = 1 << z;
	vec3 c = skin_color.rgb;
	float rough = 0.55;
	float metal = 0.0;
	float spec = 0.35;
	bool shoes = z == 14 && (int(bottom_mask) & bit) != 0;
	if (shoes) {
		c = shoe_color.rgb;
		rough = 0.4;
	} else if ((int(top_mask) & bit) != 0) {
		c = mix(top_color.rgb, vec3(0.97), pattern_mask(top_pattern, v_uv) * 0.85);
		rough = 0.8;
		spec = 0.2;
	} else if ((int(bottom_mask) & bit) != 0) {
		c = mix(bottom_color.rgb, vec3(0.96), pattern_mask(bottom_pattern, v_uv) * 0.8);
		rough = 0.75;
		spec = 0.2;
	}
	if (z == 1) {
		c = vec3(0.03, 0.025, 0.02);
		rough = 0.08;
		spec = 0.9;
	} else if (z == 2) {
		c = hair_color.rgb;
		rough = 0.5;
		spec = 0.5;
	} else if (z == 3) {
		c = hat_color.rgb;
		rough = 0.7;
	} else if (z == 4) {
		c = vec3(0.02, 0.02, 0.03);
		rough = 0.05;
		metal = 0.5;
		spec = 1.0;
	} else if (z == 15) {
		c = accent_color.rgb;
		metal = 0.8;
		rough = 0.3;
	} else if (z == 16) {
		c = vec3(0.05, 0.05, 0.06);
		metal = 0.7;
		rough = 0.35;
	} else if (z == 17) {
		c = skin_color.rgb * vec3(0.78, 0.5, 0.5);
	}
	c = mix(c, vec3(1.0, 0.15, 0.1), flash);
	ALBEDO = c;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	// a little subsurface-like warmth on skin
	if (z == 0 || z == 10 || z == 17) {
		RIM = 0.15;
		RIM_TINT = 0.8;
	}
}
