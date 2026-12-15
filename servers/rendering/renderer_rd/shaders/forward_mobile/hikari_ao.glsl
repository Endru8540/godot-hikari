#[vertex]

#version 450

#VERSION_DEFINES

void main() {
	vec2 base_arr[3] = vec2[](vec2(-1.0, -1.0), vec2(-1.0, 3.0), vec2(3.0, -1.0));
	gl_Position = vec4(base_arr[gl_VertexIndex], 0.0, 1.0);
}

#[fragment]

#version 450

#VERSION_DEFINES

// Hikari AO (Environment.ssao_*), three raster passes:
//  MODE_AO     half resolution: ground-truth AO over horizon slices (after XeGTAO, Intel, MIT), from the depth and the
//              surface buffer normals, both read at the top left pixel of each 2x2 block (not the Hi-Z: its closest
//              depth is a shifted plane that no longer matches the normals, and flat ground occludes itself in stripes).
//              Writes (visibility, linear depth).
//  MODE_BLUR   half resolution: 4x4 depth-aware box blur, which removes the 4x4 rotation pattern of MODE_AO.
//  MODE_APPLY  full resolution: depth-aware upsample, multiplied into the opaque color before the transparent pass.
//              Moving objects (the dynamic flag of the surface buffer: characters) can be left out: they cast AO on
//              the ground but do not receive it, which keeps anime shading clean.

layout(location = 0) out vec4 frag_color;

layout(set = 0, binding = 0) uniform sampler2D source_depth; // Full resolution depth.
layout(set = 0, binding = 1) uniform sampler2D source_surface; // Full resolution normal-roughness.
layout(set = 0, binding = 2) uniform sampler2D source_ao; // MODE_BLUR, MODE_APPLY: (visibility, linear depth), half res.

layout(push_constant, std430) uniform Params {
	mat4 inv_projection; // Clip (with depth correction and jitter, as rendered) to view.
	vec2 full_size;
	vec2 half_size;
	float radius; // View space units.
	float intensity; // 1 = full AO.
	float power;
	float sharpness; // Depth rejection of the blur and upsample, 0..1.
	uint slices;
	uint steps;
	uint frame; // Rotates the pattern per frame when TAA averages it, else 0.
	uint flags;
	float proj_scale; // Full resolution pixels per view unit at depth 1.
	float pad[3];
}
params;

#define FLAG_EXCLUDE_DYNAMIC 1u

#define PI 3.14159265
#define HALF_PI 1.57079633
#define HORIZON_BIAS 0.03

vec3 view_pos(vec2 uv, float depth) {
	vec4 v = params.inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return v.xyz / v.w;
}

float fast_acos(float x) {
	float ax = abs(x);
	float res = -0.156583 * ax + HALF_PI;
	res *= sqrt(1.0 - ax);
	return x >= 0.0 ? res : PI - res;
}

#ifdef MODE_AO

const float bayer4[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void main() {
	ivec2 hp = ivec2(gl_FragCoord.xy);
	ivec2 full_max = ivec2(params.full_size) - 1;
	ivec2 fp = min(hp * 2, full_max);
	vec2 uv = (vec2(fp) + 0.5) / params.full_size;
	float depth = texelFetch(source_depth, fp, 0).r;
	if (depth <= 0.0) {
		frag_color = vec4(1.0, 0.0, 0.0, 0.0); // Sky.
		return;
	}

	vec3 P = view_pos(uv, depth);
	vec3 V = normalize(-P);
	vec3 N = normalize(texelFetch(source_surface, fp, 0).xyz * 2.0 - 1.0);

	// Screen radius in UV, limited so near surfaces do not sample across the whole screen.
	float radius_px = min(params.radius * params.proj_scale / max(-P.z, 1e-3), params.full_size.y * 0.25);
	if (radius_px < 1.0) {
		frag_color = vec4(1.0, -P.z, 0.0, 0.0);
		return;
	}

	// 4x4 ordered pattern (removed by MODE_BLUR), shifted per frame when TAA averages frames.
	float pattern = bayer4[(hp.x & 3) + (hp.y & 3) * 4];
	float rotation = fract((pattern + float(params.frame % 16u) * 5.0) / 16.0);
	float step_offset = fract(pattern * 0.618034 + float(params.frame % 16u) * 0.381966);

	float falloff_range = 0.4 * params.radius;
	float falloff_from = params.radius - falloff_range;

	float visibility = 0.0;
	for (uint slice = 0u; slice < params.slices; slice++) {
		float phi = (float(slice) + rotation) * PI / float(params.slices);
		vec3 direction = vec3(cos(phi), sin(phi), 0.0);
		vec2 omega = vec2(direction.x, -direction.y); // Screen Y points down.

		vec3 ortho_direction = direction - dot(direction, V) * V;
		vec3 axis = normalize(cross(ortho_direction, V));
		vec3 projected_normal = N - axis * dot(N, axis);
		float projected_length = length(projected_normal);
		float sign_n = sign(dot(ortho_direction, projected_normal));
		float cos_n = clamp(dot(projected_normal, V) / max(projected_length, 1e-4), 0.0, 1.0);
		float n = sign_n * fast_acos(cos_n);

		float low_cos0 = cos(n + HALF_PI);
		float low_cos1 = cos(n - HALF_PI);
		float horizon_cos0 = low_cos0;
		float horizon_cos1 = low_cos1;

		for (uint s = 0u; s < params.steps; s++) {
			float t = (float(s) + step_offset) / float(params.steps);
			t *= t; // More samples close to the pixel.
			// At least 1.5 half resolution texels away, so the pixel never samples itself.
			vec2 offset_px = omega * max(radius_px * 0.5 * t, 1.5);

			// Positions are rebuilt at the center of the texel the depth comes from: an unsnapped position with a
			// snapped depth makes every slanted surface occlude itself in bands.
			ivec2 q0 = ivec2(floor(vec2(hp) + 0.5 + offset_px));
			ivec2 q1 = ivec2(floor(vec2(hp) + 0.5 - offset_px));
			ivec2 p0 = clamp(q0, ivec2(0), ivec2(params.half_size) - 1);
			ivec2 p1 = clamp(q1, ivec2(0), ivec2(params.half_size) - 1);
			ivec2 f0 = min(p0 * 2, full_max);
			ivec2 f1 = min(p1 * 2, full_max);
			vec2 uv0 = (vec2(f0) + 0.5) / params.full_size;
			vec2 uv1 = (vec2(f1) + 0.5) / params.full_size;
			float d0 = texelFetch(source_depth, f0, 0).r;
			float d1 = texelFetch(source_depth, f1, 0).r;

			vec3 delta0 = view_pos(uv0, d0) - P;
			vec3 delta1 = view_pos(uv1, d1) - P;
			float dist0 = length(delta0);
			float dist1 = length(delta1);
			float shc0 = dot(delta0 / max(dist0, 1e-4), V);
			float shc1 = dot(delta1 / max(dist1, 1e-4), V);
			// Far samples fade toward the lowest horizon (no occlusion); samples off screen do not count. The small bias
			// removes the faint self-occlusion of flat ground at grazing angles (precision of the reconstruction).
			float w0 = q0 == p0 ? clamp((params.radius - dist0) / falloff_range, 0.0, 1.0) : 0.0;
			float w1 = q1 == p1 ? clamp((params.radius - dist1) / falloff_range, 0.0, 1.0) : 0.0;
			shc0 = mix(low_cos0, shc0 - HORIZON_BIAS, w0);
			shc1 = mix(low_cos1, shc1 - HORIZON_BIAS, w1);
			horizon_cos0 = max(horizon_cos0, shc0);
			horizon_cos1 = max(horizon_cos1, shc1);
		}

		float h0 = -fast_acos(horizon_cos1);
		float h1 = fast_acos(horizon_cos0);
		h0 = n + clamp(h0 - n, -HALF_PI, HALF_PI);
		h1 = n + clamp(h1 - n, -HALF_PI, HALF_PI);
		float sin_n = sin(n);
		float arc0 = (cos_n + 2.0 * h0 * sin_n - cos(2.0 * h0 - n)) * 0.25;
		float arc1 = (cos_n + 2.0 * h1 * sin_n - cos(2.0 * h1 - n)) * 0.25;
		visibility += projected_length * (arc0 + arc1);
	}
	// Not clamped, and power and intensity come after the blur: one or two slices per pixel give values above 1 at
	// some angles and below at others (the pattern), and only their average is right. Clamping before the blur
	// darkened flat ground seen at grazing angles in stripes.
	visibility /= float(params.slices);

	frag_color = vec4(visibility, -P.z, 0.0, 0.0);
}

#endif

// Depth weight that follows slopes: neighbors on the same plane as the center (ground at a grazing angle, where depth
// changes a lot from texel to texel) are kept, neighbors across a depth edge are dropped.
float depth_weight(float sample_z, float center_z, float expected_change, float tolerance) {
	return sample_z > 0.0 ? exp(-max(abs(sample_z - center_z) - expected_change, 0.0) / tolerance) : 0.0;
}

#ifdef MODE_BLUR

void main() {
	ivec2 hp = ivec2(gl_FragCoord.xy);
	ivec2 size = ivec2(params.half_size);
	vec2 center = texelFetch(source_ao, hp, 0).xy;
	if (center.y <= 0.0) {
		frag_color = vec4(1.0, 0.0, 0.0, 0.0);
		return;
	}

	vec2 taps[16];
	for (int i = 0; i < 16; i++) {
		taps[i] = texelFetch(source_ao, clamp(hp + ivec2((i & 3) - 1, (i >> 2) - 1), ivec2(0), size - 1), 0).xy;
	}
	// Slope per texel: the smaller change toward the two neighbors on each axis (the larger one may cross an edge).
	float slope_x = min(abs(taps[4].y - center.y), abs(taps[6].y - center.y));
	float slope_y = min(abs(taps[1].y - center.y), abs(taps[9].y - center.y));
	// Sharpness 1 keeps edges crisp, 0 blurs across them.
	float tolerance = mix(0.2, 0.01, params.sharpness) * center.y;

	float sum = 0.0;
	float weight = 0.0;
	for (int i = 0; i < 16; i++) {
		vec2 o = vec2((i & 3) - 1, (i >> 2) - 1);
		float w = depth_weight(taps[i].y, center.y, abs(o.x) * slope_x + abs(o.y) * slope_y, tolerance);
		sum += taps[i].x * w;
		weight += w;
	}
	frag_color = vec4(sum / max(weight, 1e-4), center.y, 0.0, 0.0);
}

#endif

#ifdef MODE_APPLY

void main() {
	ivec2 fp = ivec2(gl_FragCoord.xy);
	float depth = texelFetch(source_depth, fp, 0).r;
	vec2 uv = (vec2(fp) + 0.5) / params.full_size;
	float z = depth > 0.0 ? -view_pos(uv, depth).z : 0.0;
	// Depth slope per full resolution pixel, taken before any branch (derivatives need all pixels of the quad).
	float slope = abs(dFdx(z)) + abs(dFdy(z));

	if (depth <= 0.0) {
		frag_color = vec4(1.0); // Sky.
		return;
	}
	if ((params.flags & FLAG_EXCLUDE_DYNAMIC) != 0u && texelFetch(source_surface, fp, 0).a > 0.5) {
		frag_color = vec4(1.0); // Moving object (character).
		return;
	}

	// Half resolution texel h holds full resolution pixel 2h. Bilinear footprint, weighted by depth similarity; the
	// expected change follows the slope, limited so a silhouette (huge slope) does not accept everything.
	vec2 hc = vec2(fp) * 0.5;
	ivec2 base = ivec2(floor(hc));
	vec2 f = hc - vec2(base);
	ivec2 size = ivec2(params.half_size);
	float tolerance = mix(0.2, 0.01, params.sharpness) * z;
	float expected = min(slope * 2.0, 0.1 * z);
	float sum = 0.0;
	float weight = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 o = ivec2(i & 1, i >> 1);
		vec2 s = texelFetch(source_ao, clamp(base + o, ivec2(0), size - 1), 0).xy;
		float bilinear = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
		float w = (bilinear + 1e-3) * depth_weight(s.y, z, expected, tolerance);
		sum += s.x * w;
		weight += w;
	}
	float visibility = weight > 1e-5 ? clamp(sum / weight, 0.0, 1.0) : 1.0;
	visibility = pow(visibility, params.power);
	visibility = clamp(1.0 - (1.0 - visibility) * params.intensity, 0.0, 1.0);
	frag_color = vec4(visibility, visibility, visibility, 1.0);
}

#endif
