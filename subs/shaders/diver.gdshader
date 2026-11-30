// Scuba diver: one shared material; per-diver colours via instance uniforms.
// UV2.x = material id (see diver_builder.gd), UV2.y = 1 → procedural side stripes
// (UV.x = angle around the limb / torso). COLOR.a < 0.5 → painted in stripe_color.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

instance uniform vec4 stripe_color : source_color = vec4(0.1, 0.75, 0.95, 1.0);
instance uniform vec4 fin_color : source_color = vec4(1.0, 0.85, 0.1, 1.0);
instance uniform vec4 tank_color : source_color = vec4(0.85, 0.86, 0.88, 1.0);
instance uniform float lamp = 1.0;
instance uniform float flash = 0.0;

varying float v_mat;
varying float v_side;
varying vec2 v_uv;

void vertex() {
	v_mat = UV2.x;
	v_side = UV2.y;
	v_uv = UV;
}

void fragment() {
	int m = int(v_mat + 0.5);
	vec3 c = COLOR.rgb;
	float rough = 0.7;
	float metal = 0.0;
	float spec = 0.3;
	vec3 em = vec3(0.0);
	if (m == 2) { // tank
		c = tank_color.rgb * COLOR.rgb;
		rough = 0.32;
		metal = 0.55;
		spec = 0.6;
	} else if (m == 3) { // mask glass: dark, glossy, fake reflection
		float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		vec3 env = mix(vec3(0.03, 0.12, 0.18), vec3(0.7, 0.92, 1.0), smoothstep(-0.1, 0.8, r.y));
		c = vec3(0.02, 0.04, 0.05);
		rough = 0.03;
		metal = 0.6;
		spec = 1.0;
		em = env * (0.25 + 0.75 * pow(1.0 - ndv, 2.0));
	} else if (m == 4) { // torch lens
		c = vec3(1.0);
		rough = 0.1;
		em = vec3(1.0, 0.95, 0.8) * 6.0 * lamp;
	} else if (m == 5) { // fins
		c = fin_color.rgb * COLOR.rgb;
		rough = 0.45;
		spec = 0.45;
	} else if (m == 6) { // skin
		rough = 0.55;
	} else if (m == 7) { // chrome
		rough = 0.18;
		metal = 0.95;
		spec = 0.8;
	} else if (m == 1) { // rubber
		rough = 0.5;
		spec = 0.4;
	} else if (m == 8) { // BCD fabric
		rough = 0.85;
	}
	if (COLOR.a < 0.5) {
		c = stripe_color.rgb;
		rough = 0.55;
	}
	if (v_side > 0.5) {
		float s = abs(cos(v_uv.x * 6.2831853));
		c = mix(c, stripe_color.rgb, step(0.94, s));
	}
	c = mix(c, vec3(1.0, 0.25, 0.2), clamp(flash, 0.0, 1.0));
	ALBEDO = c;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	EMISSION = em;
}
