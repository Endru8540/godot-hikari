// Hikari see-through: draws eyes and brows again on top of hair that covers them (stencil 2),
// half transparent, like in anime games. Use it as next_pass of the eye and brow materials.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_back, shadows_disabled, fog_disabled, blend_mix;
stencil_mode read, compare_equal, 2;

uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.5;
uniform vec3 shade : source_color = vec3(0.85, 0.8, 0.85);

void fragment() {
	vec4 albedo = texture(albedo_texture, UV) * albedo_color;
	ALBEDO = albedo.rgb * shade;
	ALPHA = albedo.a * opacity;
}
