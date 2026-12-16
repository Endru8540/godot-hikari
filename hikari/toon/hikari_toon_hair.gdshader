// Hikari toon: hair. Cel shading plus two shifted Kajiya-Kay highlights (the "angel ring").
// The hair writes stencil value 2, so eyes and brows (HikariSeeThrough) can show through it.
shader_type spatial;
render_mode cull_disabled, specular_disabled;
stencil_mode write, compare_always, 2;

#include "hikari_toon.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
uniform vec3 highlight_color : source_color = vec3(1.0, 0.95, 0.9);
uniform float highlight_strength : hint_range(0.0, 4.0) = 0.8;
uniform float highlight_shift : hint_range(-1.0, 1.0) = 0.1;
uniform float highlight_exponent : hint_range(1.0, 1024.0) = 220.0;
uniform float secondary_exponent : hint_range(1.0, 1024.0) = 40.0;
uniform float secondary_shift : hint_range(-1.0, 1.0) = -0.15;
// Strands usually run along the texture's V axis (binormal); turn off if they run along U.
uniform bool strands_along_v = true;

varying vec3 strand_dir;

void fragment() {
	vec4 albedo = texture(albedo_texture, UV) * albedo_color;
	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	ROUGHNESS = 1.0;
	strand_dir = normalize(strands_along_v ? BINORMAL : TANGENT);
	BENT_NORMAL_MAP = hikari_flat_ambient(VIEW, NORMAL, TANGENT, BINORMAL, 0.25);
}

float hikari_strand_specular(vec3 t, vec3 n, vec3 h, float shift, float exponent) {
	vec3 shifted = normalize(t + n * shift);
	float t_dot_h = dot(shifted, h);
	return pow(sqrt(max(1.0 - t_dot_h * t_dot_h, 0.0)), exponent);
}

void light() {
	hikari_toon_light(NORMAL, LIGHT, VIEW, LIGHT_COLOR, ATTENUATION, LIGHT_IS_DIRECTIONAL, 0.0, ALBEDO, DIFFUSE_LIGHT, SPECULAR_LIGHT);
	if (LIGHT_IS_DIRECTIONAL && highlight_strength > 0.0) {
		vec3 h = normalize(LIGHT + VIEW);
		float lit = smoothstep(0.0, 0.2, dot(NORMAL, LIGHT)) * smoothstep(0.3, 0.7, ATTENUATION);
		float spec = hikari_strand_specular(strand_dir, NORMAL, h, highlight_shift, highlight_exponent);
		spec += 0.35 * hikari_strand_specular(strand_dir, NORMAL, h, secondary_shift, secondary_exponent);
		SPECULAR_LIGHT += hikari_character_light(LIGHT_COLOR) * highlight_color * spec * highlight_strength * lit / PI;
	}
}
