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

// Hikari sun rays (light shafts, after "Volumetric Light Scattering as a Post-Process", GPU Gems 3): the sky around the
// sun is smeared toward the sun on the screen, so objects in front of the sun cut it into shafts.
//  MODE_MASK   quarter resolution: the sky color near the sun, zero where geometry hides the sky.
//  MODE_BLUR   quarter resolution: radial blur toward the sun, run twice (long steps, then short steps).
//  MODE_APPLY  full resolution: added to the scene color, before tonemapping.

layout(location = 0) in vec2 uv_interp;
layout(location = 0) out vec4 frag_color;

layout(set = 0, binding = 0) uniform sampler2D source_depth; // MODE_MASK: full resolution depth.
layout(set = 0, binding = 1) uniform sampler2D source_color; // MODE_MASK: scene color. Others: rays.

layout(push_constant, std430) uniform Params {
	vec2 sun_uv;
	float aspect;
	float intensity;
	vec3 sun_color;
	float fade; // 0 when the sun is behind the camera.
	float step_scale; // MODE_BLUR: fraction of the distance to the sun covered by all samples.
	float decay;
	uint samples;
	float radius; // MODE_MASK: size of the glow around the sun, in screen heights.
}
params;

void main() {
	vec2 uv = uv_interp;
#ifdef MODE_MASK
	float depth = textureLod(source_depth, uv, 0.0).r;
	vec2 d = (uv - params.sun_uv) * vec2(params.aspect, 1.0);
	float glow = exp(-dot(d, d) / (params.radius * params.radius));
	vec3 sky = min(textureLod(source_color, uv, 0.0).rgb, vec3(4.0));
	// Reversed depth: the sky is at 0. Only the sky close to the sun feeds the rays (a wide source would smear the
	// whole horizon over the sky).
	float is_sky = depth <= 0.0 ? 1.0 : 0.0;
	float core = glow * glow * glow;
	frag_color = vec4((sky * 0.3 * core + params.sun_color * 0.1 * core) * is_sky, 1.0);
#endif

#ifdef MODE_BLUR
	vec2 delta = (uv - params.sun_uv) * params.step_scale / float(params.samples);
	vec3 sum = vec3(0.0);
	float weight = 1.0;
	float total = 0.0;
	vec2 p = uv;
	for (uint i = 0u; i < params.samples; i++) {
		sum += textureLod(source_color, p, 0.0).rgb * weight;
		total += weight;
		weight *= params.decay;
		p -= delta;
	}
	frag_color = vec4(sum / total, 1.0);
#endif

#ifdef MODE_APPLY
	frag_color = vec4(textureLod(source_color, uv, 0.0).rgb * params.intensity * params.fade, 0.0);
#endif
}
