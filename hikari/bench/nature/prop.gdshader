// =============================================================================
//  Props: small hand-made things of the world (fences, logs, mushrooms, reeds), coloured by their vertices.
//  Toon light like the rocks (light / cool shadow, soft step), cloud shadows, optional wood/bark grain from
//  detail_texture along UV, optional sway (COLOR.a: 0 rigid .. 1 the tip of a reed).
// =============================================================================
shader_type spatial;
render_mode cull_disabled, specular_disabled;

global uniform vec3 hikari_world_origin;

uniform sampler2D detail_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float detail_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec2 detail_tiling = vec2(1.0, 1.0);
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.0;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable, hint_default_black;

uniform vec3 light_tint : source_color = vec3(1.0, 0.96, 0.88);
uniform vec3 shadow_tint : source_color = vec3(0.56, 0.64, 0.84);
uniform float shadow_level : hint_range(0.0, 1.0) = 0.55;
uniform float terminator_softness : hint_range(0.01, 1.0) = 0.22;
uniform float wrap : hint_range(0.0, 1.0) = 0.2;
uniform float sway_strength : hint_range(0.0, 1.0) = 0.0;
uniform float fade_end = 90.0;

group_uniforms cloud_shadows;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_shadow_scale = 320.0;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.42;
uniform vec2 cloud_shadow_speed = vec2(0.004, 0.0015);
group_uniforms;

varying float v_cloud;
varying float v_fade;

float dither(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (sway_strength > 0.0) {
		float ph = dot(w.xz + hikari_world_origin.xz, vec2(0.21, 0.17));
		vec2 wd = normalize(vec2(1.0, 0.3));
		float gust = textureLod(noise_map, (origin.xz + hikari_world_origin.xz) * 0.02 - wd * TIME * 0.04, 0.0).r;
		vec3 offs = (vec3(sin(TIME * 1.7 + ph), 0.0, cos(TIME * 1.3 + ph * 1.3)) * (0.5 + gust) + vec3(wd.x, 0.0, wd.y) * gust * 1.2) * sway_strength * COLOR.a * COLOR.a;
		float sc = length(MODEL_MATRIX[0].xyz);
		VERTEX += (vec4(offs, 0.0) * MODEL_MATRIX).xyz / max(sc * sc, 1e-4);
	}
	float dist = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, origin);
	v_fade = 1.0 - smoothstep(fade_end * 0.8, fade_end, dist);
	VERTEX *= step(0.001, v_fade);
	float n = textureLod(noise_map, (w.xz + hikari_world_origin.xz) / cloud_shadow_scale + TIME * cloud_shadow_speed, 0.0).r;
	v_cloud = 1.0 - smoothstep(1.0 - cloud_shadow_coverage, 1.0 - cloud_shadow_coverage + 0.1, n) * cloud_shadow_strength;
}

void fragment() {
	if (v_fade < dither(FRAGCOORD.xy)) {
		discard;
	}
	vec3 col = pow(COLOR.rgb, vec3(2.2)); // vertex colours are written in sRGB
	if (detail_strength > 0.0) {
		vec3 d = texture(detail_texture, UV * detail_tiling).rgb;
		float g = dot(d, vec3(0.333));
		col *= mix(1.0, 0.6 + g * 0.8, detail_strength);
	}
	ALBEDO = col;
	if (normal_strength > 0.0) {
		NORMAL_MAP = texture(detail_normal, UV * detail_tiling).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}
	ROUGHNESS = 1.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = smoothstep(0.0, terminator_softness, (ndl + wrap) / (1.0 + wrap)) * ATTENUATION * v_cloud;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(shadow_tint * shadow_level, light_tint, lit);
}
