// =============================================================================
//  Terrain of the bench world (BenchWorld): painted grass strokes over the grass colour of the vertex, worn earth
//  (forest floor, patches), sand, triplanar rock on steep slopes and snow on peaks, with ragged noisy edges.
//  Weights come per vertex (CUSTOM0: earth, rock, sand, snow), the grass colour in COLOR, so every level of detail
//  of HikariWorld shades the same; the textures take over near the camera and fade to the vertex colour far away.
//  Anime light as in the reference project: soft terminator, cool shadows, warm light, drifting cloud shadows.
// =============================================================================
shader_type spatial;
render_mode cull_back, specular_disabled;

// Floating origin (HikariWorld): absolute position of the scene origin, so patterns do not jump when it moves.
global uniform vec3 hikari_world_origin;

group_uniforms grass_layer;
uniform sampler2D grass_strokes : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float strokes_tiling = 0.33;
uniform float strokes_contrast = 0.9;
uniform float grass_brightness = 1.0;
// Where the grass blades around the player end (BenchGrass sets it): from a distance the blades read lighter and
// yellower than the ground (their lit tips), so the ground takes that colour toward the edge and the edge vanishes.
uniform float grass_end = 36.0;
uniform vec3 grass_far_tint = vec3(1.1, 1.1, 0.93);
uniform float form_shading : hint_range(0.0, 1.0) = 0.28;
// Large painted patches of light and deep green over the meadows, seen where the grass blades do not cover the ground.
uniform float macro_patches : hint_range(0.0, 1.0) = 1.0;

group_uniforms earth_layer;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D ground_normal : filter_linear_mipmap, repeat_enable, hint_default_black; // RG earth, BA sand
uniform float dirt_tiling = 0.35;
uniform vec3 dirt_tint : source_color = vec3(1.0, 0.96, 0.9);
uniform float dirt_normal_strength = 0.8;
uniform float edge_noise = 0.45;
uniform float edge_softness = 0.12;

group_uniforms sand_layer;
uniform sampler2D sand_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform float sand_tiling = 0.25;
uniform float sand_normal_strength = 0.6;
// Under water the bottom shows through: ripples and glints fade with depth (a shallow bed full of identical ripples
// reads as tiling), and a large patch field breaks the ripples up everywhere.
uniform float water_level = 4.0;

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
varying float v_tile; // Which of two placements of each texture shows here (anti-tiling), from a slow noise.
varying float v_sand; // Sand share, for the sparkle in light().

group_uniforms sand_sparkle;
uniform float sparkle_strength : hint_range(0.0, 20.0) = 5.0;
uniform float sparkle_density : hint_range(0.0, 1.0) = 0.06; // Share of sand grains that can catch the sun.
uniform float sparkle_grain = 45.0; // Grains per metre.
uniform float sparkle_distance = 25.0;
group_uniforms;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_weights = CUSTOM0;
	v_base = pow(COLOR.rgb, vec3(2.2)); // The vertex colour is sRGB.
	// Cloud shadow per vertex (soft and large: per-pixel sampling bought nothing but a texture read per pixel).
	vec2 axz = v_world.xz + hikari_world_origin.xz;
	v_cloud = 1.0 - smoothstep(1.0 - cloud_shadow_coverage, 1.0 - cloud_shadow_coverage + 0.1,
		textureLod(noise_map, axz / cloud_shadow_scale + TIME * cloud_shadow_speed, 0.0).r) * cloud_shadow_strength;
	v_tile = smoothstep(0.4, 0.6, textureLod(noise_map, axz / 19.0, 0.0).a);
}

// Anti-tiling: the same texture in a second placement (rotated by 37 degrees, 0.71x the size, shifted), shown in
// patches by v_tile. Repeats no longer line up, near or far. Only where the patch mask is between the two does it read
// twice.
const mat2 TILE_ROT = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
vec2 tile_uv2(vec2 uv) {
	return TILE_ROT * uv * 0.71 + vec2(0.37, 0.21);
}

// (Godot wants one sampler setup per function argument: colour textures and grey data textures get one each.)
vec4 tex_tiled(sampler2D t, vec2 uv, float k) {
	if (k < 0.01) {
		return texture(t, uv);
	}
	if (k > 0.99) {
		return texture(t, tile_uv2(uv));
	}
	return mix(texture(t, uv), texture(t, tile_uv2(uv)), k);
}

float grey_tiled(sampler2D t, vec2 uv, float k) {
	if (k < 0.01) {
		return texture(t, uv).r;
	}
	if (k > 0.99) {
		return texture(t, tile_uv2(uv)).r;
	}
	return mix(texture(t, uv).r, texture(t, tile_uv2(uv)).r, k);
}

// A normal map sampled the same way; the second placement's vector is turned back by the rotation.
vec2 normal_tiled(sampler2D t, vec2 uv, float k, bool ba) {
	vec2 n1 = vec2(0.0);
	vec2 n2 = vec2(0.0);
	if (k < 0.99) {
		vec4 s1 = texture(t, uv);
		n1 = (ba ? s1.ba : s1.rg) * 2.0 - 1.0;
	}
	if (k > 0.01) {
		vec4 s2 = texture(t, tile_uv2(uv));
		n2 = transpose(TILE_ROT) * ((ba ? s2.ba : s2.rg) * 2.0 - 1.0);
	}
	return mix(n1, n2, k);
}

// Rock variants: stone_albedo holds three similar rocks in R, G, B; stone_normal holds two normal maps (RG, BA).
// Which variant shows is chosen by large world noise, so walls never repeat one tile.
vec3 rock_variant_weights(vec2 p) {
	vec3 m = texture(noise_map, p / 70.0 + vec2(0.71, 0.13)).rgb;
	vec3 w = smoothstep(vec3(0.3), vec3(0.7), m) + 0.04;
	w *= w;
	return w / (w.x + w.y + w.z);
}

vec2 rot_uv(vec2 uv) {
	return mat2(vec2(0.6, 0.8), vec2(-0.8, 0.6)) * uv * 0.71 + vec2(0.29, 0.53);
}

vec3 sparkle_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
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
	v_sand = 0.0;
	if (max(max(v_weights.r, v_weights.g), max(v_weights.b, v_weights.a)) > 0.02) {
		nz = texture(noise_map, a.xz / 24.0);
	}

	// Grass colour (with its large soft variation, made by the world source) from the vertices.
	vec3 base = v_base;
	if (macro_patches > 0.0) {
		float big = texture(noise_map, a.xz / 140.0 + vec2(0.17, 0.61)).r;
		float mid = texture(noise_map, a.xz / 37.0 + vec2(0.53, 0.29)).g;
		vec3 patch = mix(vec3(0.84, 0.93, 0.9), vec3(1.12, 1.08, 0.86), smoothstep(0.32, 0.68, big));
		patch *= 0.92 + mid * 0.16;
		base *= mix(vec3(1.0), patch, macro_patches);
	}
	vec3 col = base * grass_brightness;
	col *= mix(vec3(1.0), grass_far_tint, smoothstep(grass_end * 0.6, grass_end * 1.1, dist) * (1.0 - max(max(v_weights.r, v_weights.g), max(v_weights.b, v_weights.a))));
	if (detail > 0.0) {
		// Painted grass strokes up close.
		float strokes = grey_tiled(grass_strokes, a.xz * strokes_tiling, v_tile);
		col *= 1.0 + (strokes - 0.45) * 0.9 * strokes_contrast * detail;
	}
	vec3 n_pert = vec3(0.0);

	// Earth: paths and forest floor, ragged edge through slightly worn grass.
	if (v_weights.r > 0.02) {
		vec3 da = tex_tiled(dirt_albedo, a.xz * dirt_tiling, v_tile).rgb * dirt_tint;
		float wd = blend_edge(v_weights.r, nz.a, da.r);
		col = mix(col, mix(base * 0.95, da, 0.45), smoothstep(0.0, 0.5, wd) * 0.5);
		col = mix(col, da, wd);
		if (detail > 0.0) {
			vec2 nn = normal_tiled(ground_normal, a.xz * dirt_tiling, v_tile, false);
			n_pert += vec3(nn.x, 0.0, -nn.y) * dirt_normal_strength * wd * detail; // image up = -z (UV v runs down)
		}
	}
	// Sand.
	if (v_weights.b > 0.02) {
		vec3 sa = tex_tiled(sand_albedo, a.xz * sand_tiling, v_tile).rgb;
		float ws = blend_edge(v_weights.b, nz.g, sa.r);
		float depth = water_level - a.y;
		float wet = smoothstep(-0.4, 0.3, depth);
		float deep = smoothstep(0.2, 2.2, depth);
		v_sand = ws * (1.0 - smoothstep(sparkle_distance * 0.6, sparkle_distance, dist)) * (1.0 - wet);
		sa *= mix(1.0, 0.86, wet * (1.0 - deep));   // wet sand at the waterline
		col = mix(col, sa, ws);
		if (detail > 0.0) {
			float ripples = smoothstep(0.25, 0.75, texture(noise_map, a.xz / 34.0 + vec2(0.31, 0.77)).b) * 0.75 + 0.25;
			vec2 nn = normal_tiled(ground_normal, a.xz * sand_tiling, v_tile, true);
			n_pert += vec3(nn.x, 0.0, -nn.y) * sand_normal_strength * ws * detail * ripples * (1.0 - deep * 0.85);
		}
	}
	// Rock on slopes: biplanar (the top plane and the steeper of the two side planes), 2 samples instead of 3.
	if (v_weights.g > 0.02) {
		vec3 tp = a * rock_tiling;
		// Walls: projected from the side they face (with a proper tangent frame), the top from above.
		bool side_x = abs(wn.x) > abs(wn.z);
		float sgx = wn.x < 0.0 ? -1.0 : 1.0;
		float sgz = wn.z < 0.0 ? -1.0 : 1.0;
		vec2 side_uv = side_x ? vec2(-sgx * tp.z, -tp.y) : vec2(sgz * tp.x, -tp.y);
		vec3 side_t = side_x ? vec3(0.0, 0.0, -sgx) : vec3(sgz, 0.0, 0.0);
		float side_w = pow(side_x ? abs(wn.x) : abs(wn.z), 4.0);
		// The other side plane, blended in where the wall turns through 45 degrees (no seam where they switch).
		vec2 side2_uv = side_x ? vec2(sgz * tp.x, -tp.y) : vec2(-sgx * tp.z, -tp.y);
		vec3 side2_t = side_x ? vec3(sgz, 0.0, 0.0) : vec3(0.0, 0.0, -sgx);
		float side2_w = pow(side_x ? abs(wn.z) : abs(wn.x), 4.0);
		float k2 = smoothstep(0.05, 1.0, side2_w / max(side_w, 1e-4)) * 0.5;
		float top_w = pow(abs(wn.y), 4.0);
		float sum_w = side_w + top_w + 1e-4;
		vec3 rw = rock_variant_weights(a.xz + a.yy * 0.5);
		// two placements of the same pack (second one turned and scaled), mixed by noise: no visible tile grid from the air
		float m2 = smoothstep(0.35, 0.65, nz.b * 0.5 + texture(noise_map, a.xz / 23.0 + a.yy / 31.0).g * 0.5);
		vec3 sv = mix(texture(stone_albedo, side_uv).rgb, texture(stone_albedo, rot_uv(side_uv)).rgb, m2);
		if (k2 > 0.0) {
			sv = mix(sv, mix(texture(stone_albedo, side2_uv).rgb, texture(stone_albedo, rot_uv(side2_uv)).rgb, m2), k2);
		}
		float s_side = dot(sv, rw);
		float s_top = dot(mix(texture(stone_albedo, tp.xz).rgb, texture(stone_albedo, tile_uv2(tp.xz)).rgb, step(0.5, v_tile)), rw);
		float s = (s_side * side_w + s_top * top_w) / sum_w;
		// the same rock ~3.7x finer on the walls up close (no blurry giant tiles next to the camera)
		float dfade = (1.0 - smoothstep(20.0, 40.0, dist)) * side_w / sum_w;
		vec2 dside = side_uv * 3.7 + vec2(0.37, 0.61);
		if (dfade > 0.01) {
			s = mix(s, s + (dot(texture(stone_albedo, dside).rgb, rw) - 0.5) * 0.9, dfade * 0.45);
		}
		// broad light/dark bands across big walls, like weathering
		s = clamp(s + (texture(noise_map, vec2(a.x + a.z, a.y * 2.5) / 55.0).r - 0.5) * 0.22, 0.0, 1.0);
		vec3 rc = mix(rock_dark, rock_color, smoothstep(0.35, 0.75, s));
		float wr = blend_edge(v_weights.g, nz.b, s);
		col = mix(col, rc, wr);
		if (detail > 0.0) {
			vec4 nsd = texture(stone_normal, side_uv);
			vec4 ntp = texture(stone_normal, tp.xz);
			vec2 ts = mix(nsd.rg, nsd.ba, rw.y) * 2.0 - 1.0;
			vec2 tt = mix(ntp.rg, ntp.ba, rw.y) * 2.0 - 1.0;
			vec3 side_n = side_t * ts.x + vec3(0.0, 1.0, 0.0) * ts.y;
			if (k2 > 0.0) {
				vec4 nsd2 = texture(stone_normal, side2_uv);
				vec2 ts2 = mix(nsd2.rg, nsd2.ba, rw.y) * 2.0 - 1.0;
				side_n = mix(side_n, side2_t * ts2.x + vec3(0.0, 1.0, 0.0) * ts2.y, k2);
			}
			vec3 tn = side_n * side_w + vec3(tt.x, 0.0, -tt.y) * top_w;
			if (dfade > 0.01) {
				vec4 nd = texture(stone_normal, dside);
				vec2 td = mix(nd.rg, nd.ba, rw.y) * 2.0 - 1.0;
				tn += (side_t * td.x + vec3(0.0, 1.0, 0.0) * td.y) * dfade * 0.45 * sum_w;
			}
			n_pert += tn / sum_w * rock_normal_strength * wr * detail;
		}
	}
	// Under water no grass shows: the bed turns to pale silt (a grass-green bed made the shallows neon green).
	float submerged = smoothstep(water_level - 0.05, water_level - 0.6, a.y) * (1.0 - v_weights.g);
	if (submerged > 0.0) {
		vec3 silt = vec3(0.62, 0.57, 0.42) * (0.9 + nz.r * 0.2);
		col = mix(col, mix(silt, col, v_weights.b * 0.6), submerged);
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
	// Soft form shading inside the light, so hills read by their slopes as in a painting (the toon step alone leaves
	// a whole sunlit hill one flat colour).
	float form = mix(1.0 - form_shading, 1.0, smoothstep(0.1, 0.9, ndl));
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * tint * mix(0.35, form, lit);
	if (v_sand > 0.01) {
		// Sand glints: a few grains, each a tiny mirror tilted its own way, flash when they reflect the sun to the eye.
		vec2 cell = floor((v_world.xz + hikari_world_origin.xz) * sparkle_grain);
		vec3 h = sparkle_hash(cell);
		if (h.z < sparkle_density) {
			vec3 grain_n = normalize((VIEW_MATRIX * vec4(h.x - 0.5, 1.0, h.y - 0.5, 0.0)).xyz);
			float flash = pow(max(dot(reflect(-LIGHT, grain_n), VIEW), 0.0), 80.0);
			DIFFUSE_LIGHT += LIGHT_COLOR * flash * sparkle_strength * v_sand * ATTENUATION;
		}
	}
}
