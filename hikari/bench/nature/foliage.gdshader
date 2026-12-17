// =============================================================================
//  Stylized Foliage v3 — anime open-world tree leaves.
//  Mesh (MeshFactory._leaf_insert): fixed leaf inserts, each a leaf-spray card folded along its twig, growing out
//  of the clumps (no camera-facing). Texture channels (own "LSAB"-like layout, tools/gen_leaf_lsab.py):
//    R leaf detail (per-leaf tone, darker petiole, lighter tip and half, midrib/edge lines)
//    G per-leaf random (colour variation between leaves)   B twig mask   A alpha
//  Light: NORMAL is the crown's spherical proxy normal, so the whole crown is lit as one form (banded light /
//  cool shadow, light top), the texture only adds the leaves' own detail; backlit edges glow (SSS).
//  COLOR: r height in the crown, g depth inside, b random, a 1 on inserts / 0 on the solid clump cores.
// =============================================================================
shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Floating origin (HikariWorld): absolute position of the scene origin, so patterns do not jump when it moves.
global uniform vec3 hikari_world_origin;

group_uniforms texture_group;
uniform sampler2D leaf_texture : filter_linear_mipmap_anisotropic, repeat_disable;  // data channels, linear
// Each leaf's own relief (folded along the midrib, tip curling, petals cupped): added on top of the crown's normal,
// so every leaf catches the light a little differently while the crown is still lit as one form.
uniform sampler2D leaf_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float leaf_normal_strength : hint_range(0.0, 1.5) = 0.55;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.45;
uniform float card_scale : hint_range(0.2, 3.0) = 1.0;

group_uniforms colors;
uniform vec3 leaf_dark : source_color = vec3(0.10, 0.34, 0.24);
uniform vec3 leaf_mid : source_color = vec3(0.24, 0.56, 0.30);
uniform vec3 leaf_light : source_color = vec3(0.58, 0.80, 0.36);
uniform float gradient_bias : hint_range(-1.0, 1.0) = 0.0;
uniform float hue_variation : hint_range(0.0, 1.0) = 0.2;
uniform float texture_detail : hint_range(0.0, 1.5) = 0.75;    // how much of the leaves' own drawing shows
uniform float leaf_variation : hint_range(0.0, 1.0) = 0.22;    // per-leaf tone/hue spread (texture G)
uniform vec3 twig_color : source_color = vec3(0.32, 0.24, 0.18);

group_uniforms wind;
uniform vec2 wind_direction = vec2(1.0, 0.3);
uniform float sway_strength : hint_range(0.0, 1.0) = 0.10;
uniform float sway_speed : hint_range(0.0, 5.0) = 0.9;
uniform float flutter_strength : hint_range(0.0, 0.3) = 0.05;
uniform float tree_height = 8.0;

group_uniforms lighting;
uniform vec3 shadow_tint : source_color = vec3(0.40, 0.52, 0.80);
uniform float shadow_level : hint_range(0.0, 1.0) = 0.55;
uniform float self_shadow : hint_range(0.0, 1.0) = 0.1;     // вес карты теней на кроне
uniform float wrap : hint_range(0.0, 1.0) = 0.3;
uniform float terminator_softness : hint_range(0.01, 1.0) = 0.28;
uniform vec3 subsurface_color : source_color = vec3(1.0, 0.92, 0.45);
uniform float subsurface_strength : hint_range(0.0, 4.0) = 1.4;
uniform vec3 rim_color : source_color = vec3(0.85, 1.0, 0.75);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.15;
uniform float light_saturation : hint_range(0.0, 1.0) = 0.55;

group_uniforms ambient_occlusion;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.6;

group_uniforms lod;
uniform float lod_end : hint_range(0.0, 1000.0) = 90.0;
uniform float lod_fade : hint_range(0.1, 50.0) = 10.0;
uniform bool capture_mode = false;

group_uniforms noise_group;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable, hint_default_black;
group_uniforms cloud_shadows;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_shadow_scale : hint_range(10.0, 2000.0) = 320.0;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.42;
uniform vec2 cloud_shadow_speed = vec2(0.004, 0.0015);
group_uniforms;

varying float v_fade;
varying float v_inst;
varying vec3 v_nw;       // нормаль прокси-формы, world
varying float v_cloud;
varying vec2 v_wxz;
varying float v_core;     // 1 — сплошное ядро пучка
varying vec3 v_local;     // position in the tree (stable pattern on the solid cores)

float dither(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	v_wxz = origin.xz;
	float sc = length(MODEL_MATRIX[0].xyz);
	// камера (или солнце в проходе теней): оси в пространстве меша
	vec3 cam_r = (vec4(INV_VIEW_MATRIX[0].xyz, 0.0) * MODEL_MATRIX).xyz / max(sc * sc, 1e-4) * sc;
	vec3 cam_u = (vec4(INV_VIEW_MATRIX[1].xyz, 0.0) * MODEL_MATRIX).xyz / max(sc * sc, 1e-4) * sc;
	vec2 corner = UV2 * card_scale;
	v_core = 1.0 - step(0.5, COLOR.a); // Solid clump core (COLOR.a 0); cards are 1 (fixed or billboard).
	v_local = VERTEX;
	// ветер: качание дерева + трепет карточек
	float h = clamp(VERTEX.y / tree_height, 0.0, 1.5);
	vec2 wd = normalize(wind_direction + vec2(1e-4));
	float ph = dot(origin.xz + hikari_world_origin.xz, vec2(0.13, 0.17));
	// Gusts: the grass's gust noise scrolling with the wind (one wind for the grass, trees and bushes).
	float gust = textureLod(noise_map, (origin.xz + hikari_world_origin.xz) * 0.02 - wd * TIME * 0.04, 0.0).r;
	float sway = sin(TIME * sway_speed + ph) * 0.6 + sin(TIME * sway_speed * 2.3 + ph * 1.7) * 0.25;
	sway = sway * (0.45 + gust * 1.1) + gust * 0.6;   // leans with the gust, swings harder in it
	vec3 offs = vec3(wd.x, 0.0, wd.y) * sway * sway_strength * h * h;
	offs += NORMAL * sin(TIME * (4.0 + gust * 3.0) + COLOR.b * 30.0 + ph) * flutter_strength * (0.6 + gust) * (1.0 - UV.y) * 1.6;
	VERTEX += cam_r * corner.x + cam_u * corner.y + (vec4(offs, 0.0) * MODEL_MATRIX).xyz / max(sc * sc, 1e-4);
	v_nw = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float dist = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, origin);
	v_fade = capture_mode ? 1.0 : 1.0 - smoothstep(lod_end - lod_fade, lod_end, dist);
	v_inst = INSTANCE_CUSTOM.r;
	VERTEX *= step(0.001, v_fade);   // полностью исчезнувшие — вырожденные треугольники (без растеризации)
	// Cloud shadow per vertex (soft and large: per-pixel sampling bought nothing but a texture read per pixel).
	v_cloud = 1.0 - smoothstep(1.0 - cloud_shadow_coverage, 1.0 - cloud_shadow_coverage + 0.1,
		textureLod(noise_map, (v_wxz + hikari_world_origin.xz) / cloud_shadow_scale + TIME * cloud_shadow_speed, 0.0).r) * cloud_shadow_strength;
}

void fragment() {
	vec4 tex = texture(leaf_texture, UV);
	// Solid clump core: the leaf drawing projected across it, so it reads as dense leaves deep in the crown.
	// (the texture does not repeat: wrapped by hand, with the real gradients so the mip level stays right)
	vec2 cuv = v_local.xz * 0.7 + v_local.yy * vec2(0.45, -0.3) + v_inst * 7.0;
	vec4 leaves = textureGrad(leaf_texture, fract(cuv), dFdx(cuv), dFdy(cuv));
	vec4 core = vec4(mix(0.22, leaves.r * 0.8, leaves.a), leaves.g, 0.0, 1.0);
	tex = mix(tex, core, v_core);
	if (v_fade < dither(FRAGCOORD.xy)) {
		discard;
	}
	// Crown tone: the top and outside lighter (the crown as one form), the leaves' own drawing on top of it.
	float g = clamp(0.32 + v_nw.y * 0.34 + COLOR.r * 0.24 + gradient_bias, 0.0, 1.0);
	g = clamp(g + (tex.r - 0.62) * texture_detail * 0.7, 0.0, 1.0);
	vec3 col = g < 0.5 ? mix(leaf_dark, leaf_mid, g * 2.0) : mix(leaf_mid, leaf_light, g * 2.0 - 1.0);
	// Leaf by leaf a little lighter / darker, a touch warmer or cooler: separate leaves, not one green patch.
	float lv = tex.g - 0.5;
	col *= 1.0 + lv * leaf_variation;
	col = mix(col, col * vec3(1.06, 1.02, 0.9), max(lv, 0.0) * leaf_variation * 2.0);
	col *= 1.0 + (v_inst - 0.5) * hue_variation;
	col *= 1.0 - ao_strength * COLOR.g * 0.5;
	col = mix(col, twig_color * (0.7 + 0.6 * g), tex.b * (1.0 - v_core));
	// Inserts seen edge-on would smear into streaks: they thin out at grazing angles (the card's own facing from the
	// screen-space derivatives; the light uses the crown's normal).
	vec3 card_n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	float facing = abs(dot(card_n, normalize(VIEW)));
	ALPHA = tex.a * mix(smoothstep(0.1, 0.36, facing), 1.0, v_core);
	ALPHA_SCISSOR_THRESHOLD = alpha_cutoff;
	vec3 nv = normalize((VIEW_MATRIX * vec4(v_nw, 0.0)).xyz);   // the crown's normal on both sides of the card
	if (leaf_normal_strength > 0.0 && v_core < 0.5) {
		// tangent frame of the card from screen derivatives (the mesh has no tangents)
		vec3 dp1 = dFdx(VERTEX);
		vec3 dp2 = dFdy(VERTEX);
		vec2 duv1 = dFdx(UV);
		vec2 duv2 = dFdy(UV);
		vec3 dp2perp = cross(dp2, card_n);
		vec3 dp1perp = cross(card_n, dp1);
		vec3 t = dp2perp * duv1.x + dp1perp * duv2.x;
		vec3 b = dp2perp * duv1.y + dp1perp * duv2.y;
		float inv = inversesqrt(max(max(dot(t, t), dot(b, b)), 1e-12));
		vec2 tn = texture(leaf_normal, UV).xy * 2.0 - 1.0;
		nv = normalize(nv + (t * tn.x - b * tn.y) * inv * leaf_normal_strength);   // image up = -v
	}
	NORMAL = nv;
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
		// Coloured light (sunset, moon) tints the leaves only partly: crowns keep their own colour instead of turning
		// acid orange or violet (as the characters' light).
		vec3 lc = mix(vec3(dot(LIGHT_COLOR, vec3(0.2126, 0.7152, 0.0722))), LIGHT_COLOR, light_saturation);
		float ndl = dot(NORMAL, LIGHT);
		// самозатенение карточек смягчено (в проходе теней они повёрнуты к солнцу -> полосы);
		// форму задаёт свет прокси-нормали, тень от соседей — только «пятнами»
		float att = mix(1.0, ATTENUATION, self_shadow);
		float lit = smoothstep(0.0, terminator_softness, (ndl + wrap) / (1.0 + wrap)) * att * v_cloud;
		DIFFUSE_LIGHT += lc / PI * mix(shadow_tint * shadow_level, vec3(1.0), lit);
		// контровое солнце: светится кромка кроны (где нормаль смотрит вбок от камеры)
		float back = pow(clamp(-dot(VIEW, LIGHT), 0.0, 1.0), 2.0);
		float edge = smoothstep(0.35, 0.95, 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0));
		// Light shining through leaves: a sun effect (moonlight is too weak to glow through them).
		DIFFUSE_LIGHT += lc / PI * smoothstep(0.35, 0.9, dot(LIGHT_COLOR, vec3(0.2126, 0.7152, 0.0722))) * subsurface_color * back * (0.1 + edge * 2.2) * subsurface_strength * v_cloud;
		// Bright rim along the crown's silhouette, from the light itself (so it does not glow at night).
		float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		DIFFUSE_LIGHT += lc * rim_color * rim * rim_strength;
	}
}
