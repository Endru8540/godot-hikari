// =============================================================================
//  Stylized Grass — густая аниме-трава для MultiMesh (или любого меша).
//  Меш: травинки, UV.y = высота 0..1 (корень..кончик), COLOR.b = случайное.
//  * use_heightmap: Y экземпляра берётся из height_map (тайлы травы едут за
//    игроком, CPU не пересчитывает высоты), маска mask_map.a гасит траву на
//    тропе/камне/в воде. Без heightmap — используется Y из трансформа.
//  * Ветер волнами + порывы (1 выборка шума на вершину), пригибание вокруг
//    игрока (player_position — выставляет скрипт игрока), плотность и затухание
//    по дистанции в вершинах (стягивание в 0 — без alpha, без overdraw).
//  * Нормали вверх — мягкий «аниме» свет; тени холодные сине-зелёные,
//    на свету — жёлто-зелёные; просвечивание на контровом солнце.
//  INSTANCE_CUSTOM: r — оттенок, g — наклон, a — порог плотности.
// =============================================================================
shader_type spatial;
render_mode cull_disabled, specular_disabled, world_vertex_coords;

// Floating origin (HikariWorld): absolute position of the scene origin, so patterns do not jump when it moves.
global uniform vec3 hikari_world_origin;

group_uniforms placement;
uniform bool use_heightmap = true;
uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D mask_map : filter_linear, repeat_disable, hint_default_white;
uniform sampler2D color_map : source_color, filter_linear_mipmap, repeat_disable, hint_default_white; // общий с террейном
uniform float map_resolution = 1025.0;
uniform float map_world_size = 1024.0;
uniform vec2 map_origin = vec2(-512.0, -512.0);
uniform float height_base = 0.0; // Added to height_map (a half-float map holds heights relative to it).
uniform float density : hint_range(0.0, 1.0) = 1.0;          // доля видимых экземпляров
uniform float mask_threshold : hint_range(0.0, 1.0) = 0.35;
uniform float height_scale : hint_range(0.1, 3.0) = 1.0;
uniform float fade_start : hint_range(0.0, 300.0) = 22.0;     // м от камеры
uniform float fade_end : hint_range(1.0, 400.0) = 38.0;
uniform float fade_in_start : hint_range(0.0, 300.0) = 0.0;   // для дальнего LOD: появление
uniform float fade_in_end : hint_range(0.0, 300.0) = 0.0;

uniform float near_fade_start : hint_range(0.0, 5.0) = 0.8;   // м от камеры: ближе трава «уходит»
uniform float near_fade_end : hint_range(0.0, 8.0) = 2.4;

group_uniforms wind;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform vec2 wind_direction = vec2(1.0, 0.3);
uniform float wind_strength : hint_range(0.0, 2.0) = 0.35;
uniform float wind_speed : hint_range(0.0, 10.0) = 1.6;
uniform float wind_wave_scale : hint_range(0.01, 2.0) = 0.25;  // частота «волн» по полю
uniform float gust_strength : hint_range(0.0, 2.0) = 0.6;

group_uniforms clumps;
// Clumps (as in published open-world grass breakdowns): Voronoi cells of ~2.7 m, the blades of a cell share a
// height, a lean and a tint and lean in toward the cell's middle (tools/gen_grass_clumps.py).
uniform sampler2D clump_map : filter_nearest, repeat_enable;
uniform float clump_size = 32.0;              // metres per map tile (12 cells)
uniform float clump_strength : hint_range(0.0, 2.0) = 1.0;
uniform float clump_color_variation : hint_range(0.0, 0.5) = 0.16;
varying float v_clump;

group_uniforms interaction;
uniform vec3 player_position = vec3(0.0, -1000.0, 0.0);
uniform float push_radius : hint_range(0.1, 5.0) = 1.3;
uniform float push_strength : hint_range(0.0, 2.0) = 0.8;

group_uniforms colors;
uniform float root_darken : hint_range(0.0, 1.0) = 0.45;      // корень = цвет земли, темнее
uniform float tip_lighten : hint_range(0.0, 1.0) = 0.5;      // кончики светлее
uniform float tip_tint : hint_range(0.0, 1.0) = 0.32;          // доля tip_color на кончиках
uniform vec3 root_color : source_color = vec3(0.20, 0.44, 0.18);
uniform vec3 tip_color : source_color = vec3(0.44, 0.72, 0.22);
uniform vec3 tip_color_alt : source_color = vec3(0.64, 0.76, 0.28); // жёлтые пятна
uniform float macro_scale : hint_range(10.0, 1000.0) = 180.0;        // синхронно с террейном
uniform float color_variation : hint_range(0.0, 1.0) = 0.35;
uniform float normal_blend : hint_range(0.0, 1.0) = 0.15;             // 0 — нормали строго вверх

group_uniforms lighting;
uniform vec3 shadow_tint : source_color = vec3(0.36, 0.56, 0.74);
uniform vec3 light_tint : source_color = vec3(1.0, 0.96, 0.76);
uniform float shadow_level : hint_range(0.0, 1.0) = 0.48;
uniform vec3 translucency_color : source_color = vec3(1.0, 0.95, 0.45);
uniform float translucency : hint_range(0.0, 3.0) = 2.4;
group_uniforms;

group_uniforms cloud_shadows;   // бегущие тени облаков: крупные мягкие пятна (как на референсах)
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_shadow_scale : hint_range(10.0, 2000.0) = 320.0;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.42;
uniform vec2 cloud_shadow_speed = vec2(0.004, 0.0015);
group_uniforms;

uniform float tip_specular : hint_range(0.0, 2.0) = 0.35;
uniform float tip_specular_power = 18.0;
uniform vec3 tip_specular_color : source_color = vec3(1.0, 0.97, 0.8);
varying float v_cloud;
varying float v_t;
varying float v_rand;
varying vec2 v_root;
varying vec3 v_base;
varying float v_macro;
varying float v_wave; // Wind wave crest: the grass bends and catches the light, so waves read across the field.

vec2 map_uv(vec2 xz) {
	return (xz - map_origin) / map_world_size * ((map_resolution - 1.0) / map_resolution) + 0.5 / map_resolution;
}

float cloud_shadow(vec2 xz) {
	float n = textureLod(noise_map, (xz + hikari_world_origin.xz) / cloud_shadow_scale + TIME * cloud_shadow_speed, 0.0).r;
	return 1.0 - smoothstep(1.0 - cloud_shadow_coverage, 1.0 - cloud_shadow_coverage + 0.1, n) * cloud_shadow_strength;
}

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 local = VERTEX - root;                  // world-space смещение внутри пучка
	float ground = root.y;
	float allow = step(INSTANCE_CUSTOM.a, density);
	if (use_heightmap) {
		vec2 uv = map_uv(root.xz);
		ground = textureLod(height_map, uv, 0.0).r + height_base;
		allow *= smoothstep(mask_threshold, mask_threshold + 0.2, textureLod(mask_map, uv, 0.0).a);
	}
	float dist = distance(root.xz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz.xz);
	float fade = 1.0 - smoothstep(fade_start, fade_end, dist);
	fade *= fade_in_end > 0.0 ? smoothstep(fade_in_start, fade_in_end, dist) : 1.0;
	fade *= smoothstep(near_fade_start, near_fade_end, distance(root + vec3(0.0, 0.3, 0.0), MAIN_CAM_INV_VIEW_MATRIX[3].xyz));
	float s = allow * fade;
	float t = UV.y;
	vec4 cl = textureLod(clump_map, (root.xz + hikari_world_origin.xz) / clump_size, 0.0);
	v_clump = cl.g;

	// ветер: бегущие волны + порывы
	vec2 wd = normalize(wind_direction + vec2(1e-4));
	float phase = dot(root.xz + hikari_world_origin.xz, wd) * wind_wave_scale - TIME * wind_speed;
	float gust = textureLod(noise_map, (root.xz + hikari_world_origin.xz) * 0.02 - wd * TIME * 0.04, 0.0).r;
	float sway = (sin(phase) * 0.5 + 0.5) * 0.7 + gust * gust_strength;
	v_wave = sway;
	vec3 bend = vec3(wd.x, 0.0, wd.y) * sway * wind_strength * t * t;
	// clump: tips lean in toward the cell's middle, the whole cell a little to one side
	vec2 to_c = cl.ba * 2.0 - 1.0;
	float lean_a = cl.g * 6.2832;
	bend += (vec3(to_c.x, 0.0, to_c.y) * 0.24 + vec3(cos(lean_a), 0.0, sin(lean_a)) * 0.1) * t * t * clump_strength;
	bend.y -= length(bend) * 0.35;

	// пригибание вокруг игрока
	vec3 d = root - player_position;
	float dl = length(d.xz);
	float near_y = 1.0 - smoothstep(1.5, 3.0, abs(d.y));
	float push = (1.0 - smoothstep(push_radius * 0.35, push_radius, dl)) * near_y;
	vec2 pd = d.xz / max(dl, 1e-3);
	bend += vec3(pd.x, 0.0, pd.y) * push * push_strength * t;
	local.y *= 1.0 - push * 0.55;

	local.y *= height_scale * mix(1.0, mix(0.7, 1.3, cl.r), clamp(clump_strength, 0.0, 1.0));
	VERTEX = vec3(root.x, ground, root.z) + (local + bend) * s;
	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), NORMAL, normal_blend));
	v_t = t;
	v_rand = fract(COLOR.b + INSTANCE_CUSTOM.r);
	v_root = root.xz;
	v_base = textureLod(color_map, map_uv(root.xz), 2.0).rgb;
	// The ground's large painted patches (terrain.gdshader: macro_patches), so blades and ground match.
	vec2 abs_root = root.xz + hikari_world_origin.xz;
	float big = textureLod(noise_map, abs_root / 140.0 + vec2(0.17, 0.61), 0.0).r;
	float mid = textureLod(noise_map, abs_root / 37.0 + vec2(0.53, 0.29), 0.0).g;
	v_base *= mix(vec3(0.84, 0.93, 0.9), vec3(1.12, 1.08, 0.86), smoothstep(0.32, 0.68, big)) * (0.92 + mid * 0.16);
	// Yellow-green patches across the field (per clump).
	v_macro = smoothstep(0.35, 0.65, textureLod(noise_map, (root.xz + hikari_world_origin.xz) / macro_scale, 0.0).r);
	// Cloud shadow per vertex (soft and large: per-pixel sampling bought nothing but a texture read per pixel).
	v_cloud = cloud_shadow(root.xz);
}

void fragment() {
	vec3 tip = mix(tip_color, tip_color_alt, v_macro * 0.6);
	vec3 base_tip = mix(v_base * (1.0 + tip_lighten), tip, tip_tint);
	base_tip *= 1.0 + (v_rand - 0.5) * color_variation;
	base_tip *= 1.0 + (v_clump - 0.5) * clump_color_variation;
	vec3 root = mix(v_base * (1.0 - root_darken), root_color, 0.25);
	vec3 col = mix(root, base_tip, pow(clamp(v_t, 0.0, 1.0), 0.75));
	// Sheen on the crests of the wind waves (bent blades show their lit side).
	col *= 1.0 + smoothstep(0.55, 1.1, v_wave) * 0.28 * clamp(v_t, 0.0, 1.0);
	ALBEDO = col;
	ROUGHNESS = 1.0;
}

void light() {
	float lit = ATTENUATION * v_cloud;
	float backlit = clamp(-dot(VIEW, LIGHT), 0.0, 1.0);
	float face = mix(1.0, 0.55, backlit * backlit);          // против солнца видим теневую сторону
	vec3 tint = mix(shadow_tint, light_tint, lit);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * tint * mix(shadow_level, 1.0, lit) * face;
	// просвечивание кончиков на контровом свете
	float back = pow(clamp(-dot(VIEW, LIGHT), 0.0, 1.0), 2.0) * clamp(v_t, 0.0, 1.0) * clamp(v_t, 0.0, 1.0);
	// Light shining through leaves: a sun effect (moonlight is too weak to glow through them).
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * smoothstep(0.35, 0.9, dot(LIGHT_COLOR, vec3(0.2126, 0.7152, 0.0722))) * translucency_color * back * translucency * lit;
	// Sun glint on the tips (anime meadows: Blinn-Phong on the upper blade only, with the field normal so whole
	// patches shimmer together rather than single blades sparkling).
	vec3 half_vector = normalize(VIEW + LIGHT);
	vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	float glint = pow(clamp(dot(normalize(mix(NORMAL, up_view, 0.6)), half_vector), 0.0, 1.0), tip_specular_power);
	DIFFUSE_LIGHT += LIGHT_COLOR * tip_specular_color * glint * tip_specular * v_t * v_t * lit * (0.6 + v_wave * 0.8);
}
