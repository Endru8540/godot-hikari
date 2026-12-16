#[vertex]

#version 450

#VERSION_DEFINES

layout(location = 0) out vec2 uv_interp;

void main() {
	vec2 base_arr[3] = vec2[](vec2(-1.0, -1.0), vec2(-1.0, 3.0), vec2(3.0, -1.0));
	gl_Position = vec4(base_arr[gl_VertexIndex], 0.0, 1.0);
	uv_interp = base_arr[gl_VertexIndex] * 0.5 + 0.5;
}

#[fragment]

#version 450

#VERSION_DEFINES

// Hikari motion blur: each pixel is averaged along its screen motion over the shutter time. Motion comes from the
// velocity buffer for moving objects (characters) and from depth and the camera motion elsewhere (the same
// reprojection as TAA), so turning the camera blurs the world and a running character blurs on its own.
// Samples farther than the pixel (behind a moving object) are kept out of a sharp foreground, so blurred limbs do
// not smear static backgrounds over themselves.

layout(location = 0) in vec2 uv_interp;
layout(location = 0) out vec4 frag_color;

layout(set = 0, binding = 0) uniform sampler2D source_color; // Linear.
layout(set = 0, binding = 1) uniform sampler2D velocity_buffer; // Nearest.
layout(set = 0, binding = 2) uniform sampler2D depth_buffer; // Nearest.

layout(push_constant, std430) uniform Params {
	mat4 reprojection; // Current clip (without jitter) to previous clip.
	vec2 screen_size;
	vec2 jitter;
	float shutter; // Fraction of the frame time the shutter is open (0.5: a 180 degree shutter).
	float max_pixels; // Longest blur, in pixels.
	uint samples;
	float pad;
}
params;

vec2 motion_at(ivec2 p, float depth) {
	vec2 velocity = texelFetch(velocity_buffer, p, 0).xy;
	if (all(lessThanEqual(velocity, vec2(-1.0)))) {
		vec2 clip = ((vec2(p) + 0.5) / params.screen_size) * 2.0 - 1.0 - params.jitter;
		vec4 prev = params.reprojection * vec4(clip, depth, 1.0);
		velocity = (prev.xy / prev.w - clip) * 0.5;
	}
	return velocity; // Previous minus current, in UV.
}

void main() {
	ivec2 p = ivec2(gl_FragCoord.xy);
	vec3 center = textureLod(source_color, uv_interp, 0.0).rgb;
	float depth = texelFetch(depth_buffer, p, 0).r;
	vec2 motion = -motion_at(p, depth) * params.shutter; // Current minus previous, over the shutter.
	vec2 motion_px = motion * params.screen_size;
	float length_px = length(motion_px);
	if (length_px < 0.75) {
		frag_color = vec4(center, 1.0);
		return;
	}
	if (length_px > params.max_pixels) {
		motion *= params.max_pixels / length_px;
	}

	// Interleaved gradient noise offsets the samples per pixel; TAA (when on) smooths the steps.
	float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
	vec3 sum = center;
	float weight = 1.0;
	for (uint i = 0u; i < params.samples; i++) {
		float t = (float(i) + noise) / float(params.samples) - 0.5;
		vec2 uv = uv_interp + motion * t;
		ivec2 sp = clamp(ivec2(uv * params.screen_size), ivec2(0), ivec2(params.screen_size) - 1);
		float sample_depth = texelFetch(depth_buffer, sp, 0).r;
		// Reversed depth: smaller is farther. A farther, slower sample does not smear into this pixel.
		float w = 1.0;
		if (sample_depth < depth - 1e-5) {
			float sample_motion = length(motion_at(sp, sample_depth) * params.screen_size * params.shutter);
			w = clamp(sample_motion / max(length_px, 1e-3), 0.0, 1.0);
		}
		sum += textureLod(source_color, uv, 0.0).rgb * w;
		weight += w;
	}
	frag_color = vec4(sum / weight, 1.0);
}
