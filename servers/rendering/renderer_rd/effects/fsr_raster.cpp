/**************************************************************************/
/*  fsr_raster.cpp                                                         */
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

#include "fsr_raster.h"

#include "core/config/project_settings.h"

#include "servers/rendering/renderer_rd/framebuffer_cache_rd.h"
#include "servers/rendering/renderer_rd/storage_rd/material_storage.h"
#include "servers/rendering/renderer_rd/uniform_set_cache_rd.h"

using namespace RendererRD;

FSRRaster::FSRRaster() {
	Vector<String> modes;
	modes.push_back("\n#define MODE_FSR_EASU\n");
	modes.push_back("\n#define MODE_FSR_RCAS\n");
	modes.push_back("\n#define MODE_FSR_EASU\n#define MODE_FSR_HALF\n");
	modes.push_back("\n#define MODE_FSR_RCAS\n#define MODE_FSR_HALF\n");
	modes.push_back("\n#define MODE_FAST\n");
	shader.initialize(modes);
	shader_version = shader.version_create();

	use_half = RD::get_singleton()->has_feature(RD::SUPPORTS_HALF_FLOAT);
	for (uint32_t i = 0; i < 3; i++) {
		const uint32_t mode = i == 2 ? uint32_t(MODE_FAST) : i + (use_half ? MODE_EASU_HALF : MODE_EASU);
		pipelines[i].setup(shader.version_get_shader(shader_version, mode), RD::RENDER_PRIMITIVE_TRIANGLES, RD::PipelineRasterizationState(), RD::PipelineMultisampleState(), RD::PipelineDepthStencilState(), RD::PipelineColorBlendState::create_disabled(), 0);
	}
}

FSRRaster::~FSRRaster() {
	for (uint32_t i = 0; i < 3; i++) {
		pipelines[i].clear();
	}
	shader.version_free(shader_version);
}

void FSRRaster::_draw(uint32_t p_pass, RID p_source, RID p_dest_fb, const PushConstant &p_push_constant) {
	UniformSetCacheRD *uniform_set_cache = UniformSetCacheRD::get_singleton();
	MaterialStorage *material_storage = MaterialStorage::get_singleton();

	RID rd_shader = shader.version_get_shader(shader_version, p_pass == 2 ? uint32_t(MODE_FAST) : p_pass + (use_half ? MODE_EASU_HALF : MODE_EASU));
	ERR_FAIL_COND(rd_shader.is_null());

	RID sampler = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_LINEAR, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RD::Uniform u_source(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, Vector<RID>({ sampler, p_source }));

	RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(p_dest_fb, RD::DRAW_IGNORE_COLOR_ALL);
	RD::get_singleton()->draw_list_bind_render_pipeline(draw_list, pipelines[p_pass].get_render_pipeline(RD::INVALID_ID, RD::get_singleton()->framebuffer_get_format(p_dest_fb), false, RD::get_singleton()->draw_list_get_current_pass()));
	RD::get_singleton()->draw_list_bind_uniform_set(draw_list, uniform_set_cache->get_cache(rd_shader, 0, u_source), 0);
	RD::get_singleton()->draw_list_set_push_constant(draw_list, &p_push_constant, sizeof(PushConstant));
	RD::get_singleton()->draw_list_draw(draw_list, false, 1u, 3u);
	RD::get_singleton()->draw_list_end();
}

void FSRRaster::process(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_source_rd_texture, RID p_destination_texture) {
	const Size2i internal_size = p_render_buffers->get_internal_size();
	const Size2i target_size = p_render_buffers->get_target_size();
	const bool single_pass = GLOBAL_GET_CACHED(bool, "rendering/hikari/post/single_pass_upscale");

	if (single_pass) {
		PushConstant push_constant = {};
		push_constant.resolution_width = internal_size.width;
		push_constant.resolution_height = internal_size.height;
		push_constant.upscaled_width = target_size.width;
		push_constant.upscaled_height = target_size.height;
		push_constant.sharpness = p_render_buffers->get_fsr_sharpness();
		RD::FramebufferPass pass;
		pass.color_attachments.push_back(0);
		RID dest_fb = FramebufferCacheRD::get_singleton()->get_cache_multipass(Vector<RID>{ p_destination_texture }, Vector<RD::FramebufferPass>{ pass }, 1);
		_draw(2, p_source_rd_texture, dest_fb, push_constant);
		return;
	}

	if (!p_render_buffers->has_texture(SNAME("FSRRaster"), SNAME("upscale_texture"))) {
		// Intermediate EASU result; one layer, multiview processes one layer at a time.
		p_render_buffers->create_texture(SNAME("FSRRaster"), SNAME("upscale_texture"), p_render_buffers->get_base_data_format(), RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT, RD::TEXTURE_SAMPLES_1, target_size, 1);
	}
	RID upscale_texture = p_render_buffers->get_texture(SNAME("FSRRaster"), SNAME("upscale_texture"));

	PushConstant push_constant = {};
	push_constant.resolution_width = internal_size.width;
	push_constant.resolution_height = internal_size.height;
	push_constant.upscaled_width = target_size.width;
	push_constant.upscaled_height = target_size.height;
	push_constant.sharpness = p_render_buffers->get_fsr_sharpness();

	_draw(0, p_source_rd_texture, FramebufferCacheRD::get_singleton()->get_cache(upscale_texture), push_constant);

	// An explicit pass, so the destination is never taken for a resolve attachment.
	RD::FramebufferPass pass;
	pass.color_attachments.push_back(0);
	RID dest_fb = FramebufferCacheRD::get_singleton()->get_cache_multipass(Vector<RID>{ p_destination_texture }, Vector<RD::FramebufferPass>{ pass }, 1);
	_draw(1, upscale_texture, dest_fb, push_constant);
}
