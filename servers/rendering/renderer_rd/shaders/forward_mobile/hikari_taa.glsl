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

// Hikari TAA resolve (raster, one pass): blends the current jittered frame with the reprojected history.
//  - Motion: the velocity buffer of moving objects; (-1, -1) elsewhere, where it is derived from depth and the camera
//    motion (reprojection matrix). The velocity of the closest depth in a 3x3 cross is used, so edges of moving
//    objects follow the object and not the background behind them.
//  - History: Catmull-Rom filtered (5 bilinear taps), which keeps it sharp over many frames.
//  - Clamp: variance clipping in YCoCg against the plus-shaped neighborhood of the current frame, so stale history (behind a
//    moving character, after a light change) is pulled back toward what the frame shows now.
//  - Blend: about 1/10 of the current frame, more when the pixel moves fast or the history falls off screen. Luma
//    weighting keeps bright specks from flickering.

layout(location = 0) in vec2 uv_interp;
layout(location = 0) out vec4 frag_color;

layout(set = 0, binding = 0) uniform sampler2D current_color; // Nearest.
layout(set = 0, binding = 1) uniform sampler2D history_color; // Linear.
layout(set = 0, binding = 2) uniform sampler2D velocity_buffer; // Nearest.
layout(set = 0, binding = 3) uniform sampler2D depth_buffer; // Nearest.

layout(push_constant, std430) uniform Params {
	mat4 reprojection; // Current clip (without jitter) to previous clip (without jitter).
	vec2 screen_size;
	vec2 jitter; // Current jitter, in clip units (the shift added to the projection).
	float blend_min; // Weight of the current frame at rest.
	float history_valid; // 0 on the first frame or after a resize: output the current frame.
	float pad[2];
}
params;

vec3 rgb_to_ycocg(vec3 c) {
	return vec3(0.25 * c.r + 0.5 * c.g + 0.25 * c.b, 0.5 * c.r - 0.5 * c.b, -0.25 * c.r + 0.5 * c.g - 0.25 * c.b);
}

vec3 ycocg_to_rgb(vec3 c) {
	return vec3(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z);
}

// Catmull-Rom history sample with 5 bilinear taps (corners dropped), from "Filmic SMAA" (Jimenez, 2016).
vec3 sample_history(vec2 uv) {
	vec2 sample_pos = uv * params.screen_size;
	vec2 tex_pos1 = floor(sample_pos - 0.5) + 0.5;
	vec2 f = sample_pos - tex_pos1;
	vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
	vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
	vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
	vec2 w3 = f * f * (-0.5 + 0.5 * f);
	vec2 w12 = w1 + w2;
	vec2 offset12 = w2 / w12;
	vec2 inv_size = 1.0 / params.screen_size;
	vec2 tex_pos0 = (tex_pos1 - 1.0) * inv_size;
	vec2 tex_pos3 = (tex_pos1 + 2.0) * inv_size;
	vec2 tex_pos12 = (tex_pos1 + offset12) * inv_size;

	vec3 result = vec3(0.0);
	float weight = 0.0;
	float w;
	w = w12.x * w0.y;
	result += textureLod(history_color, vec2(tex_pos12.x, tex_pos0.y), 0.0).rgb * w;
	weight += w;
	w = w0.x * w12.y;
	result += textureLod(history_color, vec2(tex_pos0.x, tex_pos12.y), 0.0).rgb * w;
	weight += w;
	w = w12.x * w12.y;
	result += textureLod(history_color, vec2(tex_pos12.x, tex_pos12.y), 0.0).rgb * w;
	weight += w;
	w = w3.x * w12.y;
	result += textureLod(history_color, vec2(tex_pos3.x, tex_pos12.y), 0.0).rgb * w;
	weight += w;
	w = w12.x * w3.y;
	result += textureLod(history_color, vec2(tex_pos12.x, tex_pos3.y), 0.0).rgb * w;
	weight += w;
	return max(result / max(weight, 1e-4), vec3(0.0));
}

void main() {
	ivec2 size = ivec2(params.screen_size);
	ivec2 pos = clamp(ivec2(uv_interp * params.screen_size), ivec2(0), size - 1);

	// Neighborhood of the current frame (a plus: center and 4 neighbors), its moments in YCoCg, and the closest depth
	// for the motion lookup. (A 3x3 box read 4 more color texels per pixel for a hardly different clamp.)
	vec3 center = texelFetch(current_color, pos, 0).rgb;
	vec3 m1 = vec3(0.0);
	vec3 m2 = vec3(0.0);
	float closest_depth = -1.0;
	ivec2 closest_pos = pos;
	const ivec2 offsets[5] = ivec2[](ivec2(0, 0), ivec2(-1, 0), ivec2(1, 0), ivec2(0, -1), ivec2(0, 1));
	for (int i = 0; i < 5; i++) {
		ivec2 p = clamp(pos + offsets[i], ivec2(0), size - 1);
		vec3 c = rgb_to_ycocg(i == 0 ? center : texelFetch(current_color, p, 0).rgb);
		m1 += c;
		m2 += c * c;
		float d = texelFetch(depth_buffer, p, 0).r; // Reversed: larger is closer.
		if (d > closest_depth) {
			closest_depth = d;
			closest_pos = p;
		}
	}

	if (params.history_valid < 0.5) {
		frag_color = vec4(center, 1.0);
		return;
	}

	// Motion: previous minus current screen UV.
	vec2 velocity = texelFetch(velocity_buffer, closest_pos, 0).xy;
	if (all(lessThanEqual(velocity, vec2(-1.0)))) {
		// Static surface (or sky, depth 0: only the camera rotation matters there, which the matrix handles too).
		vec2 clip = ((vec2(closest_pos) + 0.5) / params.screen_size) * 2.0 - 1.0 - params.jitter;
		vec4 prev = params.reprojection * vec4(clip, closest_depth, 1.0);
		vec2 prev_clip = prev.xy / prev.w;
		velocity = (prev_clip - clip) * 0.5;
	}

	vec2 history_uv = uv_interp + velocity;
	bool off_screen = any(lessThan(history_uv, vec2(0.0))) || any(greaterThan(history_uv, vec2(1.0)));
	if (off_screen) {
		frag_color = vec4(center, 1.0);
		return;
	}

	vec3 history = rgb_to_ycocg(sample_history(history_uv));

	// Variance clipping: clip the history toward the neighborhood mean, inside mean ± 1.25 sigma.
	vec3 mean = m1 / 5.0;
	vec3 sigma = sqrt(max(m2 / 5.0 - mean * mean, vec3(0.0)));
	vec3 box_min = mean - 1.25 * sigma;
	vec3 box_max = mean + 1.25 * sigma;
	vec3 to_history = history - mean;
	vec3 extent = max(box_max - mean, vec3(1e-5));
	vec3 units = abs(to_history / extent);
	float max_unit = max(units.x, max(units.y, units.z));
	if (max_unit > 1.0) {
		history = mean + to_history / max_unit;
	}

	vec3 current = rgb_to_ycocg(center);

	// More of the current frame when the pixel moves fast (sharper, less smear), at most half.
	float speed = length(velocity * params.screen_size);
	float blend = clamp(params.blend_min + speed * 0.02, params.blend_min, 0.5);

	// Luma weighting (in YCoCg, Y is luma): bright samples count less, so specks do not flicker.
	float w_current = blend / (1.0 + current.x);
	float w_history = (1.0 - blend) / (1.0 + history.x);
	vec3 result = (current * w_current + history * w_history) / (w_current + w_history);

	frag_color = vec4(max(ycocg_to_rgb(result), vec3(0.0)), 1.0);
}
