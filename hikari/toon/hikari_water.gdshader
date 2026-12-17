// Hikari water: clean water in the spirit of Genshin and similar games: physically based, stylized in color only.
//
// - Waves: a looping FFT animation of a pond surface (water/waves_anim.png, hikari/tools/gen_water_tex.py),
//   evolved with the real dispersion of water waves in all directions: the surface lives but does not drift.
//   Two scales with unrelated sizes and time offsets plus a large static variation: nothing repeats on screen.
// - Body: refraction of the bottom, light absorbed along the path (clear turquoise shallows, deep blue depths),
//   light scattered in the water lit by the sun and the sky. Caustics from the same wave animation, only on lit,
//   flat bottoms.
// - Reflection: the sky from the environment with the Fresnel of water, objects by tracing the mirror ray of the
//   water plane through the opaque depth (stable, no noise), then rippled by the waves like a planar reflection.
// - Sun: a soft glint for the sheen of the sun path, plus glitter: discrete facets on a grid that adapts to the
//   screen (always a few pixels), each tilting randomly in time; a facet that mirrors the sun lights up as a crisp
//   point, the biggest ones with a star. Their count follows the wave slopes, so they gather into the glitter path.
//   They are bright enough for glow to dazzle.
// - Foam: a crisp thin line where water meets the shore or objects, and thin broken lines running toward the
//   shore, both anti-aliased, not blurred.
//
// HikariWater (hikari_water.gd) sets the cost per platform; the look is tuned with the uniforms below.
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque;

uniform sampler2DArray waves_anim : filter_linear_mipmap_anisotropic, repeat_enable;
// The same animation for caustics on the bottom, without anisotropic filtering (cheaper, not needed there).
uniform sampler2DArray waves_anim_plain : filter_linear_mipmap, repeat_enable;
uniform sampler2D waves_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

// Must match water/waves_anim.txt.
const float ANIM_TILE = 4.0;
const float ANIM_LOOP = 6.4;
const float ANIM_FRAMES = 64.0;

group_uniforms waves;
uniform float wave_strength : hint_range(0.0, 1.0) = 0.22; // Slope of the steeper waves.
uniform float wave_scale : hint_range(0.2, 5.0) = 1.7; // Wavelength multiplier.
uniform float wave_speed : hint_range(0.0, 2.0) = 0.58; // 1 = physical speed for these wavelengths.
uniform vec2 flow = vec2(0.0); // Drift in m/s, for rivers only; lakes and ponds keep 0.
// Added to the world position of the patterns (waves, glitter, caustics): with a floating origin (HikariWorld), the
// absolute position of the scene origin, so the water does not jump when the origin moves. 0 elsewhere.
uniform vec2 pattern_offset = vec2(0.0);

group_uniforms color;
uniform vec3 absorption = vec3(0.42, 0.075, 0.055); // Per meter of path; red goes first: turquoise shallows.
uniform vec3 scatter_color : source_color = vec3(0.04, 0.27, 0.42); // Light scattered by the water body.
uniform float refraction : hint_range(0.0, 0.2) = 0.035;

group_uniforms caustics;
uniform float caustic_strength : hint_range(0.0, 4.0) = 1.5;
uniform float caustic_scale = 1.7; // Larger: bigger caustic cells.

group_uniforms sun;
uniform float glint_strength : hint_range(0.0, 4.0) = 1.4;
uniform float glint_roughness : hint_range(0.01, 0.5) = 0.16;
uniform float glitter_strength : hint_range(0.0, 300.0) = 40.0;
uniform float glitter_cell = 0.14; // Meters, near the camera; the grid grows to stay a few pixels per facet.
uniform float glitter_spread : hint_range(0.0, 0.6) = 0.2; // How far facets tilt: the width of the glitter path.
uniform float glitter_cone : hint_range(0.001, 0.05) = 0.016; // Smaller: fewer, sharper glitter points.
uniform float glitter_star : hint_range(0.0, 1.0) = 0.15;
// The sun path: glints and glitter only in a column toward the sun (as in Genshin), narrow across, long along the view.
uniform float sun_path_width : hint_range(0.01, 0.5) = 0.11;  // Radians across (azimuth).
uniform float sun_path_length : hint_range(0.05, 1.5) = 0.5;  // Radians along (elevation of the mirrored ray).

group_uniforms foam;
uniform float foam_strength : hint_range(0.0, 1.0) = 0.6;
uniform float foam_edge_width : hint_range(0.0, 0.2) = 0.02; // Water depth (m) of the contact line.
uniform float foam_lines_distance : hint_range(0.0, 2.0) = 0.45; // Water depth (m) where lines start.
uniform float foam_lines_speed : hint_range(0.0, 2.0) = 0.18;
uniform vec3 foam_color : source_color = vec3(0.93, 0.97, 0.98);

group_uniforms reflection;
uniform int ssr_steps : hint_range(0, 64) = 24;
uniform int ssr_refine_steps : hint_range(0, 10) = 6;
uniform float ssr_max_distance = 45.0;
uniform float reflection_fade_start = 22.0; // Meters from the camera: object reflections fade out from here...
uniform float reflection_fade_end = 65.0;   // ...to here; farther water shows only the sky (no long smears).
uniform float missing_bottom_depth = 3.5;   // Path (m) used where the bottom is not drawn yet (a chunk still loading).
uniform float reflection_distortion : hint_range(0.0, 0.3) = 0.12;
uniform float ssr_min_fresnel : hint_range(0.0, 0.2) = 0.03; // Below this the traced reflection is invisible: skipped.
uniform float sky_reflection_waves : hint_range(0.0, 1.0) = 0.8; // How much the waves bend the sky reflection.
uniform bool fine_detail = true; // Second wave scale, colored caustic fringe, glitter stars (off on low-end).
uniform int debug_view = 0; // 1: reflection hits, 2: glitter facets, 3: water depth, 4: caustics, 5: foam.

varying vec3 v_normal;
varying float v_glint_roughness;
varying vec3 v_up;
varying vec3 v_glitter_n0;
varying float v_glitter_m0;
varying vec3 v_glitter_n1;
varying float v_glitter_m1;
varying float v_foam;

vec2 rotate(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

vec4 anim(vec2 uv, float time) {
	float f = fract(time / ANIM_LOOP) * ANIM_FRAMES;
	float f0 = floor(f);
	vec4 a = texture(waves_anim, vec3(uv, f0));
	vec4 b = texture(waves_anim, vec3(uv, mod(f0 + 1.0, ANIM_FRAMES)));
	return mix(a, b, f - f0);
}

float anim_caustic(vec2 uv, float time) {
	float f = fract(time / ANIM_LOOP) * ANIM_FRAMES;
	float f0 = floor(f);
	float a = texture(waves_anim_plain, vec3(uv, f0)).b;
	float b = texture(waves_anim_plain, vec3(uv, mod(f0 + 1.0, ANIM_FRAMES))).b;
	return mix(a, b, f - f0);
}

vec3 view_from_depth(vec2 uv, float depth, mat4 inv_projection) {
	vec4 v = inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return v.xyz / v.w;
}

// View-space depth only (two rows of the inverse projection instead of the whole matrix).
float view_z(vec2 uv, float depth, mat4 inv_projection) {
	vec4 ndc = vec4(uv * 2.0 - 1.0, depth, 1.0);
	return dot(vec4(inv_projection[0][2], inv_projection[1][2], inv_projection[2][2], inv_projection[3][2]), ndc) / dot(vec4(inv_projection[0][3], inv_projection[1][3], inv_projection[2][3], inv_projection[3][3]), ndc);
}

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

// One glitter grid level: returns the facet normal (world) and the facet's visible mask.
void glitter_level(vec2 p, float cell, float seed, vec2 slope, float time, bool stars, out vec3 facet, out float mask) {
	vec2 q = rotate(p, seed * 2.4) / cell + seed * 17.0;
	vec2 id = floor(q);
	vec2 local = fract(q) - 0.5;
	vec3 r = hash3(id + seed * 31.7);
	// Each facet re-tilts every 0.35-0.9 s, fading in and out so it twinkles instead of popping.
	float period = mix(0.35, 0.9, r.z);
	float phase = time / period + r.x;
	float epoch = floor(phase);
	float envelope = sin(3.14159 * fract(phase));
	vec3 tilt = hash3(id * 1.37 + epoch * 7.13 + seed);
	vec2 s = slope + (tilt.xy * 2.0 - 1.0) * glitter_spread;
	facet = normalize(vec3(-s.x, 1.0, -s.y));
	vec2 center = (r.xy - 0.5) * 0.45;
	vec2 d = local - center;
	float aa = max(fwidth(q.x), 1e-4);
	float radius = mix(0.07, 0.17, tilt.z);
	float point = 1.0 - smoothstep(radius * 0.25, radius + aa, length(d)); // soft blob, not a hard dot
	float star = 0.0;
	if (stars) {
		// Thin cross for the facets that are large on screen (more than ~12 pixels per cell).
		float arm = aa * 0.9;
		float len = 0.48 * tilt.z;
		star = (max(0.0, 1.0 - abs(d.y) / arm) * max(0.0, 1.0 - abs(d.x) / len) + max(0.0, 1.0 - abs(d.x) / arm) * max(0.0, 1.0 - abs(d.y) / len)) * 0.6;
		star *= glitter_star * (1.0 - smoothstep(0.06, 0.1, aa));
	}
	mask = max(point, star) * envelope * envelope;
}

void fragment() {
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	vec2 p = world.xz + pattern_offset - flow * TIME;
	float dist = length(VERTEX);

	// Waves.
	vec4 macro = texture(waves_detail, p / 70.0);
	float roughness_patch = mix(0.65, 1.35, macro.b); // Calmer and rougher patches.
	vec4 w1 = anim(p / (ANIM_TILE * wave_scale), t);
	vec2 slope = (w1.rg * 2.0 - 1.0);
	float height = w1.a;
	if (fine_detail) {
		// Second scale, 0.37x: time runs 1/sqrt(0.37) faster, as dispersion would have it.
		vec4 w2 = anim(rotate(p, 2.1) / (ANIM_TILE * 0.37 * wave_scale) + 0.31, t * 1.64 + 2.3);
		float near = 1.0 - smoothstep(20.0, 60.0, dist);
		slope = slope * 0.85 + rotate(w2.rg * 2.0 - 1.0, -2.1) * 0.25 * near;
		height = mix(height, w2.a, 0.35);
	}
	slope = slope * wave_strength * roughness_patch + (macro.rg * 2.0 - 1.0) * 0.015;
	// Far water calms down to a smooth glossy surface (as in Genshin: from afar it mirrors the sky softly).
	slope *= mix(1.0, 0.45, smoothstep(30.0, 250.0, dist));
	vec3 normal_world = normalize(vec3(-slope.x, 1.0, -slope.y));
	vec3 normal_view = normalize((VIEW_MATRIX * vec4(normal_world, 0.0)).xyz);
	v_normal = normal_view;
	vec3 up_view = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	v_up = up_view;
	// The environment reflects the sky along NORMAL. Facets whose reflection would dip below the horizon (they would
	// pick the dark ground of the sky as specks; in reality they see more water) are bent back toward flat.
	vec3 sky_normal = normalize(mix(up_view, normal_view, sky_reflection_waves));
	float below = smoothstep(0.12, -0.04, dot(reflect(normalize(VERTEX), sky_normal), up_view));
	NORMAL = normalize(mix(sky_normal, up_view, below));

	vec2 slope_footprint = fwidth(slope);
	v_glint_roughness = sqrt(glint_roughness * glint_roughness + 1.5 * dot(slope_footprint, slope_footprint));

	// Glitter: grid level chosen so a cell covers about 6 pixels, blended between two levels.
	float meters_per_pixel = max(length(fwidth(p)), 1e-5);
	float level = max(log2(meters_per_pixel * 6.0 / glitter_cell), 0.0);
	float level0 = floor(level);
	float level_blend = level - level0;
	float m0;
	float m1;
	vec3 n0;
	vec3 n1;
	if (fine_detail) {
		glitter_level(p, glitter_cell * exp2(level0), level0 + 1.0, slope, TIME, true, n0, m0);
		glitter_level(p, glitter_cell * exp2(level0 + 1.0), level0 + 2.0, slope, TIME, true, n1, m1);
		m0 *= 1.0 - level_blend;
		m1 *= level_blend;
	} else {
		// Low-end: the nearest level only (the change of grid size between rings of distance is hidden by the
		// twinkling).
		float nearest = floor(level + 0.5);
		glitter_level(p, glitter_cell * exp2(nearest), nearest + 1.0, slope, TIME, false, n0, m0);
		n1 = n0;
		m1 = 0.0;
	}
	v_glitter_n0 = normalize((VIEW_MATRIX * vec4(n0, 0.0)).xyz);
	v_glitter_n1 = normalize((VIEW_MATRIX * vec4(n1, 0.0)).xyz);
	v_glitter_m0 = m0;
	v_glitter_m1 = m1;

	// What is under the surface.
	float depth_raw = texture(depth_tex, SCREEN_UV).r;
	vec3 bottom = view_from_depth(SCREEN_UV, depth_raw, INV_PROJECTION_MATRIX);
	float thickness = max(VERTEX.z - bottom.z, 0.0);
	vec3 ground_world = (INV_VIEW_MATRIX * vec4(bottom, 1.0)).xyz;
	float ground_depth = max(world.y - ground_world.y, 0.0); // Vertical depth, unrefracted (for foam).

	vec2 refract_uv = SCREEN_UV + normal_view.xz * vec2(1.0, -1.0) * refraction * clamp(thickness, 0.0, 1.5) / (1.0 + dist * 0.06);
	float refract_depth = texture(depth_tex, refract_uv).r;
	vec3 refract_bottom = view_from_depth(refract_uv, refract_depth, INV_PROJECTION_MATRIX);
	if (refract_bottom.z > VERTEX.z) {
		refract_uv = SCREEN_UV;
		refract_bottom = bottom;
		refract_depth = depth_raw;
	}
	vec3 under = textureLod(screen_tex, refract_uv, 0.0).rgb;
	vec3 bottom_world = (INV_VIEW_MATRIX * vec4(refract_bottom, 1.0)).xyz;
	float water_depth = max(world.y - bottom_world.y, 0.0);
	// No bottom behind the water (sky in the depth): a terrain chunk is still loading, or the view goes past the
	// loaded world. Near: a moderate depth (no dark squares popping in and out while chunks load); far: deep.
	float path = refract_depth <= 0.0 ? mix(missing_bottom_depth, 1000.0, smoothstep(300.0, 900.0, dist)) : length(refract_bottom - VERTEX);

	// Caustics, from the same animation (two placements so the tile never shows), on flat lit bottoms.
	vec3 ground_normal = normalize(cross(dFdy(ground_world), dFdx(ground_world)));
	float ground_flat = smoothstep(0.55, 0.9, abs(ground_normal.y));
	float under_luma = dot(under, vec3(0.2126, 0.7152, 0.0722));
	float caustic_amount = caustic_strength * smoothstep(0.02, 0.25, water_depth) * exp(-water_depth * 0.5) * smoothstep(0.05, 0.3, under_luma) * ground_flat * (1.0 - smoothstep(30.0, 70.0, dist));
	vec3 caustic = vec3(0.0);
	if (caustic_amount > 0.002) { // Deep, shadowed or far bottoms skip the texture reads.
		vec2 cp = (bottom_world.xz + pattern_offset) / (ANIM_TILE * caustic_scale);
		if (fine_detail) {
			// Slight dispersion: the colors focus at slightly different places.
			vec2 shift = vec2(0.0035, 0.0);
			caustic = vec3(anim_caustic(cp + shift, t), anim_caustic(cp, t), anim_caustic(cp - shift, t));
			caustic = caustic * 0.8 + vec3(anim_caustic(rotate(cp, 1.3) * 1.43 + 0.5, t * 1.2 + 3.1)) * 0.45;
		} else {
			caustic = vec3(anim_caustic(cp, t));
		}
	}
	under *= 1.0 + caustic * caustic_amount;

	// Foam: crisp contact line plus thin lines running toward the shore, broken into pieces. Widths follow the
	// pixel footprint so edges stay sharp but never alias.
	vec4 foam_noise_sample = texture(waves_detail, p / 3.7);
	float breakup = foam_noise_sample.b * 0.6 + height * 0.4;
	float depth_aa = max(fwidth(ground_depth), 1e-4);
	float edge_width = foam_edge_width * mix(0.55, 1.45, breakup);
	float edge = 1.0 - smoothstep(edge_width - depth_aa, edge_width + depth_aa, ground_depth);
	float u = ground_depth / max(foam_lines_distance, 1e-3);
	float phase = u * 2.0 + TIME * foam_lines_speed + breakup * 0.5;
	float line_coord = fract(phase);
	float u_aa = max(fwidth(phase), 1e-4);
	// Short pieces that taper to nothing at their ends (width follows a second, finer noise), thinner as they
	// come from deeper water.
	float pieces = smoothstep(0.46, 0.66, breakup * 0.55 + texture(waves_detail, rotate(p, 0.9) / 1.3).b * 0.45 + 0.12 * sin(floor(phase) * 12.9898));
	float line_width = mix(0.15, 0.05, u) * pieces;
	float line = smoothstep(0.0, u_aa, line_coord) * (1.0 - smoothstep(line_width - u_aa, line_width + u_aa, line_coord)) * step(u_aa * 0.5, line_width);
	line *= (1.0 - smoothstep(0.55, 1.0, u)) * smoothstep(0.0, 0.08, u);
	float foam = max(edge, line * 0.7) * foam_strength * (1.0 - smoothstep(30.0, 60.0, dist));
	v_foam = foam;

	vec3 transmittance = exp(-absorption * path);
	float n_dot_v = clamp(dot(normal_view, normalize(-VERTEX)), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - n_dot_v, 5.0);

	// Reflection of objects: the mirror ray of the flat water plane traced through the opaque depth. One ray per
	// plane point, so neighbors agree (no noise); the waves then ripple the result.
	vec3 ray = reflect(normalize(VERTEX), up_view);
	float hit = 0.0;
	vec3 reflected = vec3(0.0);
	float reflection_near = 1.0 - smoothstep(reflection_fade_start, reflection_fade_end, dist);
	if (ssr_steps > 0 && fresnel > ssr_min_fresnel && reflection_near > 0.0) {
		// The ray is a straight line in clip space too: clip(d) = c0 + d * cd, so no matrix per step.
		vec4 c0 = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
		vec4 cd = PROJECTION_MATRIX * vec4(ray, 0.0);
		float front = 0.0;
		bool was_front = true;
		for (int i = 1; i <= ssr_steps; i++) {
			float f = float(i) / float(ssr_steps);
			float d = ssr_max_distance * f * f;
			vec4 c = c0 + cd * d;
			if (c.w <= 0.0) {
				break;
			}
			vec2 uv = c.xy / c.w * 0.5 + 0.5;
			if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
				break;
			}
			float point_z = VERTEX.z + ray.z * d;
			if (view_z(uv, texture(depth_tex, uv).r, INV_PROJECTION_MATRIX) <= point_z) {
				front = d;
				was_front = true;
				continue;
			}
			if (!was_front) {
				continue;
			}
			was_front = false;
			float a = front;
			float b = d;
			for (int r = 0; r < ssr_refine_steps; r++) {
				float mid = (a + b) * 0.5;
				vec4 mc = c0 + cd * mid;
				vec2 muv = mc.xy / mc.w * 0.5 + 0.5;
				if (view_z(muv, texture(depth_tex, muv).r, INV_PROJECTION_MATRIX) > VERTEX.z + ray.z * mid) {
					b = mid;
				} else {
					a = mid;
				}
			}
			vec4 hc = c0 + cd * b;
			vec2 huv = hc.xy / hc.w * 0.5 + 0.5;
			float hz = view_z(huv, texture(depth_tex, huv).r, INV_PROJECTION_MATRIX);
			if (hz - (VERTEX.z + ray.z * b) < max(0.15, (b - a) * 1.2 + b * 0.012)) { // tight: rays passing behind thin objects are not hits
				// Ripple the reflection like a planar reflection: the waves shift where it is read.
				vec2 ruv = clamp(huv + normal_view.xz * vec2(1.0, -1.0) * reflection_distortion / (1.0 + dist * 0.015), vec2(0.0), vec2(1.0));
				if (view_z(ruv, texture(depth_tex, ruv).r, INV_PROJECTION_MATRIX) < VERTEX.z) {
					vec2 edge2 = min(huv, 1.0 - huv);
					// Fades in above ssr_min_fresnel, so the skipped zone has no visible border.
					hit = smoothstep(0.0, 0.06, min(edge2.x, edge2.y)) * (1.0 - smoothstep(0.45, 1.0, b / ssr_max_distance)) * smoothstep(ssr_min_fresnel, ssr_min_fresnel * 1.8, fresnel) * reflection_near;
					reflected = textureLod(screen_tex, ruv, 0.0).rgb;
				}
				break;
			}
		}
	}

	float keep = 1.0 - foam;
	ALBEDO = mix(scatter_color * (1.0 - dot(transmittance, vec3(0.333))) * (1.0 - fresnel), foam_color, foam);
	EMISSION = (under * transmittance * (1.0 - fresnel) + reflected * fresnel * hit) * keep;
	// Sky reflection by the environment: F0 2% (SPECULAR 0.354, as F0 = 0.16 * SPECULAR^2); replaced by the traced
	// reflection where it found an object, and none under foam.
	SPECULAR = 0.45 * (1.0 - hit) * keep; // F0 about 3%: a little more sky sheen than physical (stylized, as in Genshin)
	ROUGHNESS = 0.05;
	METALLIC = 0.0;
	ALPHA = smoothstep(0.0, 0.012, thickness);

	if (debug_view != 0) {
		vec3 d = debug_view == 1 ? vec3(hit) : debug_view == 2 ? vec3(v_glitter_m0 + v_glitter_m1) : debug_view == 3 ? vec3(water_depth / 2.0) : debug_view == 4 ? caustic * caustic_amount : vec3(foam);
		ALBEDO = vec3(0.0);
		EMISSION = d;
		SPECULAR = 0.0;
		ALPHA = 1.0;
	}
}

void light() {
	vec3 n = v_normal;
	float n_dot_l = max(dot(n, LIGHT), 0.0);
	DIFFUSE_LIGHT += (n_dot_l * 0.65 + 0.35) * ATTENUATION * LIGHT_COLOR / PI;

	vec3 h = normalize(VIEW + LIGHT);
	float v_dot_h = max(dot(VIEW, h), 0.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - v_dot_h, 5.0);
	float n_dot_v = max(dot(n, VIEW), 1e-3);

	// Soft glint: the sheen of the sun path (GGX, widened by lost wave detail).
	float a = v_glint_roughness * v_glint_roughness;
	float a2 = a * a;
	float n_dot_h = max(dot(n, h), 0.0);
	float denom = n_dot_h * n_dot_h * (a2 - 1.0) + 1.0;
	float d = a2 / (PI * denom * denom);
	float vis = 0.5 / (n_dot_l * sqrt(n_dot_v * n_dot_v * (1.0 - a2) + a2) + n_dot_v * sqrt(n_dot_l * n_dot_l * (1.0 - a2) + a2) + 1e-5);
	float glint = min(d * vis * fresnel * n_dot_l, 50.0) * glint_strength;

	// Sun path: where the flat water would mirror the sun. Across: the azimuth difference; along: the elevation
	// difference of the mirrored view ray. Glints and glitter stay in this column toward the sun.
	vec3 up = normalize(v_up);
	vec3 mirrored = reflect(-VIEW, up);
	vec3 m_flat = mirrored - up * dot(mirrored, up);
	vec3 l_flat = LIGHT - up * dot(LIGHT, up);
	float across = acos(clamp(dot(normalize(m_flat + 1e-5), normalize(l_flat + 1e-5)), -1.0, 1.0)) * length(l_flat);
	float along = asin(clamp(dot(mirrored, up), -1.0, 1.0)) - asin(clamp(dot(LIGHT, up), -1.0, 1.0));
	float sun_path = exp(-pow(across / sun_path_width, 2.0) - pow(along / sun_path_length, 2.0));
	glint *= mix(0.15, 1.0, sun_path);

	// Glitter: a facet lights when it mirrors the sun into the eye.
	float glitter = 0.0;
	if (LIGHT_IS_DIRECTIONAL) {
		float cone = cos(glitter_cone);
		float cone_out = cos(glitter_cone * 1.8);
		glitter = smoothstep(cone_out, cone, dot(v_glitter_n0, h)) * v_glitter_m0 + smoothstep(cone_out, cone, dot(v_glitter_n1, h)) * v_glitter_m1;
		glitter *= glitter_strength * fresnel * smoothstep(0.0, 0.1, n_dot_l) * smoothstep(0.02, 0.35, sun_path);
	}
	SPECULAR_LIGHT += (glint + glitter) * (1.0 - v_foam) * ATTENUATION * LIGHT_COLOR / PI;
}
