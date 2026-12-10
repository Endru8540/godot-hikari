// Hikari toon: face. The shading follows the head, not the mesh normals, so the face never gets
// noisy shadows from the nose or mouth. With an SDF shadow map (Genshin style) the shadow edge is
// drawn by the map; without one the face uses normals of a sphere around the head.
shader_type spatial;
render_mode cull_back, specular_disabled;

#include "hikari_toon.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Optional SDF face shadow map (bake it with HikariFaceSDF): red = light from the character's right, green = from
// the left; each texel holds the light angle at which it goes dark, as (1 - cos(angle)) / 2.
uniform bool use_sdf_shadow = false;
uniform sampler2D sdf_shadow_map : hint_default_white, filter_linear, repeat_disable;
uniform float sdf_softness : hint_range(0.001, 0.2) = 0.02;
// 0 = mesh normals, 1 = sphere normals around the head.
uniform float sphere_normal_blend : hint_range(0.0, 1.0) = 0.8;

// Set per character by HikariToonRig every frame (world space).
instance uniform vec3 head_center = vec3(0.0, 1.4, 0.0);
instance uniform vec3 head_forward = vec3(0.0, 0.0, 1.0);
instance uniform vec3 head_right = vec3(1.0, 0.0, 0.0);

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 albedo = texture(albedo_texture, UV) * albedo_color;
	ALBEDO = albedo.rgb;
	ROUGHNESS = 1.0;
	vec3 sphere_normal = normalize((VIEW_MATRIX * vec4(world_position - head_center, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, sphere_normal, sphere_normal_blend));
	BENT_NORMAL_MAP = hikari_flat_ambient(VIEW, NORMAL, TANGENT, BINORMAL, 0.1);
}

void light() {
	if (LIGHT_IS_DIRECTIONAL && use_sdf_shadow) {
		vec3 light_world = normalize((INV_VIEW_MATRIX * vec4(LIGHT, 0.0)).xyz);
		vec3 up = normalize(cross(head_forward, head_right));
		vec3 flat_light = normalize(light_world - up * dot(light_world, up) + vec3(1e-5));
		float front = dot(normalize(head_forward), flat_light);
		float side = dot(normalize(head_right), flat_light);
		// The channel for the side the light comes from, compared against the light's angle from the front.
		vec2 sdf = texture(sdf_shadow_map, UV).rg;
		float threshold = 1.0 - (front * 0.5 + 0.5);
		float lit = smoothstep(threshold - sdf_softness, threshold + sdf_softness, side > 0.0 ? sdf.r : sdf.g);
		lit *= smoothstep(0.5 - cast_shadow_softness, 0.5 + cast_shadow_softness, ATTENUATION);
		vec3 ramp = use_ramp_texture ? texture(ramp_texture, vec2(lit, 0.5)).rgb : mix(shadow_tint, vec3(1.0), lit);
		DIFFUSE_LIGHT += LIGHT_COLOR * ramp / PI;
	} else {
		hikari_toon_light(NORMAL, LIGHT, VIEW, LIGHT_COLOR, ATTENUATION, LIGHT_IS_DIRECTIONAL, 0.0, DIFFUSE_LIGHT, SPECULAR_LIGHT);
	}
}
