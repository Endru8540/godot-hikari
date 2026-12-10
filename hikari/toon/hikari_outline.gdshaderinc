// Hikari outline body. Included by hikari_outline*.gdshader.

uniform vec4 outline_color : source_color = vec4(0.25, 0.18, 0.2, 1.0);
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap;
// How much of the surface colour tints the line (anime lines are a darker shade of the surface).
uniform float albedo_tint : hint_range(0.0, 1.0) = 0.6;
uniform float width_pixels : hint_range(0.0, 8.0) = 1.6;
// Full width up to this distance (m); further away the line gets thinner, down to min_width_pixels.
uniform float full_width_distance = 4.0;
uniform float min_width_pixels : hint_range(0.0, 4.0) = 0.5;
#ifdef HIKARI_ALPHA_SCISSOR
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
#endif
// Moves the hull back in depth so lines do not show through the face (in view-space metres).
uniform float depth_offset = 0.002;

void vertex() {
	vec4 view_position = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	// Smoothed normal baked by HikariOutlineNormals into CUSTOM0, relative to the (skinned) tangent frame, so the
	// hull stays closed at hard edges. Meshes without it read zero there and use their own normal.
	vec3 normal = NORMAL;
	if (CUSTOM0.w > 0.5) {
		normal = TANGENT * CUSTOM0.x + BINORMAL * CUSTOM0.y + NORMAL * CUSTOM0.z;
	}
	vec3 view_normal = normalize(MODELVIEW_NORMAL_MATRIX * normal);
	view_position.z -= depth_offset;
	vec4 clip = PROJECTION_MATRIX * view_position;
	vec2 clip_normal = (PROJECTION_MATRIX * vec4(view_normal, 0.0)).xy;
	float len = length(clip_normal);
	if (len > 1e-5) {
		float distance = max(-view_position.z, 0.01);
		float width = max(width_pixels * min(full_width_distance / distance, 1.0), min_width_pixels);
		clip.xy += clip_normal / len * width * 2.0 / VIEWPORT_SIZE * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	vec4 albedo = texture(albedo_texture, UV);
	ALBEDO = outline_color.rgb * mix(vec3(1.0), albedo.rgb, albedo_tint);
#ifdef HIKARI_ALPHA_SCISSOR
	ALPHA = albedo.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
#endif
}
