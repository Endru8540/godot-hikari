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

#include "thirdparty/amd-fsr/ffx_a.h"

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
