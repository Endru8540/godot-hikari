#[vertex]

#version 450

#VERSION_DEFINES

layout(location = 0) out vec2 uv_interp;

void main() {
	vec2 base_arr[3] = vec2[](vec2(-1.0, -1.0), vec2(-1.0, 3.0), vec2(3.0, -1.0));
	gl_Position = vec4(base_arr[gl_VertexIndex], 0.0, 1.0);
	uv_interp = gl_Position.xy * 0.5 + 0.5;
}

#[fragment]

#version 450

#VERSION_DEFINES

// Hikari FX debug views of the screen buffers (rendering/hikari/effects/debug_view).

layout(location = 0) in vec2 uv_interp;
layout(location = 0) out vec4 frag_color;

layout(set = 0, binding = 0) uniform sampler2D source_depth;
layout(set = 0, binding = 1) uniform sampler2D source_hiz;
layout(set = 0, binding = 2) uniform sampler2D source_surface;
layout(set = 0, binding = 3) uniform sampler2D source_velocity;
layout(set = 0, binding = 4) uniform sampler2D source_ao;

#define VIEW_DEPTH 1
#define VIEW_NORMALS 2
#define VIEW_ROUGHNESS 3
#define VIEW_HIZ 4
#define VIEW_VELOCITY 5
#define VIEW_AO 6

layout(push_constant, std430) uniform Params {
	mat4 inv_projection; // Clip (with the depth correction) to view space.
	ivec2 screen_size;
	uint view;
	uint hiz_level;
	uint has_surface;
	float z_far;
	uint pad[2];
}
params;

vec3 view_pos(ivec2 p) {
	p = clamp(p, ivec2(0), params.screen_size - 1);
	float depth = texelFetch(source_depth, p, 0).r;
	vec2 ndc = (vec2(p) + 0.5) / vec2(params.screen_size) * 2.0 - 1.0;
	vec4 v = params.inv_projection * vec4(ndc, depth, 1.0);
	return v.xyz / v.w;
}

float linear_view(float depth, ivec2 p) {
	vec2 ndc = (vec2(p) + 0.5) / vec2(params.screen_size) * 2.0 - 1.0;
	vec4 v = params.inv_projection * vec4(ndc, depth, 1.0);
	return -v.z / v.w;
}

// Normal reconstructed from depth: of the two neighbors on each axis, the one closer in depth is used, which keeps
// edges clean (one-sided differences across a depth discontinuity).
vec3 reconstruct_normal(ivec2 p) {
	vec3 c = view_pos(p);
	vec3 l = view_pos(p - ivec2(1, 0));
	vec3 r = view_pos(p + ivec2(1, 0));
	vec3 d = view_pos(p - ivec2(0, 1));
	vec3 u = view_pos(p + ivec2(0, 1));
	vec3 dx = abs(r.z - c.z) < abs(c.z - l.z) ? r - c : c - l;
	vec3 dy = abs(u.z - c.z) < abs(c.z - d.z) ? u - c : c - d;
	return normalize(cross(dy, dx));
}

void main() {
	ivec2 p = ivec2(uv_interp * vec2(params.screen_size));
	p = clamp(p, ivec2(0), params.screen_size - 1);
	float depth = texelFetch(source_depth, p, 0).r;
	bool sky = depth <= 0.0;
	vec3 color = vec3(0.0);

	if (params.view == VIEW_DEPTH) {
		// Logarithmic, so near and far detail both show.
		color = sky ? vec3(0.1, 0.1, 0.3) : vec3(1.0 - log2(1.0 + linear_view(depth, p)) / log2(1.0 + params.z_far));
	} else if (params.view == VIEW_NORMALS) {
		vec3 n;
		if (bool(params.has_surface)) {
			n = normalize(texelFetch(source_surface, p, 0).xyz * 2.0 - 1.0);
		} else {
			n = reconstruct_normal(p);
		}
		color = sky ? vec3(0.0) : n * 0.5 + 0.5;
	} else if (params.view == VIEW_ROUGHNESS) {
		if (bool(params.has_surface) && !sky) {
			float r = texelFetch(source_surface, p, 0).w;
			bool dynamic_object = r > 0.5;
			r = (dynamic_object ? 1.0 - r : r) * (255.0 / 127.0);
			color = dynamic_object ? vec3(r, r * 0.5, 0.0) : vec3(r);
		}
	} else if (params.view == VIEW_HIZ) {
		ivec2 hp = p >> (params.hiz_level + 1);
		float d = texelFetch(source_hiz, hp, int(params.hiz_level)).r;
		color = d <= 0.0 ? vec3(0.1, 0.1, 0.3) : vec3(1.0 - log2(1.0 + linear_view(d, p)) / log2(1.0 + params.z_far));
	} else if (params.view == VIEW_VELOCITY) {
		// Moving objects: the motion in pixels per frame as hue (direction) and brightness (speed, 8 px = full).
		// Elsewhere (-1, -1): dark gray, effects derive the motion from depth there.
		vec2 v = texelFetch(source_velocity, p, 0).xy;
		if (all(lessThanEqual(v, vec2(-1.0)))) {
			color = vec3(0.15);
		} else {
			vec2 px = v * vec2(params.screen_size);
			float speed = clamp(length(px) / 8.0, 0.0, 1.0);
			vec2 dir = length(px) > 1e-4 ? normalize(px) : vec2(0.0);
			color = vec3(0.5 + 0.5 * dir.x, 0.5 + 0.5 * dir.y, 0.5) * (0.25 + 0.75 * speed);
		}
	} else if (params.view == VIEW_AO) {
		// The blurred half resolution AO (before the upsample, power, intensity and the exclusion of moving objects).
		// Black if off.
		color = vec3(clamp(texelFetch(source_ao, p >> 1, 0).r, 0.0, 1.0));
	}

	frag_color = vec4(color, 1.0);
}
