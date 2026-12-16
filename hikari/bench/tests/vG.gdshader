shader_type spatial;
render_mode cull_disabled, specular_disabled;
#define HIKARI_ALPHA_SCISSOR
// Hikari toon surface (skin, clothes, props). Included by hikari_toon*.gdshader.

#include "res://hikari_toon/hikari_toon.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D emission_texture : source_color, hint_default_black, filter_linear_mipmap;
uniform vec3 emission_color : source_color = vec3(0.0);
#ifdef HIKARI_ALPHA_SCISSOR
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
#endif
// Ambient (sky) light is flattened for a cel look: 0 = flat, 1 = PBR-like.
uniform float ambient_detail : hint_range(0.0, 1.0) = 0.2;

void fragment() {
	vec4 albedo = texture(albedo_texture, UV) * albedo_color;
	ALBEDO = albedo.rgb;
#ifdef HIKARI_ALPHA_SCISSOR
	// Cut-out only where needed: discard turns off early depth testing on mobile GPUs.
	ALPHA = albedo.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
#endif
	ROUGHNESS = 1.0;
	EMISSION = texture(emission_texture, UV).rgb * emission_color;
	BENT_NORMAL_MAP = hikari_flat_ambient(VIEW, NORMAL, TANGENT, BINORMAL, ambient_detail);
}

void light() {
	hikari_toon_light(NORMAL, LIGHT, VIEW, LIGHT_COLOR, ATTENUATION, LIGHT_IS_DIRECTIONAL, 1.0, ALBEDO, DIFFUSE_LIGHT, SPECULAR_LIGHT);
}
