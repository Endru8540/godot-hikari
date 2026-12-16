// =============================================================================
//  Stylized Bark — стволы/ветви: тёплый коричневый с вертикальными «мазками»,
//  toon-свет, то же покачивание и LOD-дизеринг, что у foliage (синхронно).
// =============================================================================
shader_type spatial;
render_mode cull_back, specular_disabled;

// Floating origin (HikariWorld): absolute position of the scene origin, so patterns do not jump when it moves.
global uniform vec3 hikari_world_origin;

group_uniforms textures;
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec2 bark_tiling = vec2(2.0, 3.0);      // вокруг ствола / вдоль
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;

group_uniforms colors;
uniform vec3 bark_light : source_color = vec3(0.56, 0.45, 0.36);
uniform vec3 bark_dark : source_color = vec3(0.34, 0.27, 0.22);
uniform float stripes : hint_range(1.0, 40.0) = 5.0;

group_uniforms wind;
uniform vec2 wind_direction = vec2(1.0, 0.3);
uniform float sway_strength : hint_range(0.0, 1.0) = 0.12;
uniform float sway_speed : hint_range(0.0, 5.0) = 0.9;
uniform float tree_height = 8.0;

group_uniforms lighting;
uniform vec3 shadow_tint : source_color = vec3(0.45, 0.52, 0.75);

group_uniforms lod;
uniform float lod_end : hint_range(0.0, 1000.0) = 90.0;
uniform float lod_fade : hint_range(0.1, 50.0) = 10.0;
uniform bool capture_mode = false;
group_uniforms noise_group;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable, hint_default_black;
group_uniforms;

group_uniforms cloud_shadows;   // бегущие тени облаков: крупные мягкие пятна (как на референсах)
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_shadow_scale : hint_range(10.0, 2000.0) = 320.0;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.42;
uniform vec2 cloud_shadow_speed = vec2(0.004, 0.0015);
group_uniforms;

varying float v_cloud;
varying vec2 v_wxz;
varying float v_fade;

float dither(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

float cloud_shadow(vec2 xz) {
	float n = textureLod(noise_map, (xz + hikari_world_origin.xz) / cloud_shadow_scale + TIME * cloud_shadow_speed, 0.0).r;
	return 1.0 - smoothstep(1.0 - cloud_shadow_coverage, 1.0 - cloud_shadow_coverage + 0.1, n) * cloud_shadow_strength;
}

void vertex() {
	v_wxz = MODEL_MATRIX[3].xz;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = clamp(VERTEX.y / tree_height, 0.0, 1.5);
	vec2 wd = normalize(wind_direction + vec2(1e-4));
	float ph = dot(origin.xz + hikari_world_origin.xz, vec2(0.13, 0.17));
	float sway = sin(TIME * sway_speed + ph) * 0.6 + sin(TIME * sway_speed * 2.3 + ph * 1.7) * 0.25;
	vec3 offs = vec3(wd.x, 0.0, wd.y) * sway * sway_strength * h * h;
	float sc = length(MODEL_MATRIX[0].xyz);
	VERTEX += (vec4(offs, 0.0) * MODEL_MATRIX).xyz / max(sc * sc, 1e-4);
	v_fade = capture_mode ? 1.0 : 1.0 - smoothstep(lod_end - lod_fade, lod_end, distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, origin));
	// Cloud shadow per vertex (soft and large: per-pixel sampling bought nothing but a texture read per pixel).
	v_cloud = cloud_shadow(v_wxz);
}

void fragment() {
	if (v_fade < dither(FRAGCOORD.xy)) {
		discard;
	}
	vec2 buv = UV * bark_tiling;
	vec3 col = texture(bark_albedo, buv).rgb * (0.9 + UV.y * 0.15);
	NORMAL_MAP = texture(bark_normal, buv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	if (capture_mode) {
		ALBEDO = vec3(0.0);
		EMISSION = col;
	} else {
		ALBEDO = col;
	}
	ROUGHNESS = 1.0;
}

void light() {
	if (!capture_mode) {
		float lit = smoothstep(-0.2, 0.5, dot(NORMAL, LIGHT)) * ATTENUATION * v_cloud;
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(shadow_tint * 0.5, vec3(1.0), lit);
		float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0) * clamp(dot(NORMAL, LIGHT) + 0.4, 0.0, 1.0);
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * vec3(1.0, 0.92, 0.75) * rim * 0.6 * ATTENUATION;
	}
}
