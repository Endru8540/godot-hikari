// =============================================================================
//  Stylized Flowers / Spikes — вкрапления цветов и колосков в траву (MultiMesh).
//  Меш: COLOR.g: 1 — лепесток, 0.5 — серединка, 0 — стебель; COLOR.r — высота.
//  Цвет лепестков — INSTANCE_CUSTOM.rgb (розовые/белые задаёт скрипт),
//  INSTANCE_CUSTOM.a — порог плотности. Маска: канал mask_channel mask_map.
// =============================================================================
shader_type spatial;
render_mode cull_disabled, specular_disabled, world_vertex_coords;

// Floating origin (HikariWorld): absolute position of the scene origin, so patterns do not jump when it moves.
global uniform vec3 hikari_world_origin;

group_uniforms placement;
uniform bool use_heightmap = true;
uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D mask_map : filter_linear, repeat_disable, hint_default_white;
uniform sampler2D color_map : source_color, filter_linear_mipmap, repeat_disable, hint_default_white;
uniform int mask_channel : hint_range(0, 3) = 1;                // 1 — цветы (G), 3 — трава (A)
uniform float map_resolution = 1025.0;
uniform float map_world_size = 1024.0;
uniform vec2 map_origin = vec2(-512.0, -512.0);
uniform float height_base = 0.0; // Added to height_map (a half-float map holds heights relative to it).
uniform float density : hint_range(0.0, 1.0) = 1.0;
uniform float mask_threshold : hint_range(0.0, 1.0) = 0.15;
uniform float mask_gain : hint_range(0.1, 5.0) = 1.6;
uniform float size : hint_range(0.1, 4.0) = 1.0;
uniform float fade_start : hint_range(0.0, 300.0) = 18.0;
uniform float fade_end : hint_range(1.0, 400.0) = 30.0;

uniform float near_fade_start : hint_range(0.0, 5.0) = 0.8;   // м от камеры: ближе трава «уходит»
uniform float near_fade_end : hint_range(0.0, 8.0) = 2.4;

group_uniforms wind;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform vec2 wind_direction = vec2(1.0, 0.3);
uniform float wind_strength : hint_range(0.0, 2.0) = 0.25;
uniform float wind_speed : hint_range(0.0, 10.0) = 1.6;
uniform float wind_wave_scale : hint_range(0.01, 2.0) = 0.25;

group_uniforms interaction;
uniform vec3 player_position = vec3(0.0, -1000.0, 0.0);
uniform float push_radius : hint_range(0.1, 5.0) = 1.3;

group_uniforms colors;
uniform vec3 stem_color : source_color = vec3(0.30, 0.58, 0.22);
uniform vec3 center_color : source_color = vec3(1.0, 0.86, 0.35);
uniform float petal_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float glow : hint_range(0.0, 4.0) = 0.0;              // >0 — светящиеся (одуванчики)
uniform float glow_pulse : hint_range(0.0, 1.0) = 0.3;

group_uniforms lighting;
uniform vec3 shadow_tint : source_color = vec3(0.45, 0.55, 0.78);
uniform float shadow_level : hint_range(0.0, 1.0) = 0.5;
group_uniforms;

group_uniforms cloud_shadows;   // бегущие тени облаков: крупные мягкие пятна (как на референсах)
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_shadow_scale : hint_range(10.0, 2000.0) = 320.0;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.42;
uniform vec2 cloud_shadow_speed = vec2(0.004, 0.0015);
group_uniforms;

varying float v_cloud;
varying vec2 v_wxz;
varying vec3 v_petal;
varying float v_part;

float cloud_shadow(vec2 xz) {
	float n = textureLod(noise_map, (xz + hikari_world_origin.xz) / cloud_shadow_scale + TIME * cloud_shadow_speed, 0.0).r;
	return 1.0 - smoothstep(1.0 - cloud_shadow_coverage, 1.0 - cloud_shadow_coverage + 0.1, n) * cloud_shadow_strength;
}

void vertex() {
	v_wxz = MODEL_MATRIX[3].xz;
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 local = VERTEX - root;
	float ground = root.y;
	float allow = 1.0;   // плотность — через visible_instance_count MultiMesh
	if (use_heightmap) {
		vec2 uv = (root.xz - map_origin) / map_world_size * ((map_resolution - 1.0) / map_resolution) + 0.5 / map_resolution;
		ground = textureLod(height_map, uv, 0.0).r + height_base;
		vec4 m = textureLod(mask_map, uv, 0.0);
		float mv = mask_channel == 0 ? m.r : (mask_channel == 1 ? m.g : (mask_channel == 2 ? m.b : m.a));
		// вероятность появления пропорциональна маске: экземпляр с порогом a виден, если a < маска·mask_gain
		allow *= step(INSTANCE_CUSTOM.a, (mv - mask_threshold) * mask_gain) * smoothstep(0.3, 0.5, m.a);
	}
	float fade = 1.0 - smoothstep(fade_start, fade_end, distance(root.xz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz.xz));
	fade *= smoothstep(near_fade_start, near_fade_end, distance(root, MAIN_CAM_INV_VIEW_MATRIX[3].xyz));
	float t = clamp(COLOR.r * 0.0 + local.y / 0.9, 0.0, 1.0);
	vec2 wd = normalize(wind_direction + vec2(1e-4));
	float phase = dot(root.xz + hikari_world_origin.xz, wd) * wind_wave_scale - TIME * wind_speed;
	float gust = textureLod(noise_map, (root.xz + hikari_world_origin.xz) * 0.02 - wd * TIME * 0.04, 0.0).r;
	vec3 bend = vec3(wd.x, 0.0, wd.y) * ((sin(phase) * 0.5 + 0.5) * 0.7 + gust * 0.6) * wind_strength * t;
	vec3 d = root - player_position;
	float dl = length(d.xz);
	float push = (1.0 - smoothstep(push_radius * 0.35, push_radius, dl)) * (1.0 - smoothstep(1.5, 3.0, abs(d.y)));
	bend += vec3(d.x, 0.0, d.z) / max(dl, 1e-3) * push * 0.5 * t;
	local.y *= 1.0 - push * 0.5;
	VERTEX = vec3(root.x, ground, root.z) + (local * size + bend) * allow * fade;
	NORMAL = vec3(0.0, 1.0, 0.0);
	v_petal = pow(INSTANCE_CUSTOM.rgb, vec3(2.2));   // палитра задана в sRGB
	v_part = COLOR.g;
	// Cloud shadow per vertex (soft and large: per-pixel sampling bought nothing but a texture read per pixel).
	v_cloud = cloud_shadow(v_wxz);
}

void fragment() {
	vec3 petal = v_petal * petal_brightness;
	vec3 col = mix(stem_color, center_color, step(0.25, v_part));
	col = mix(col, petal, step(0.75, v_part));
	ALBEDO = col;
	float pulse = 1.0 - glow_pulse + glow_pulse * sin(TIME * 1.7 + v_wxz.x * 3.1 + v_wxz.y * 2.3);
	EMISSION = petal * glow * step(0.75, v_part) * pulse;
	ROUGHNESS = 1.0;
}

void light() {
	float lit = ATTENUATION * v_cloud;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(shadow_tint * shadow_level, vec3(1.0), lit);
}
