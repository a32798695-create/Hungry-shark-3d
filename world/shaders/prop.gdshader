shader_type spatial;
render_mode blend_mix, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Generic vertex-coloured prop shader (palms, umbrellas, corals, wrecks …).
// UV2.x = sway weight, UV2.y = flutter weight (from world/props/mesh_builder.gd).
// MultiMesh INSTANCE_CUSTOM: rgb = tint, a = tint amount; also used as random phase.

#include "res://world/shaders/world_common.gdshaderinc"

uniform float sway_amount = 0.0;      // metres at weight 1
uniform float sway_speed = 1.0;
uniform float flutter_amount = 0.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.8;
uniform float specular_value : hint_range(0.0, 1.0) = 0.4;
uniform float emission_energy = 0.0;  // vertex colour alpha < 1 marks emissive parts (biolum)
uniform vec3 emission_color : source_color = vec3(0.2, 0.9, 1.0);
uniform bool underwater_current = false;  // kelp: sway around a drifting current
uniform bool use_depth_tint = true;

varying vec3 v_world;
varying vec3 v_wnormal;
varying vec4 v_custom;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = dot(origin.xz, vec2(0.131, 0.077)) + INSTANCE_CUSTOM.a * 6.0;
	float w = UV2.x;
	if (sway_amount > 0.0 && w > 0.0) {
		float t = TIME * sway_speed;
		vec3 off;
		if (underwater_current) {
			off = vec3(sin(t + phase) * 0.8 + sin(t * 2.3 + phase * 1.7) * 0.25, 0.0,
				cos(t * 0.7 + phase) * 0.6);
		} else {
			off = vec3(sin(t + phase) + 0.45 * sin(t * 2.7 + phase), 0.0,
				0.5 * cos(t * 0.8 + phase * 1.3));
		}
		// sway expressed in world space, converted to model space
		vec3 world_off = off * sway_amount * w;
		VERTEX += (inverse(mat3(MODEL_MATRIX)) * world_off);
	}
	if (flutter_amount > 0.0 && UV2.y > 0.0) {
		VERTEX.y += sin(TIME * 7.0 + VERTEX.x * 3.1 + VERTEX.z * 2.3 + phase) * flutter_amount * UV2.y;
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	vec3 col = COLOR.rgb;
	col = mix(col, col * v_custom.rgb * 1.6, clamp(v_custom.a, 0.0, 1.0) * step(0.001, dot(v_custom.rgb, vec3(1.0))));
	float emissive = 1.0 - COLOR.a;
	if (use_depth_tint) {
		col *= wc_depth_tint(v_world.y);
	}
	ALBEDO = col;
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
	vec3 wn = normalize(v_wnormal) * (FRONT_FACING ? 1.0 : -1.0);
	float c = wc_caustics(v_world, wn);
	vec3 em = vec3(0.75, 0.95, 1.0) * c * 0.45 * wc_depth_tint(v_world.y * 0.5);
	if (emission_energy > 0.0) {
		float pulse = 0.75 + 0.25 * sin(TIME * 1.7 + v_world.x * 0.3 + v_world.z * 0.2);
		em += mix(emission_color, COLOR.rgb, 0.5) * emissive * emission_energy * pulse;
	}
	EMISSION = em;
}
