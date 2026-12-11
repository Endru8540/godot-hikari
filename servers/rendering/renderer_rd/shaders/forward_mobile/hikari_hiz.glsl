#[compute]

#version 450

#VERSION_DEFINES

// Hikari Hi-Z: a pyramid of the closest depth (the largest value, depth is reversed) of each 2x2 block.
// One dispatch per level: level 0 (half resolution) reads the depth buffer, level N reads level N - 1. A level is ceil(size / 2) of the one above, so every texel of the source is covered by exactly one texel
// of the destination: texel (x, y) of level N covers the texels [2x, 2x + 1] x [2y, 2y + 1] of level N - 1, clamped
// to its size. Consumers address it with integer coordinates (pixel >> (level + 1)), which is exact.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D source;
layout(r32f, set = 1, binding = 0) uniform restrict writeonly image2D dest;

layout(push_constant, std430) uniform Params {
	ivec2 source_size;
	ivec2 dest_size;
}
params;

float fetch(ivec2 p) {
	return texelFetch(source, min(p, params.source_size - 1), 0).r;
}

void main() {
	ivec2 pos = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(pos, params.dest_size))) {
		return;
	}

	ivec2 src = pos * 2;
	float d = max(max(fetch(src), fetch(src + ivec2(1, 0))), max(fetch(src + ivec2(0, 1)), fetch(src + ivec2(1, 1))));
	imageStore(dest, pos, vec4(d));
}
