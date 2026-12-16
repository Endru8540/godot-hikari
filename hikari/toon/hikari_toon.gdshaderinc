// Hikari toon lighting: shared functions for the anime character shaders.
// Works on stock Godot 4.x (Mobile, Forward+, Compatibility) and on the Hikari renderer.

uniform vec3 shadow_tint : source_color = vec3(0.8, 0.72, 0.86);
// Shadows richer than the lit colour (anime ramps): the shade multiplies the albedo by itself this much again.
uniform float shadow_saturation : hint_range(0.0, 1.0) = 0.45;
uniform float shade_threshold : hint_range(0.0, 1.0) = 0.5;
uniform float shade_softness : hint_range(0.001, 0.5) = 0.06;
uniform bool use_ramp_texture = false;
uniform sampler2D ramp_texture : source_color, hint_default_white, filter_linear, repeat_disable;
uniform float cast_shadow_softness : hint_range(0.001, 0.5) = 0.08;
// Warm band where light turns to shade (light scattered under skin and cloth in anime ramps).
uniform vec3 terminator_color : source_color = vec3(1.0, 0.72, 0.62);
uniform float terminator_strength : hint_range(0.0, 1.0) = 0.2;
// Sun colour on characters: 1 = as is, less keeps sunsets from turning skin orange (anime games tone it down).
uniform float light_color_saturation : hint_range(0.0, 1.0) = 0.6;
// Local (omni/spot) lights: how strongly they colour the character. Anime games keep these soft.
uniform float local_light_strength : hint_range(0.0, 4.0) = 1.0;

uniform float specular_size : hint_range(0.0, 1.0) = 0.06;
uniform float specular_strength : hint_range(0.0, 4.0) = 0.0;
uniform vec3 specular_color : source_color = vec3(1.0);

uniform float rim_width : hint_range(0.0, 1.0) = 0.18;
uniform float rim_strength : hint_range(0.0, 4.0) = 0.5;
uniform vec3 rim_color : source_color = vec3(1.0, 0.96, 0.92);

// The shade colour for an albedo, as a factor on it: the tint, made more saturated for coloured surfaces.
vec3 hikari_shade_factor(vec3 albedo) {
	float peak = max(max(albedo.r, albedo.g), max(albedo.b, 1e-3));
	return shadow_tint * mix(vec3(1.0), albedo / peak, shadow_saturation);
}

// Lit factor (0 = shade, 1 = lit) to the light reaching the surface, as a factor on the albedo.
vec3 hikari_toon_shade(float lit, vec3 albedo) {
	if (use_ramp_texture) {
		// The ramp texture maps the lit factor to a colour: left = shade, right = lit.
		return texture(ramp_texture, vec2(lit, 0.5)).rgb;
	}
	vec3 ramp = mix(hikari_shade_factor(albedo), vec3(1.0), lit);
	float band = clamp(1.0 - abs(lit * 2.0 - 1.0), 0.0, 1.0);
	return ramp * mix(vec3(1.0), terminator_color, band * terminator_strength * 2.0);
}

// Returns the toon light factor (0 = shade, 1 = lit) for a light term in [-1, 1].
float hikari_toon_lit(float n_dot_l, float shadow) {
	float half_lambert = n_dot_l * 0.5 + 0.5;
	float lit = smoothstep(shade_threshold - shade_softness, shade_threshold + shade_softness, half_lambert);
	return lit * smoothstep(0.5 - cast_shadow_softness, 0.5 + cast_shadow_softness, shadow);
}

vec3 hikari_character_light(vec3 light_color) {
	float luma = dot(light_color, vec3(0.2126, 0.7152, 0.0722));
	return mix(vec3(luma), light_color, light_color_saturation);
}

// Directional lights give the stylised key light; local lights add soft colour.
void hikari_toon_light(vec3 normal, vec3 light, vec3 view, vec3 light_color, float attenuation, bool is_directional, float spec_mask, vec3 albedo, inout vec3 diffuse_light, inout vec3 specular_light) {
	float n_dot_l = dot(normal, light);
	if (is_directional) {
		light_color = hikari_character_light(light_color);
		float lit = hikari_toon_lit(n_dot_l, attenuation);
		diffuse_light += light_color * hikari_toon_shade(lit, albedo) / PI;

		if (specular_strength > 0.0) {
			float n_dot_h = dot(normal, normalize(light + view));
			float band = smoothstep(1.0 - specular_size - 0.01, 1.0 - specular_size + 0.01, n_dot_h);
			specular_light += light_color * specular_color * band * specular_strength * spec_mask * lit / PI;
		}

		if (rim_strength > 0.0) {
			// Thin rim on the lit side of the silhouette (on the shaded side it reads as a glow, not light).
			float fresnel = 1.0 - clamp(dot(normal, view), 0.0, 1.0);
			float rim = smoothstep(1.0 - rim_width, 1.0 - rim_width + 0.03, fresnel);
			rim *= smoothstep(-0.1, 0.4, n_dot_l) * lit;
			specular_light += light_color * rim_color * albedo * rim * rim_strength / PI;
		}
	} else {
		float wrap = clamp(n_dot_l * 0.5 + 0.5, 0.0, 1.0);
		diffuse_light += light_color * attenuation * wrap * local_light_strength / PI;
	}
}

// Bends the normal used for ambient (sky, GI) light towards the viewer, so ambient light stays flat
// like a cel drawing while direct light keeps the real normal. Returns a value for BENT_NORMAL_MAP.
vec3 hikari_flat_ambient(vec3 view, vec3 normal, vec3 tangent, vec3 binormal, float detail) {
	vec3 view_ts = vec3(dot(view, tangent), dot(view, binormal), max(dot(view, normal), 0.0));
	vec3 bent = normalize(mix(view_ts, vec3(0.0, 0.0, 1.0), detail) + vec3(0.0, 0.0, 1e-4));
	return vec3(bent.xy * 0.5 + 0.5, 1.0);
}
