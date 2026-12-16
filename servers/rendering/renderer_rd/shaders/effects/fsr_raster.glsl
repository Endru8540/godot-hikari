/**************************************************************************/
/*  fsr_raster.glsl                                                       */
/**************************************************************************/
/*                         This file is part of:                          */
/*                             GODOT ENGINE                               */
/*                        https://godotengine.org                         */
/**************************************************************************/
/* Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md). */
/* Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.                  */
/*                                                                        */
/* Permission is hereby granted, free of charge, to any person obtaining  */
/* a copy of this software and associated documentation files (the        */
/* "Software"), to deal in the Software without restriction, including    */
/* without limitation the rights to use, copy, modify, merge, publish,    */
/* distribute, sublicense, and/or sell copies of the Software, and to     */
/* permit persons to whom the Software is furnished to do so, subject to  */
/* the following conditions:                                              */
/*                                                                        */
/* The above copyright notice and this permission notice shall be         */
/* included in all copies or substantial portions of the Software.        */
/*                                                                        */
/* THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,        */
/* EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF     */
/* MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. */
/* IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY   */
/* CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,   */
/* TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE      */
/* SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.                 */
/**************************************************************************/

// FSR 1 as two raster passes (EASU into an intermediate texture, RCAS into the destination), for renderers whose
// render targets are not storage images (Hikari). Same AMD code and constants as fsr_upscale.glsl.
// MODE_FAST: one pass instead of two (Hikari's default on mobile): the four source pixels around each output pixel
// are sharpened with contrast-adaptive weights (the idea of AMD CAS) and blended bilinearly. No intermediate
// texture is written and read back at the output size, which is most of FSR's cost on phones.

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

#define A_GPU
#define A_GLSL

#ifdef MODE_FSR_HALF
#define A_HALF
#endif

#ifndef MODE_FAST
#include "thirdparty/amd-fsr/ffx_a.h"
#endif

layout(set = 0, binding = 0) uniform sampler2D source_image;

layout(location = 0) out vec4 frag_color;

layout(push_constant, std430) uniform Params {
	float resolution_width;
	float resolution_height;
	float upscaled_width;
	float upscaled_height;
	float sharpness;
	int pad0;
	int pad1;
	int pad2;
}
params;

#ifdef MODE_FAST

vec3 fetch(ivec2 p) {
	return texelFetch(source_image, clamp(p, ivec2(0), ivec2(params.resolution_width, params.resolution_height) - 1), 0).rgb;
}

// Sharpens x against its four neighbors, less where the local contrast is already high (no halos, no clipping).
vec3 sharpen(vec3 x, vec3 n, vec3 s, vec3 w, vec3 e, float strength) {
	vec3 mn = min(x, min(min(n, s), min(w, e)));
	vec3 mx = max(x, max(max(n, s), max(w, e)));
	vec3 amp = sqrt(clamp(min(mn, 1.0 - mx) / max(mx, vec3(1e-4)), 0.0, 1.0));
	vec3 weight = -amp * mix(0.125, 0.2, strength);
	return clamp((x + weight * (n + s + w + e)) / (1.0 + 4.0 * weight), 0.0, 1.0);
}

void main() {
	vec2 p = gl_FragCoord.xy * vec2(params.resolution_width, params.resolution_height) / vec2(params.upscaled_width, params.upscaled_height) - 0.5;
	ivec2 b = ivec2(floor(p));
	vec2 f = p - vec2(b);
	// The 4x4 neighborhood without its corners (12 pixels).
	vec3 ta = fetch(b + ivec2(0, -1));
	vec3 tb = fetch(b + ivec2(1, -1));
	vec3 tc = fetch(b + ivec2(-1, 0));
	vec3 td = fetch(b);
	vec3 te = fetch(b + ivec2(1, 0));
	vec3 tf = fetch(b + ivec2(2, 0));
	vec3 tg = fetch(b + ivec2(-1, 1));
	vec3 th = fetch(b + ivec2(0, 1));
	vec3 ti = fetch(b + ivec2(1, 1));
	vec3 tj = fetch(b + ivec2(2, 1));
	vec3 tk = fetch(b + ivec2(0, 2));
	vec3 tl = fetch(b + ivec2(1, 2));
	// Godot's FSR sharpness is in stops: 0 is the strongest.
	float strength = exp2(-params.sharpness);
	vec3 sd = sharpen(td, ta, th, tc, te, strength);
	vec3 se = sharpen(te, tb, ti, td, tf, strength);
	vec3 sh = sharpen(th, td, tk, tg, ti, strength);
	vec3 si = sharpen(ti, te, tl, th, tj, strength);
	frag_color = vec4(mix(mix(sd, se, f.x), mix(sh, si, f.x), f.y), 1.0);
}

#else

AU4 Const0, Const1, Const2, Const3;

#ifdef MODE_FSR_HALF

#define FSR_EASU_H
AH4 FsrEasuRH(AF2 p) {
	return AH4(textureGather(source_image, p, 0));
}
AH4 FsrEasuGH(AF2 p) {
	return AH4(textureGather(source_image, p, 1));
}
AH4 FsrEasuBH(AF2 p) {
	return AH4(textureGather(source_image, p, 2));
}

#define FSR_RCAS_H
AH4 FsrRcasLoadH(ASW2 p) {
	return AH4(texelFetch(source_image, ASU2(p), 0));
}
void FsrRcasInputH(inout AH1 r, inout AH1 g, inout AH1 b) {}

#else

#define FSR_EASU_F
AF4 FsrEasuRF(AF2 p) {
	return textureGather(source_image, p, 0);
}
AF4 FsrEasuGF(AF2 p) {
	return textureGather(source_image, p, 1);
}
AF4 FsrEasuBF(AF2 p) {
	return textureGather(source_image, p, 2);
}

#define FSR_RCAS_F
AF4 FsrRcasLoadF(ASU2 p) {
	return AF4(texelFetch(source_image, ASU2(p), 0));
}
void FsrRcasInputF(inout AF1 r, inout AF1 g, inout AF1 b) {}

#endif

#include "thirdparty/amd-fsr/ffx_fsr1.h"

void main() {
	AU2 pos = AU2(gl_FragCoord.xy);
#ifdef MODE_FSR_EASU
	FsrEasuCon(Const0, Const1, Const2, Const3, params.resolution_width, params.resolution_height, params.resolution_width, params.resolution_height, params.upscaled_width, params.upscaled_height);
#ifdef MODE_FSR_HALF
	AH3 color = AH3(0, 0, 0);
	FsrEasuH(color, pos, Const0, Const1, Const2, Const3);
#else
	AF3 color = AF3(0, 0, 0);
	FsrEasuF(color, pos, Const0, Const1, Const2, Const3);
#endif
#else
	FsrRcasCon(Const0, params.sharpness);
#ifdef MODE_FSR_HALF
	AH3 color = AH3(0, 0, 0);
	FsrRcasH(color.r, color.g, color.b, pos, Const0);
#else
	AF3 color = AF3(0, 0, 0);
	FsrRcasF(color.r, color.g, color.b, pos, Const0);
#endif
#endif
	frag_color = vec4(color, 1.0);
}

#endif
