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

// Hikari path tracing (rendering/hikari/effects/path_tracing/*): software rays on the GPU, traced through the screen
// (the depth buffer and its Hi-Z pyramid), at a fraction of the internal resolution. Four raster passes:
//  MODE_TRACE     low res: one cosine-distributed ray per pixel and frame from the surface. A hit takes the light
//                 leaving the surface it reaches (hybrid: the shaded color there; pure: its albedo lit by the sun with
//                 the shadow map, plus the light it gathered last frame, which makes the bounces add up over frames).
//                 A miss (the ray leaves the screen or goes past everything) sees the sky.
//                 Writes (incoming light, sky visibility).
//  MODE_TEMPORAL  low res: blends with the reprojected history (motion vectors, else depth and camera motion).
//  MODE_DENOISE   low res: edge-aware a-trous filter (depth and normal weights), run twice with growing steps.
//  MODE_APPLY     full res: depth and normal aware upsample, then
//                   hybrid: color * mix(1, sky visibility, occlusion) + albedo * bounce light (the anime shading stays);
//                   pure:   albedo * (sun * N.L * shadow map + gathered light): all light from the path tracer.
//                 Blends into the opaque color as src + dst * src_alpha. Sky pixels are left alone.

layout(location = 0) out vec4 frag_color;

#define MAX_VIEWS 2
#include "../scene_data_inc.glsl"
#include "../light_data_inc.glsl"
#include "../oct_inc.glsl"

layout(set = 0, binding = 0, std140) uniform SceneDataBlock {
	SceneData data;
	SceneData prev_data;
}
scene_block;
#define scene scene_block.data

layout(set = 0, binding = 1, std140) uniform DirectionalLights {
	DirectionalLightData data[MAX_DIRECTIONAL_LIGHT_DATA_STRUCTS];
}
directional_lights;

layout(set = 0, binding = 2, std140) uniform Params {
	mat4 reprojection; // Current clip (as rendered) to previous clip.
	vec4 size; // Full (internal) width, height; trace width, height.
	vec4 sun; // View-space direction toward the sun, shadows on (1) / off (0).
	vec4 sun_color; // Sun light in color buffer units (color * energy / luminance multiplier), unused.
	vec4 sky; // Radiance roughness lod (layer), sky scale (to color buffer units), unused, unused.
	vec4 trace; // Frame, steps, history valid, Hi-Z levels.
	vec4 look; // Mode (1 hybrid, 2 pure), bounce strength, occlusion strength, max ray length.
	vec4 fade; // Pure mode fades back to the shaded color between these view distances; character shadow on; pad.
}
params;

layout(set = 0, binding = 3) uniform sampler2D source_depth; // Full res, nearest.
layout(set = 0, binding = 4) uniform sampler2D source_surface; // Full res normal-roughness, nearest.
layout(set = 0, binding = 5) uniform sampler2D source_albedo; // Full res, nearest.
layout(set = 0, binding = 6) uniform sampler2D source_color; // Full res opaque color, linear.
layout(set = 0, binding = 7) uniform sampler2D source_hiz; // Half res closest depth with mips, nearest.
layout(set = 0, binding = 8) uniform sampler2D source_velocity; // Full res, nearest.
layout(set = 0, binding = 9) uniform texture2D shadow_atlas;
layout(set = 0, binding = 10) uniform sampler shadow_sampler; // Linear, compare greater (as the scene shaders).
#ifdef USE_RADIANCE_OCTMAP_ARRAY
layout(set = 0, binding = 11) uniform texture2DArray radiance_octmap;
#else
layout(set = 0, binding = 11) uniform texture2D radiance_octmap;
#endif
layout(set = 0, binding = 12) uniform sampler linear_sampler; // Linear with mipmaps, clamp.
layout(set = 0, binding = 13) uniform sampler2D source_history; // Trace res, linear.
layout(set = 0, binding = 14) uniform sampler2D source_trace; // Trace res, nearest.
layout(set = 0, binding = 15) uniform texture2D character_shadow;

layout(push_constant, std430) uniform Pass {
	float step; // MODE_DENOISE: tap spacing in trace pixels.
	float pad[3];
}
pass;

#define PI 3.14159265
#define MODE_PURE 2.0

vec3 view_pos(vec2 uv, float depth) {
	vec4 v = scene.inv_projection_matrix * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return v.xyz / v.w;
}

float view_z(vec2 uv, float depth) {
	return view_pos(uv, depth).z;
}

vec3 read_normal(ivec2 fp) {
	return normalize(texelFetch(source_surface, fp, 0).rgb * 2.0 - 1.0);
}

ivec2 full_pixel(ivec2 tp) {
	// The full resolution pixel at the center of a trace pixel.
	return clamp(ivec2((vec2(tp) + 0.5) * params.size.xy / params.size.zw), ivec2(0), ivec2(params.size.xy) - 1);
}

// Light from the sky (the radiance map of the environment, blurred) in a view-space direction, in color units.
vec3 sky_light(vec3 dir) {
	vec3 d = scene.radiance_inverse_xform * dir;
	vec2 uv = vec3_to_oct_with_border(d, vec2(scene.radiance_border_size, 1.0 - scene.radiance_border_size * 2.0));
#ifdef USE_RADIANCE_OCTMAP_ARRAY
	vec3 c = textureLod(sampler2DArray(radiance_octmap, linear_sampler), vec3(uv, params.sky.x), 0.0).rgb;
#else
	vec3 c = textureLod(sampler2D(radiance_octmap, linear_sampler), uv, params.sky.x).rgb;
#endif
	vec3 sky = c * scene.ambient_light_color_energy.a * scene.IBL_exposure_normalization;
	return mix(scene.ambient_light_color_energy.rgb, sky, scene.ambient_color_sky_mix) * params.sky.y;
}

// Sun visibility from the directional shadow cascades (and the character map), as the scene shaders see it.
float sun_shadow(vec3 vertex, vec3 normal) {
	if (params.sun.w < 0.5 || scene.directional_light_count == 0u || directional_lights.data[0].shadow_opacity <= 0.001) {
		return 1.0;
	}
	float depth_z = -vertex.z;
	vec3 light_dir = directional_lights.data[0].direction;
	vec3 base_normal_bias = normal * (1.0 - max(0.0, dot(light_dir, -normal)));
	int idx = depth_z < directional_lights.data[0].shadow_split_offsets.x ? 0 : (depth_z < directional_lights.data[0].shadow_split_offsets.y ? 1 : (depth_z < directional_lights.data[0].shadow_split_offsets.z ? 2 : 3));
	if (depth_z > directional_lights.data[0].shadow_split_offsets.w) {
		return 1.0;
	}
	vec3 nb = base_normal_bias * directional_lights.data[0].shadow_normal_bias[idx];
	nb -= light_dir * dot(light_dir, nb);
	nb += light_dir * directional_lights.data[0].shadow_bias[idx];
	vec4 v = vec4(vertex + nb, 1.0);
	mat4 m = idx == 0 ? directional_lights.data[0].shadow_matrix1 : (idx == 1 ? directional_lights.data[0].shadow_matrix2 : (idx == 2 ? directional_lights.data[0].shadow_matrix3 : directional_lights.data[0].shadow_matrix4));
	vec4 c = m * v;
	c /= c.w;
	vec2 px = scene.directional_shadow_pixel_size;
	float s = 0.0;
	s += texture(sampler2DShadow(shadow_atlas, shadow_sampler), vec3(c.xy + vec2(-0.5, -0.5) * px, c.z));
	s += texture(sampler2DShadow(shadow_atlas, shadow_sampler), vec3(c.xy + vec2(0.5, -0.5) * px, c.z));
	s += texture(sampler2DShadow(shadow_atlas, shadow_sampler), vec3(c.xy + vec2(-0.5, 0.5) * px, c.z));
	s += texture(sampler2DShadow(shadow_atlas, shadow_sampler), vec3(c.xy + vec2(0.5, 0.5) * px, c.z));
	s *= 0.25;
	vec4 cp = directional_lights.data[0].character_shadow_params;
	if (params.fade.z > 0.5 && cp.x > 0.5) {
		vec4 cc = directional_lights.data[0].character_shadow_matrix * vec4(vertex + normal * cp.z + light_dir * cp.y, 1.0);
		cc /= cc.w;
		if (all(greaterThan(cc.xy, vec2(0.0))) && all(lessThan(cc.xy, vec2(1.0)))) {
			s = min(s, texture(sampler2DShadow(character_shadow, shadow_sampler), cc.xyz));
		}
	}
	return mix(1.0, s, directional_lights.data[0].shadow_opacity);
}

// Direct sun light reaching a surface, in color units (Lambert: N.L / pi of the light, as Godot's diffuse). Thin
// surfaces (grass blades, leaves) let about half the light through to their dark side.
vec3 sun_light(vec3 vertex, vec3 normal, bool thin) {
	float ndl = dot(normal, params.sun.xyz);
	if (thin && ndl < 0.0) {
		normal = -normal; // Shadow test from the lit side.
		ndl = -ndl * 0.5;
	}
	if (ndl <= 0.0) {
		return vec3(0.0);
	}
	return params.sun_color.rgb * (ndl / PI) * sun_shadow(vertex, normal);
}

uint hash_u(uint x) {
	x ^= x >> 16;
	x *= 0x7feb352du;
	x ^= x >> 15;
	x *= 0x846ca68bu;
	x ^= x >> 16;
	return x;
}

#ifdef MODE_TRACE

vec3 cosine_dir(vec3 n, vec2 xi) {
	float phi = 2.0 * PI * xi.x;
	float r = sqrt(xi.y);
	vec3 t = normalize(abs(n.y) < 0.99 ? cross(n, vec3(0.0, 1.0, 0.0)) : cross(n, vec3(1.0, 0.0, 0.0)));
	vec3 b = cross(n, t);
	return normalize(t * (r * cos(phi)) + b * (r * sin(phi)) + n * sqrt(max(0.0, 1.0 - xi.y)));
}

void main() {
	ivec2 tp = ivec2(gl_FragCoord.xy);
	ivec2 fp = full_pixel(tp);
	float depth = texelFetch(source_depth, fp, 0).r;
	if (depth <= 0.0) {
		frag_color = vec4(0.0, 0.0, 0.0, 1.0); // Sky.
		return;
	}
	vec2 uv = (vec2(fp) + 0.5) / params.size.xy;
	vec3 p = view_pos(uv, depth);
	vec3 n = read_normal(fp);
	float cam_dist = -p.z;

	// Random direction: a per-pixel hash rotated by a low-discrepancy step per frame (R2), so the accumulation sees
	// well spread directions.
	uint frame = uint(params.trace.x);
	uint h = hash_u(uint(tp.x) * 1973u + uint(tp.y) * 9277u);
	vec2 xi = fract(vec2(float(h & 0xffffu), float(h >> 16)) / 65536.0 + float(frame % 256u) * vec2(0.7548777, 0.5698403));
	vec3 dir = cosine_dir(n, xi);

	vec3 origin = p + n * (0.03 + cam_dist * 0.004);
	float max_len = clamp(cam_dist * 0.6, 3.0, params.look.w);
	// Stay in front of the near plane.
	if (dir.z > 0.0) {
		max_len = min(max_len, (-scene.z_near * 1.5 - origin.z) / dir.z);
	}
	vec3 end = origin + dir * max(max_len, 0.05);

	// March in screen space with perspective-correct depth (interpolating 1/w).
	vec4 h0 = scene.projection_matrix * vec4(origin, 1.0);
	vec4 h1 = scene.projection_matrix * vec4(end, 1.0);
	float k0 = 1.0 / h0.w;
	float k1 = 1.0 / h1.w;
	vec2 s0 = h0.xy * k0 * 0.5 + 0.5;
	vec2 s1 = h1.xy * k1 * 0.5 + 0.5;
	float q0 = origin.z * k0;
	float q1 = end.z * k1;

	int steps = int(params.trace.y);
	float jitter = fract(float(hash_u(h ^ (frame * 747796405u)) & 0xffffu) / 65536.0);
	float hiz_levels = params.trace.w;
	vec2 half_size = ceil(params.size.xy * 0.5);
	float pixel_len = length((s1 - s0) * params.size.xy);

	bool hit = false;
	vec2 hit_uv = vec2(0.0);
	float prev_t = 0.0;
	for (int i = 0; i < steps; i++) {
		float t = pow((float(i) + jitter) / float(steps), 1.6);
		vec2 suv = mix(s0, s1, t);
		if (any(lessThan(suv, vec2(0.0))) || any(greaterThan(suv, vec2(1.0)))) {
			break; // Left the screen: treated as open sky.
		}
		float ray_z = mix(q0, q1, t) / mix(k0, k1, t);
		// Hi-Z level from the length of this step in half-res pixels: long steps read coarser (closer) depth.
		float step_px = (t - prev_t) * pixel_len * 0.5;
		prev_t = t;
		float lod = clamp(floor(log2(max(step_px, 1.0))), 0.0, hiz_levels - 1.0);
		float hz = textureLod(source_hiz, suv, lod).r;
		if (hz <= 0.0) {
			continue; // Sky there.
		}
		float scene_z = view_z(suv, hz);
		if (ray_z < scene_z) {
			// Behind the closest surface of the block: check against the full resolution depth.
			ivec2 hp = clamp(ivec2(suv * params.size.xy), ivec2(0), ivec2(params.size.xy) - 1);
			float fd = texelFetch(source_depth, hp, 0).r;
			if (fd <= 0.0) {
				continue;
			}
			float fz = view_z(suv, fd);
			float thickness = max(0.25, -fz * 0.04);
			if (ray_z < fz && ray_z > fz - thickness) {
				hit = true;
				hit_uv = suv;
				break;
			}
		}
	}

	vec3 light;
	if (hit) {
		if (params.look.x < MODE_PURE - 0.5) {
			light = textureLod(source_color, hit_uv, 0.0).rgb; // Hybrid: the shaded color there.
		} else {
			ivec2 hp = clamp(ivec2(hit_uv * params.size.xy), ivec2(0), ivec2(params.size.xy) - 1);
			vec3 hn = read_normal(hp);
			if (dot(hn, dir) > 0.1) {
				// Back face of a thin object (a leaf card seen from behind): little light leaves toward us.
				hn = -hn;
			}
			vec3 hpos = view_pos(hit_uv, texelFetch(source_depth, hp, 0).r);
			vec4 albedo = texelFetch(source_albedo, hp, 0);
			vec3 gathered = textureLod(source_history, hit_uv, 0.0).rgb; // Last frame's light there: more bounces.
			light = albedo.rgb * (sun_light(hpos, hn, albedo.a < 0.5) + gathered);
		}
		frag_color = vec4(light, 0.0);
	} else {
		light = params.look.x < MODE_PURE - 0.5 ? vec3(0.0) : sky_light(dir);
		frag_color = vec4(light, 1.0);
	}
}

#endif

#ifdef MODE_TEMPORAL

void main() {
	ivec2 tp = ivec2(gl_FragCoord.xy);
	ivec2 fp = full_pixel(tp);
	vec4 current = texelFetch(source_trace, tp, 0);
	float depth = texelFetch(source_depth, fp, 0).r;
	if (depth <= 0.0 || params.trace.z < 0.5) {
		frag_color = current;
		return;
	}
	vec2 uv = (vec2(tp) + 0.5) / params.size.zw;
	vec2 vel = texelFetch(source_velocity, fp, 0).xy;
	vec2 prev_uv;
	if (vel.x < -0.5) {
		vec4 c = params.reprojection * vec4(uv * 2.0 - 1.0, depth, 1.0);
		prev_uv = c.xy / c.w * 0.5 + 0.5;
	} else {
		prev_uv = uv + vel;
	}
	if (any(lessThan(prev_uv, vec2(0.0))) || any(greaterThan(prev_uv, vec2(1.0)))) {
		frag_color = current;
		return;
	}
	vec4 history = textureLod(source_history, prev_uv, 0.0);
	// About 1/12 of the new frame at rest, more when the pixel moves (less ghosting while running).
	float motion = length((prev_uv - uv) * params.size.zw);
	float alpha = mix(0.08, 0.35, clamp(motion / 3.0, 0.0, 1.0));
	frag_color = mix(history, current, alpha);
}

#endif

#ifdef MODE_DENOISE

void main() {
	ivec2 tp = ivec2(gl_FragCoord.xy);
	ivec2 tmax = ivec2(params.size.zw) - 1;
	ivec2 fp = full_pixel(tp);
	vec4 center = texelFetch(source_trace, tp, 0);
	float depth = texelFetch(source_depth, fp, 0).r;
	if (depth <= 0.0) {
		frag_color = center;
		return;
	}
	vec2 uv = (vec2(fp) + 0.5) / params.size.xy;
	float z = view_z(uv, depth);
	vec3 n = read_normal(fp);
	const float kernel[3] = float[](0.375, 0.25, 0.0625);
	vec4 sum = vec4(0.0);
	float wsum = 0.0;
	int s = int(pass.step);
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			ivec2 q = clamp(tp + ivec2(x, y) * s, ivec2(0), tmax);
			ivec2 qf = full_pixel(q);
			float qd = texelFetch(source_depth, qf, 0).r;
			if (qd <= 0.0) {
				continue;
			}
			float qz = view_z((vec2(qf) + 0.5) / params.size.xy, qd);
			float w = kernel[abs(x)] * kernel[abs(y)];
			w *= exp(-abs(qz - z) / (0.03 * abs(z) + 0.1));
			w *= pow(max(dot(n, read_normal(qf)), 0.0), 8.0);
			sum += texelFetch(source_trace, q, 0) * w;
			wsum += w;
		}
	}
	frag_color = wsum > 1e-4 ? sum / wsum : center;
}

#endif

#ifdef MODE_APPLY

void main() {
	ivec2 fp = ivec2(gl_FragCoord.xy);
	float depth = texelFetch(source_depth, fp, 0).r;
	if (depth <= 0.0) {
		frag_color = vec4(0.0, 0.0, 0.0, 1.0); // Sky: keep.
		return;
	}
	vec2 uv = (vec2(fp) + 0.5) / params.size.xy;
	vec3 p = view_pos(uv, depth);
	vec3 n = read_normal(fp);
	vec4 albedo_thin = texelFetch(source_albedo, fp, 0);
	vec3 albedo = albedo_thin.rgb;
	if (albedo_thin == vec4(0.0)) {
		// Nothing wrote the albedo here (a surface drawn outside the surface pass): keep the shaded color.
		frag_color = vec4(0.0, 0.0, 0.0, 1.0);
		return;
	}

	// Upsample: the 4 nearest trace texels, bilinear weights times depth and normal agreement.
	vec2 tpos = uv * params.size.zw - 0.5;
	ivec2 t0 = ivec2(floor(tpos));
	vec2 f = tpos - vec2(t0);
	ivec2 tmax = ivec2(params.size.zw) - 1;
	vec4 sum = vec4(0.0);
	float wsum = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 o = ivec2(i & 1, i >> 1);
		ivec2 q = clamp(t0 + o, ivec2(0), tmax);
		ivec2 qf = full_pixel(q);
		float qd = texelFetch(source_depth, qf, 0).r;
		if (qd <= 0.0) {
			continue;
		}
		float qz = view_z((vec2(qf) + 0.5) / params.size.xy, qd);
		float w = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y) + 1e-3;
		w *= exp(-abs(qz - p.z) / (0.03 * abs(p.z) + 0.1));
		w *= pow(max(dot(n, read_normal(qf)), 0.0), 8.0) + 1e-3;
		sum += texelFetch(source_trace, q, 0) * w;
		wsum += w;
	}
	// No trace texel lies on this surface (a thin crown edge against the sky): assume it sees the open sky.
	vec4 gi = wsum > 1e-5 ? sum / wsum : vec4(params.look.x < MODE_PURE - 0.5 ? vec3(0.0) : sky_light(n), 1.0);

	if (params.look.x < MODE_PURE - 0.5) {
		// Hybrid: the anime shading stays; the paths add the light bounced off nearby surfaces and take away the sky
		// light where little sky is seen.
		float occlusion = mix(1.0, gi.a, params.look.z);
		frag_color = vec4(albedo * gi.rgb * params.look.y, occlusion);
	} else {
		vec3 pure = albedo * (sun_light(p, n, albedo_thin.a < 0.5) + gi.rgb);
		// Far away the screen holds too little to trace and the haze belongs to the shaded color: fade back to it.
		float w = 1.0 - smoothstep(params.fade.x, params.fade.y, -p.z);
		frag_color = vec4(pure * w, 1.0 - w);
	}
}

#endif
