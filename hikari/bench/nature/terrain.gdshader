// =============================================================================
//  Terrain of the bench world (BenchWorld): painted grass strokes over the grass colour of the vertex, worn earth
//  (forest floor, patches), sand, triplanar rock on steep slopes and snow on peaks, with ragged noisy edges.
//  Weights come per vertex (CUSTOM0: earth, rock, sand, snow), the grass colour in COLOR, so every level of detail
//  of HikariWorld shades the same; the textures take over near the camera and fade to the vertex colour far away.
//  Anime light as in the reference project: soft terminator, cool shadows, warm light, drifting cloud shadows.
// =============================================================================
shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Floating origin (HikariWorld): absolute position of the scene origin, so patterns do not jump when it moves.
global uniform vec3 hikari_world_origin;

group_uniforms grass_layer;
uniform sampler2D grass_strokes : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform float strokes_tiling = 0.33;
uniform float strokes_contrast = 0.9;
uniform float grass_brightness = 0.92;

group_uniforms earth_layer;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D ground_normal : filter_linear_mipmap, repeat_enable, hint_default_black; // RG earth, BA sand
uniform float dirt_tiling = 0.35;
uniform vec3 dirt_tint : source_color = vec3(1.0, 0.96, 0.9);
uniform float dirt_normal_strength = 0.8;
uniform float edge_noise = 0.45;
uniform float edge_softness = 0.12;

group_uniforms sand_layer;
uniform sampler2D sand_albedo : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float sand_tiling = 0.25;
uniform float sand_normal_strength = 0.6;

group_uniforms rock_layer;
uniform sampler2D stone_albedo : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 rock_color : source_color = vec3(0.66, 0.65, 0.62);
uniform vec3 rock_dark : source_color = vec3(0.42, 0.44, 0.48);
uniform float rock_tiling = 0.08;
uniform float rock_normal_strength = 0.8;

group_uniforms snow_layer;
uniform vec3 snow_color : source_color = vec3(0.93, 0.95, 1.0);
uniform vec3 snow_shade : source_color = vec3(0.72, 0.8, 0.95);

group_uniforms detail;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float detail_distance = 140.0; // Textures fade into the vertex colours beyond this (metres).

group_uniforms lighting;
uniform vec3 shadow_tint : source_color = vec3(0.42, 0.55, 0.78);
uniform vec3 light_tint : source_color = vec3(1.0, 0.96, 0.86);
uniform float terminator_softness = 0.35;
uniform float wrap = 0.35;

group_uniforms cloud_shadows;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_shadow_scale = 320.0;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.42;
uniform vec2 cloud_shadow_speed = vec2(0.004, 0.0015);
group_uniforms;

varying vec3 v_world;
varying vec4 v_weights;
varying float v_cloud;
varying vec3 v_base;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_weights = CUSTOM0;
	v_base = pow(COLOR.rgb, vec3(2.2)); // The vertex colour is sRGB.
	// Cloud shadow per vertex (soft and large: per-pixel sampling bought nothing but a texture read per pixel).
	vec2 axz = v_world.xz + hikari_world_origin.xz;
	v_cloud = 1.0 - smoothstep(1.0 - cloud_shadow_coverage, 1.0 - cloud_shadow_coverage + 0.1,
		textureLod(noise_map, axz / cloud_shadow_scale + TIME * cloud_shadow_speed, 0.0).r) * cloud_shadow_strength;
}

float blend_edge(float w, float n, float h) {
	return smoothstep(0.5 - edge_softness, 0.5 + edge_softness, w + (n - 0.5) * edge_noise + (h - 0.5) * 0.25);
}

void fragment() {
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 a = v_world + hikari_world_origin; // Absolute: the patterns stay put when the origin moves.
	float dist = length(VERTEX);
	// Fine detail (strokes, normal maps) only near the camera; far away the mipmapped colours are enough.
	float detail = 1.0 - smoothstep(detail_distance * 0.6, detail_distance, dist);
	// Edge noise for the layer borders: only where there is a layer besides grass (most of the ground has none).
	vec4 nz = vec4(0.5);
	if (max(max(v_weights.r, v_weights.g), max(v_weights.b, v_weights.a)) > 0.02) {
		nz = texture(noise_map, a.xz / 24.0);
	}

	// Grass colour (with its large soft variation, made by the world source) from the vertices.
	vec3 base = v_base;
	vec3 col = base * grass_brightness;
	if (detail > 0.0) {
		// Painted grass strokes up close.
		float strokes = texture(grass_strokes, a.xz * strokes_tiling).r;
		col *= 1.0 + (strokes - 0.45) * 0.9 * strokes_contrast * detail;
	}
	vec3 n_pert = vec3(0.0);

	// Earth: paths and forest floor, ragged edge through slightly worn grass.
	if (v_weights.r > 0.02) {
		vec3 da = texture(dirt_albedo, a.xz * dirt_tiling).rgb * dirt_tint;
		float wd = blend_edge(v_weights.r, nz.a, da.r);
		col = mix(col, mix(base * 0.95, da, 0.45), smoothstep(0.0, 0.5, wd) * 0.5);
		col = mix(col, da, wd);
		if (detail > 0.0) {
			vec2 nn = texture(ground_normal, a.xz * dirt_tiling).rg * 2.0 - 1.0;
			n_pert += vec3(nn.x, 0.0, nn.y) * dirt_normal_strength * wd * detail;
		}
	}
	// Sand.
	if (v_weights.b > 0.02) {
		vec3 sa = texture(sand_albedo, a.xz * sand_tiling).rgb;
		float ws = blend_edge(v_weights.b, nz.g, sa.r);
		col = mix(col, sa, ws);
		if (detail > 0.0) {
			vec2 nn = texture(ground_normal, a.xz * sand_tiling).ba * 2.0 - 1.0;
			n_pert += vec3(nn.x, 0.0, nn.y) * sand_normal_strength * ws * detail;
		}
	}
	// Rock on slopes: biplanar (the top plane and the steeper of the two side planes), 2 samples instead of 3.
	if (v_weights.g > 0.02) {
		vec3 tp = a * rock_tiling;
		bool side_x = abs(wn.x) > abs(wn.z);
		vec2 side_uv = side_x ? tp.zy : tp.xy;
		float side_w = pow(side_x ? abs(wn.x) : abs(wn.z), 4.0);
		float top_w = pow(abs(wn.y), 4.0);
		float sum_w = side_w + top_w + 1e-4;
		float s = (texture(stone_albedo, side_uv).r * side_w + texture(stone_albedo, tp.xz).r * top_w) / sum_w;
		vec3 rc = mix(rock_dark, rock_color, smoothstep(0.35, 0.75, s));
		float wr = blend_edge(v_weights.g, nz.b, s);
		col = mix(col, rc, wr);
		if (detail > 0.0) {
			vec3 tn = (texture(stone_normal, side_uv).rgb * side_w + texture(stone_normal, tp.xz).rgb * top_w) / sum_w * 2.0 - 1.0;
			n_pert += vec3(tn.x, 0.0, tn.y) * rock_normal_strength * wr * detail;
		}
	}
	// Snow on peaks, settling on the flatter parts.
	if (v_weights.a > 0.02) {
		float wsn = blend_edge(v_weights.a * smoothstep(0.55, 0.8, wn.y), nz.r, 0.5);
		col = mix(col, mix(snow_shade, snow_color, smoothstep(0.6, 1.0, wn.y)), wsn);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(wn + n_pert), 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = 1.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrapped = (ndl + wrap) / (1.0 + wrap);
	float lit = smoothstep(0.0, terminator_softness, wrapped) * ATTENUATION * v_cloud;
	vec3 tint = mix(shadow_tint, light_tint, lit);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * tint * mix(0.35, 1.0, lit);
}
