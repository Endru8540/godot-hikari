/**************************************************************************/
/*  hikari_fx.cpp                                                         */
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

#include "hikari_fx.h"

#include "core/config/project_settings.h"
#include "servers/rendering/renderer_rd/storage_rd/material_storage.h"
#include "servers/rendering/renderer_rd/storage_rd/texture_storage.h"
#include "servers/rendering/renderer_rd/effects/copy_effects.h"
#include "servers/rendering/renderer_rd/framebuffer_cache_rd.h"
#include "servers/rendering/renderer_rd/uniform_set_cache_rd.h"

HikariFX::HikariFX() {
	Vector<String> modes;
	modes.push_back("");

	hiz_shader.initialize(modes);
	hiz_shader_version = hiz_shader.version_create();
	hiz_pipeline = RD::get_singleton()->compute_pipeline_create(hiz_shader.version_get_shader(hiz_shader_version, 0));

	{
		Vector<String> ao_modes;
		ao_modes.push_back("\n#define MODE_AO\n");
		ao_modes.push_back("\n#define MODE_BLUR\n");
		ao_modes.push_back("\n#define MODE_APPLY\n");
		ao_shader.initialize(ao_modes);

		Vector<String> sun_modes;
		sun_modes.push_back("\n#define MODE_MASK\n");
		sun_modes.push_back("\n#define MODE_BLUR\n");
		sun_modes.push_back("\n#define MODE_APPLY\n");
		sun_rays_shader.initialize(sun_modes);

		Vector<String> mb_modes;
		mb_modes.push_back("");
		motion_blur_shader.initialize(mb_modes);
		motion_blur_shader_version = motion_blur_shader.version_create();
		motion_blur_pipeline.setup(motion_blur_shader.version_get_shader(motion_blur_shader_version, 0), RD::RENDER_PRIMITIVE_TRIANGLES, RD::PipelineRasterizationState(), RD::PipelineMultisampleState(), RD::PipelineDepthStencilState(), RD::PipelineColorBlendState::create_disabled(), 0);
		sun_rays_shader_version = sun_rays_shader.version_create();
		RD::PipelineColorBlendState add = RD::PipelineColorBlendState::create_blend();
		add.attachments.write[0].src_color_blend_factor = RD::BLEND_FACTOR_ONE;
		add.attachments.write[0].dst_color_blend_factor = RD::BLEND_FACTOR_ONE;
		add.attachments.write[0].color_blend_op = RD::BLEND_OP_ADD;
		add.attachments.write[0].src_alpha_blend_factor = RD::BLEND_FACTOR_ZERO;
		add.attachments.write[0].dst_alpha_blend_factor = RD::BLEND_FACTOR_ONE;
		add.attachments.write[0].alpha_blend_op = RD::BLEND_OP_ADD;
		for (int i = 0; i < SUN_RAYS_MODE_MAX; i++) {
			sun_rays_pipelines[i].setup(sun_rays_shader.version_get_shader(sun_rays_shader_version, i), RD::RENDER_PRIMITIVE_TRIANGLES, RD::PipelineRasterizationState(), RD::PipelineMultisampleState(), RD::PipelineDepthStencilState(), i == SUN_RAYS_MODE_APPLY ? add : RD::PipelineColorBlendState::create_disabled(), 0);
		}
		ao_shader_version = ao_shader.version_create();

		// Apply: color = color * ao (alpha kept).
		RD::PipelineColorBlendState multiply = RD::PipelineColorBlendState::create_blend();
		multiply.attachments.write[0].src_color_blend_factor = RD::BLEND_FACTOR_DST_COLOR;
		multiply.attachments.write[0].dst_color_blend_factor = RD::BLEND_FACTOR_ZERO;
		multiply.attachments.write[0].color_blend_op = RD::BLEND_OP_ADD;
		multiply.attachments.write[0].src_alpha_blend_factor = RD::BLEND_FACTOR_ZERO;
		multiply.attachments.write[0].dst_alpha_blend_factor = RD::BLEND_FACTOR_ONE;
		multiply.attachments.write[0].alpha_blend_op = RD::BLEND_OP_ADD;
		for (int i = 0; i < AO_MODE_MAX; i++) {
			ao_pipelines[i].setup(ao_shader.version_get_shader(ao_shader_version, i), RD::RENDER_PRIMITIVE_TRIANGLES, RD::PipelineRasterizationState(), RD::PipelineMultisampleState(), RD::PipelineDepthStencilState(), i == AO_MODE_APPLY ? multiply : RD::PipelineColorBlendState::create_disabled(), 0);
		}
	}

	taa_shader.initialize(modes);
	taa_shader_version = taa_shader.version_create();
	taa_pipeline.setup(taa_shader.version_get_shader(taa_shader_version, 0), RD::RENDER_PRIMITIVE_TRIANGLES, RD::PipelineRasterizationState(), RD::PipelineMultisampleState(), RD::PipelineDepthStencilState(), RD::PipelineColorBlendState::create_disabled(), 0);

	debug_shader.initialize(modes);
	debug_shader_version = debug_shader.version_create();
	debug_pipeline.setup(debug_shader.version_get_shader(debug_shader_version, 0), RD::RENDER_PRIMITIVE_TRIANGLES, RD::PipelineRasterizationState(), RD::PipelineMultisampleState(), RD::PipelineDepthStencilState(), RD::PipelineColorBlendState::create_disabled(), 0);
}

HikariFX::~HikariFX() {
	for (int i = 0; i < AO_MODE_MAX; i++) {
		ao_pipelines[i].clear();
	}
	ao_shader.version_free(ao_shader_version);
	for (int i = 0; i < SUN_RAYS_MODE_MAX; i++) {
		sun_rays_pipelines[i].clear();
	}
	sun_rays_shader.version_free(sun_rays_shader_version);
	motion_blur_pipeline.clear();
	motion_blur_shader.version_free(motion_blur_shader_version);
	taa_pipeline.clear();
	taa_shader.version_free(taa_shader_version);
	debug_pipeline.clear();
	debug_shader.version_free(debug_shader_version);
	if (pt_initialized) {
		for (int i = 0; i < PT_MODE_MAX; i++) {
			pt_pipelines[i].clear();
		}
		pt_shader.version_free(pt_shader_version);
		RD::get_singleton()->free_rid(pt_params_buffer);
		RD::get_singleton()->free_rid(pt_shadow_sampler);
		RD::get_singleton()->free_rid(pt_linear_sampler);
	}
	// The compute pipeline is freed with its shader.
	hiz_shader.version_free(hiz_shader_version);
}

uint32_t HikariFX::get_needs() {
	uint32_t needs = 0;

	if (GLOBAL_GET_CACHED(bool, "rendering/hikari/effects/force_buffers")) {
		needs |= NEED_DEPTH | NEED_SURFACE | NEED_HIZ | NEED_VELOCITY;
	}

	if (path_tracing_mode() != PATH_TRACING_OFF) {
		needs |= NEED_DEPTH | NEED_SURFACE | NEED_HIZ | NEED_VELOCITY;
	}

	switch (GLOBAL_GET_CACHED(int, "rendering/hikari/effects/debug_view")) {
		case DEBUG_VIEW_DEPTH:
			needs |= NEED_DEPTH;
			break;
		case DEBUG_VIEW_NORMALS:
		case DEBUG_VIEW_ROUGHNESS:
			needs |= NEED_DEPTH | NEED_SURFACE;
			break;
		case DEBUG_VIEW_HIZ:
			needs |= NEED_DEPTH | NEED_HIZ;
			break;
		case DEBUG_VIEW_VELOCITY:
			needs |= NEED_DEPTH | NEED_VELOCITY;
			break;
		default:
			break;
	}

	// Every buffer is built from depth.
	return needs ? (needs | NEED_DEPTH) : 0;
}

void HikariFX::ensure_surface(Ref<RenderSceneBuffersRD> p_render_buffers) {
	ERR_FAIL_COND(p_render_buffers.is_null());

	if (!p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_SURFACE)) {
		p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_SURFACE, get_surface_format(), RenderSceneBuffersRD::get_color_usage_bits(p_render_buffers->get_msaa_3d() != RSE::VIEWPORT_MSAA_DISABLED, false, false));
	}

	// The albedo buffer is written with the surface buffer (path tracing reads it).
	if (!p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_ALBEDO)) {
		p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_ALBEDO, get_surface_format(), RenderSceneBuffersRD::get_color_usage_bits(p_render_buffers->get_msaa_3d() != RSE::VIEWPORT_MSAA_DISABLED, false, false));
	}
	if (p_render_buffers->get_msaa_3d() != RSE::VIEWPORT_MSAA_DISABLED && !p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_ALBEDO_MSAA)) {
		const uint32_t usage = RenderSceneBuffersRD::get_color_usage_bits(false, true, false) | RenderSceneBuffersRD::get_msaa_transient_usage_bit(false, false);
		p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_ALBEDO_MSAA, get_surface_format(), usage, p_render_buffers->get_texture_samples(), Size2i(), 0, 1, true, true);
	}

	if (p_render_buffers->get_msaa_3d() != RSE::VIEWPORT_MSAA_DISABLED && !p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_SURFACE_MSAA)) {
		// Like the color buffer: only a render pass attachment, resolved inside the pass (when transient MSAA applies).
		const uint32_t usage = RenderSceneBuffersRD::get_color_usage_bits(false, true, false) | RenderSceneBuffersRD::get_msaa_transient_usage_bit(false, false);
		p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_SURFACE_MSAA, get_surface_format(), usage, p_render_buffers->get_texture_samples(), Size2i(), 0, 1, true, true);
	}
}

RID HikariFX::get_surface(Ref<RenderSceneBuffersRD> p_render_buffers) const {
	if (p_render_buffers.is_null() || !p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_SURFACE)) {
		return RID();
	}
	return p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_SURFACE);
}

RID HikariFX::get_surface_msaa(Ref<RenderSceneBuffersRD> p_render_buffers) const {
	if (p_render_buffers.is_null() || !p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_SURFACE_MSAA)) {
		return RID();
	}
	return p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_SURFACE_MSAA);
}

RID HikariFX::get_albedo(Ref<RenderSceneBuffersRD> p_render_buffers) const {
	if (p_render_buffers.is_null() || !p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_ALBEDO)) {
		return RID();
	}
	return p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_ALBEDO);
}

RID HikariFX::get_albedo_msaa(Ref<RenderSceneBuffersRD> p_render_buffers) const {
	if (p_render_buffers.is_null() || !p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_ALBEDO_MSAA)) {
		return RID();
	}
	return p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_ALBEDO_MSAA);
}

uint32_t HikariFX::_hiz_level_count(const Size2i &p_internal_size) {
	// Level 0 is half the internal size; stop once the largest side would drop below 8 texels.
	Size2i size((p_internal_size.x + 1) / 2, (p_internal_size.y + 1) / 2);
	uint32_t levels = 1;
	while (levels < HIZ_MAX_LEVELS && MAX(size.x, size.y) >= 16) {
		size = Size2i((size.x + 1) / 2, (size.y + 1) / 2);
		levels++;
	}
	return levels;
}

void HikariFX::build_hiz(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth) {
	ERR_FAIL_COND(p_render_buffers.is_null());
	ERR_FAIL_COND(p_depth.is_null());

	UniformSetCacheRD *uniform_set_cache = UniformSetCacheRD::get_singleton();
	RendererRD::MaterialStorage *material_storage = RendererRD::MaterialStorage::get_singleton();

	const Size2i internal_size = p_render_buffers->get_internal_size();
	const uint32_t levels = _hiz_level_count(internal_size);
	const Size2i level0_size((internal_size.x + 1) / 2, (internal_size.y + 1) / 2);

	if (!p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_HIZ)) {
		p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_HIZ, RD::DATA_FORMAT_R32_SFLOAT, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_STORAGE_BIT, RD::TEXTURE_SAMPLES_1, level0_size, 1, levels);
	}

	RID sampler = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_NEAREST, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RID shader = hiz_shader.version_get_shader(hiz_shader_version, 0);

	RD::get_singleton()->draw_command_begin_label("Hikari Hi-Z");
	RD::ComputeListID compute_list = RD::get_singleton()->compute_list_begin();
	RD::get_singleton()->compute_list_bind_compute_pipeline(compute_list, hiz_pipeline);

	Size2i source_size = internal_size;
	RID source = p_depth;
	for (uint32_t i = 0; i < levels; i++) {
		RID dest = p_render_buffers->get_texture_slice(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_HIZ, 0, i);
		Size2i dest_size = p_render_buffers->get_texture_slice_size(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_HIZ, i);

		RD::Uniform u_source(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, Vector<RID>({ sampler, source }));
		RD::Uniform u_dest(RD::UNIFORM_TYPE_IMAGE, 0, Vector<RID>({ dest }));

		HizPushConstant push_constant;
		push_constant.source_size[0] = source_size.x;
		push_constant.source_size[1] = source_size.y;
		push_constant.dest_size[0] = dest_size.x;
		push_constant.dest_size[1] = dest_size.y;

		if (i > 0) {
			RD::get_singleton()->compute_list_add_barrier(compute_list);
		}
		RD::get_singleton()->compute_list_bind_uniform_set(compute_list, uniform_set_cache->get_cache(shader, 0, u_source), 0);
		RD::get_singleton()->compute_list_bind_uniform_set(compute_list, uniform_set_cache->get_cache(shader, 1, u_dest), 1);
		RD::get_singleton()->compute_list_set_push_constant(compute_list, &push_constant, sizeof(HizPushConstant));
		RD::get_singleton()->compute_list_dispatch_threads(compute_list, dest_size.x, dest_size.y, 1);

		source = dest;
		source_size = dest_size;
	}

	RD::get_singleton()->compute_list_end();
	RD::get_singleton()->draw_command_end_label();
}

RID HikariFX::get_hiz(Ref<RenderSceneBuffersRD> p_render_buffers) const {
	if (p_render_buffers.is_null() || !p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_HIZ)) {
		return RID();
	}
	return p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_HIZ);
}

uint32_t HikariFX::get_hiz_levels(Ref<RenderSceneBuffersRD> p_render_buffers) const {
	if (get_hiz(p_render_buffers).is_null()) {
		return 0;
	}
	return _hiz_level_count(p_render_buffers->get_internal_size());
}

void HikariFX::ao(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth, RID p_color_target, const Projection &p_projection, const AOSettings &p_settings) {
	ERR_FAIL_COND(p_render_buffers.is_null() || p_depth.is_null() || p_color_target.is_null());
	RID surface = get_surface(p_render_buffers);
	ERR_FAIL_COND(surface.is_null());

	UniformSetCacheRD *uniform_set_cache = UniformSetCacheRD::get_singleton();
	RendererRD::MaterialStorage *material_storage = RendererRD::MaterialStorage::get_singleton();

	const Size2i full_size = p_render_buffers->get_internal_size();
	const Size2i half_size = Size2i(MAX(1, (full_size.x + 1) / 2), MAX(1, (full_size.y + 1) / 2));
	const StringName raw_name = SNAME("ao_raw");
	const StringName blurred_name = SNAME("ao");
	for (const StringName &name : { raw_name, blurred_name }) {
		if (!p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, name)) {
			p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, name, RD::DATA_FORMAT_R16G16_SFLOAT, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT, RD::TEXTURE_SAMPLES_1, half_size);
		}
	}
	RID raw = p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, raw_name);
	RID blurred = p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, blurred_name);

	// Quality: slices and steps per side. Low is meant for phones.
	static const uint32_t quality_slices[3] = { 1, 2, 3 };
	static const uint32_t quality_steps[3] = { 4, 4, 6 };
	const int quality = CLAMP(p_settings.quality, 0, 2);

	AOPushConstant push_constant = {};
	RendererRD::MaterialStorage::store_camera(p_projection.inverse(), push_constant.inv_projection);
	push_constant.full_size[0] = full_size.x;
	push_constant.full_size[1] = full_size.y;
	push_constant.half_size[0] = half_size.x;
	push_constant.half_size[1] = half_size.y;
	push_constant.radius = MAX(p_settings.radius, 0.01f);
	push_constant.intensity = p_settings.intensity;
	push_constant.power = p_settings.power;
	push_constant.sharpness = CLAMP(p_settings.sharpness, 0.0f, 1.0f);
	push_constant.slices = quality_slices[quality];
	push_constant.steps = quality_steps[quality];
	push_constant.frame = p_settings.frame;
	push_constant.flags = p_settings.exclude_dynamic ? 1 : 0;
	// Pixels per view unit at depth 1: half the viewport height times the vertical focal scale.
	push_constant.proj_scale = 0.5f * full_size.y * Math::abs(p_projection.columns[1][1]);

	RID nearest = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_NEAREST, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RID black = RendererRD::TextureStorage::get_singleton()->texture_rd_get_default(RendererRD::TextureStorage::DEFAULT_RD_TEXTURE_BLACK);

	struct Pass {
		AOMode mode;
		RID depth;
		RID ao_source;
		RID target;
	};
	const Pass passes[3] = {
		{ AO_MODE_AO, p_depth, black, raw },
		{ AO_MODE_BLUR, p_depth, raw, blurred },
		{ AO_MODE_APPLY, p_depth, blurred, p_color_target },
	};

	RD::get_singleton()->draw_command_begin_label("Hikari AO");
	for (const Pass &pass : passes) {
		RID shader = ao_shader.version_get_shader(ao_shader_version, pass.mode);
		RID fb = FramebufferCacheRD::get_singleton()->get_cache(pass.target);
		RD::Uniform u_depth(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, Vector<RID>({ nearest, pass.depth }));
		RD::Uniform u_surface(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, Vector<RID>({ nearest, surface }));
		RD::Uniform u_ao(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, Vector<RID>({ nearest, pass.ao_source }));

		// The apply pass blends into the existing color; the others overwrite every pixel.
		RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(fb, pass.mode == AO_MODE_APPLY ? RD::DRAW_DEFAULT_ALL : RD::DRAW_IGNORE_COLOR_ALL);
		RD::get_singleton()->draw_list_bind_render_pipeline(draw_list, ao_pipelines[pass.mode].get_render_pipeline(RD::INVALID_ID, RD::get_singleton()->framebuffer_get_format(fb), false, RD::get_singleton()->draw_list_get_current_pass()));
		RD::get_singleton()->draw_list_bind_uniform_set(draw_list, uniform_set_cache->get_cache(shader, 0, u_depth, u_surface, u_ao), 0);
		RD::get_singleton()->draw_list_set_push_constant(draw_list, &push_constant, sizeof(AOPushConstant));
		RD::get_singleton()->draw_list_draw(draw_list, false, 1u, 3u);
		RD::get_singleton()->draw_list_end();
	}
	RD::get_singleton()->draw_command_end_label();
}

bool HikariFX::sun_rays_enabled() {
	return GLOBAL_GET_CACHED(bool, "rendering/hikari/effects/sun_rays/enabled");
}

void HikariFX::sun_rays(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth, RID p_color, const Projection &p_projection, const Vector3 &p_sun_direction, const Color &p_sun_color, float p_sun_elevation) {
	ERR_FAIL_COND(p_render_buffers.is_null() || p_depth.is_null() || p_color.is_null());

	// Where the sun is on screen; rays fade out as it goes behind the camera.
	const Vector3 dir = p_sun_direction.normalized();
	const float fade = CLAMP((-dir.z - 0.05f) / 0.3f, 0.0f, 1.0f) * CLAMP((p_sun_elevation + 0.01f) / 0.06f, 0.0f, 1.0f);
	if (fade <= 0.0f) {
		return;
	}
	const Plane clip = p_projection.xform4(Plane(dir.x, dir.y, dir.z, 0.0f));
	if (clip.d <= 0.0f) {
		return;
	}
	const Vector2 sun_uv = Vector2(clip.normal.x / clip.d, clip.normal.y / clip.d) * 0.5f + Vector2(0.5f, 0.5f);

	UniformSetCacheRD *uniform_set_cache = UniformSetCacheRD::get_singleton();
	RendererRD::MaterialStorage *material_storage = RendererRD::MaterialStorage::get_singleton();
	const Size2i full_size = p_render_buffers->get_internal_size();
	const Size2i ray_size = Size2i(MAX(1, full_size.x / 4), MAX(1, full_size.y / 4));
	const StringName names[2] = { SNAME("sun_rays_a"), SNAME("sun_rays_b") };
	for (const StringName &name : names) {
		if (!p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, name)) {
			p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, name, RD::DATA_FORMAT_R16G16B16A16_SFLOAT, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT, RD::TEXTURE_SAMPLES_1, ray_size);
		}
	}
	RID a = p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, names[0]);
	RID b = p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, names[1]);

	SunRaysPushConstant push_constant = {};
	push_constant.sun_uv[0] = sun_uv.x;
	push_constant.sun_uv[1] = sun_uv.y;
	push_constant.aspect = float(full_size.x) / float(full_size.y);
	push_constant.intensity = GLOBAL_GET_CACHED(float, "rendering/hikari/effects/sun_rays/intensity");
	// The scene color is stored divided by the luminance multiplier (mobile UNORM buffers); the sun term must match.
	const float inv_luminance = 1.0f / p_render_buffers->get_luminance_multiplier();
	push_constant.sun_color[0] = p_sun_color.r * inv_luminance;
	push_constant.sun_color[1] = p_sun_color.g * inv_luminance;
	push_constant.sun_color[2] = p_sun_color.b * inv_luminance;
	push_constant.fade = fade;
	push_constant.decay = 0.97f;
	push_constant.samples = 16;
	push_constant.radius = 0.35f;

	RID linear = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_LINEAR, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RID nearest = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_NEAREST, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	const float length = CLAMP(GLOBAL_GET_CACHED(float, "rendering/hikari/effects/sun_rays/length"), 0.0f, 1.0f);

	struct Pass {
		SunRaysMode mode;
		RID depth;
		RID source;
		RID target;
		float step_scale;
	};
	// Two blur passes: long steps spread the light, short steps fill the gaps between them (16 x 16 samples).
	const Pass passes[4] = {
		{ SUN_RAYS_MODE_MASK, p_depth, p_color, a, 0.0f },
		{ SUN_RAYS_MODE_BLUR, p_depth, a, b, length },
		{ SUN_RAYS_MODE_BLUR, p_depth, b, a, length / 16.0f },
		{ SUN_RAYS_MODE_APPLY, p_depth, a, p_color, 0.0f },
	};

	RD::get_singleton()->draw_command_begin_label("Hikari Sun Rays");
	for (const Pass &pass : passes) {
		push_constant.step_scale = pass.step_scale;
		RID shader = sun_rays_shader.version_get_shader(sun_rays_shader_version, pass.mode);
		RID fb = FramebufferCacheRD::get_singleton()->get_cache(pass.target);
		RD::Uniform u_depth(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, Vector<RID>({ nearest, pass.depth }));
		RD::Uniform u_source(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, Vector<RID>({ linear, pass.source }));
		RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(fb, pass.mode == SUN_RAYS_MODE_APPLY ? RD::DRAW_DEFAULT_ALL : RD::DRAW_IGNORE_COLOR_ALL);
		RD::get_singleton()->draw_list_bind_render_pipeline(draw_list, sun_rays_pipelines[pass.mode].get_render_pipeline(RD::INVALID_ID, RD::get_singleton()->framebuffer_get_format(fb), false, RD::get_singleton()->draw_list_get_current_pass()));
		RD::get_singleton()->draw_list_bind_uniform_set(draw_list, uniform_set_cache->get_cache(shader, 0, u_depth, u_source), 0);
		RD::get_singleton()->draw_list_set_push_constant(draw_list, &push_constant, sizeof(SunRaysPushConstant));
		RD::get_singleton()->draw_list_draw(draw_list, false, 1u, 3u);
		RD::get_singleton()->draw_list_end();
	}
	RD::get_singleton()->draw_command_end_label();
}

RID HikariFX::taa_resolve(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth, RID p_velocity, const Projection &p_reprojection, const Vector2 &p_jitter, bool p_copy_to_internal) {
	ERR_FAIL_COND_V(p_render_buffers.is_null() || p_depth.is_null() || p_velocity.is_null(), RID());

	UniformSetCacheRD *uniform_set_cache = UniformSetCacheRD::get_singleton();
	RendererRD::MaterialStorage *material_storage = RendererRD::MaterialStorage::get_singleton();

	static const StringName taa_data_name = SNAME("hikari_taa");
	Ref<TAAData> data;
	if (p_render_buffers->has_custom_data(taa_data_name)) {
		data = p_render_buffers->get_custom_data(taa_data_name);
	} else {
		data.instantiate();
		p_render_buffers->set_custom_data(taa_data_name, data);
	}

	// Two history textures, used in turn: the resolve reads the last result and writes the other one, which is then
	// copied into the internal color texture for post processing (the history must stay untouched by DOF and such).
	const StringName names[2] = { SNAME("taa_history_0"), SNAME("taa_history_1") };
	for (uint32_t i = 0; i < 2; i++) {
		if (!p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, names[i])) {
			p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, names[i], p_render_buffers->get_base_data_format(), RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT);
			data->valid = false;
		}
	}
	RID history = p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, names[data->current]);
	RID result = p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, names[1 - data->current]);
	RID internal = p_render_buffers->get_internal_texture();

	const Size2i size = p_render_buffers->get_internal_size();
	TAAPushConstant push_constant = {};
	RendererRD::MaterialStorage::store_camera(p_reprojection, push_constant.reprojection);
	push_constant.screen_size[0] = size.x;
	push_constant.screen_size[1] = size.y;
	push_constant.jitter[0] = p_jitter.x;
	push_constant.jitter[1] = p_jitter.y;
	push_constant.blend_min = 0.1;
	push_constant.history_valid = data->valid ? 1.0 : 0.0;

	RID nearest = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_NEAREST, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RID linear = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_LINEAR, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RD::Uniform u_current(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, Vector<RID>({ nearest, internal }));
	RD::Uniform u_history(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, Vector<RID>({ linear, history }));
	RD::Uniform u_velocity(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, Vector<RID>({ nearest, p_velocity }));
	RD::Uniform u_depth(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, Vector<RID>({ nearest, p_depth }));

	RID shader = taa_shader.version_get_shader(taa_shader_version, 0);
	RID result_fb = FramebufferCacheRD::get_singleton()->get_cache(result);

	RD::get_singleton()->draw_command_begin_label("Hikari TAA");
	RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(result_fb, RD::DRAW_IGNORE_COLOR_ALL);
	RD::get_singleton()->draw_list_bind_render_pipeline(draw_list, taa_pipeline.get_render_pipeline(RD::INVALID_ID, RD::get_singleton()->framebuffer_get_format(result_fb), false, RD::get_singleton()->draw_list_get_current_pass()));
	RD::get_singleton()->draw_list_bind_uniform_set(draw_list, uniform_set_cache->get_cache(shader, 0, u_current, u_history, u_velocity, u_depth), 0);
	RD::get_singleton()->draw_list_set_push_constant(draw_list, &push_constant, sizeof(TAAPushConstant));
	RD::get_singleton()->draw_list_draw(draw_list, false, 1u, 3u);
	RD::get_singleton()->draw_list_end();

	if (p_copy_to_internal) {
		RendererRD::CopyEffects::get_singleton()->copy_to_fb_rect(result, FramebufferCacheRD::get_singleton()->get_cache(internal), Rect2i(Point2i(), size));
	}
	RD::get_singleton()->draw_command_end_label();

	data->current = 1 - data->current;
	data->valid = true;
	return result;
}

float HikariFX::motion_blur_shutter() {
	return GLOBAL_GET_CACHED(float, "rendering/hikari/post/motion_blur");
}

void HikariFX::motion_blur(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_source, RID p_depth, RID p_velocity, const Projection &p_reprojection, const Vector2 &p_jitter) {
	ERR_FAIL_COND(p_render_buffers.is_null() || p_depth.is_null() || p_velocity.is_null());
	UniformSetCacheRD *uniform_set_cache = UniformSetCacheRD::get_singleton();
	RendererRD::MaterialStorage *material_storage = RendererRD::MaterialStorage::get_singleton();
	RID internal = p_render_buffers->get_internal_texture();
	const Size2i size = p_render_buffers->get_internal_size();

	RID source = p_source;
	if (source.is_null()) {
		if (!p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, SNAME("motion_blur_source"))) {
			p_render_buffers->create_texture(RB_SCOPE_HIKARI_FX, SNAME("motion_blur_source"), p_render_buffers->get_base_data_format(), RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT);
		}
		source = p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, SNAME("motion_blur_source"));
		RendererRD::CopyEffects::get_singleton()->copy_to_fb_rect(internal, FramebufferCacheRD::get_singleton()->get_cache(source), Rect2i(Point2i(), size));
	}

	MotionBlurPushConstant push_constant = {};
	RendererRD::MaterialStorage::store_camera(p_reprojection, push_constant.reprojection);
	push_constant.screen_size[0] = size.x;
	push_constant.screen_size[1] = size.y;
	push_constant.jitter[0] = p_jitter.x;
	push_constant.jitter[1] = p_jitter.y;
	push_constant.shutter = CLAMP(motion_blur_shutter(), 0.0f, 1.0f);
	// Longest blur: 6% of the screen height.
	push_constant.max_pixels = MAX(8.0f, size.y * 0.06f);
	push_constant.samples = GLOBAL_GET_CACHED(int, "rendering/hikari/post/motion_blur_samples");

	RID nearest = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_NEAREST, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RID linear = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_LINEAR, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RD::Uniform u_source(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, Vector<RID>({ linear, source }));
	RD::Uniform u_velocity(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, Vector<RID>({ nearest, p_velocity }));
	RD::Uniform u_depth(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, Vector<RID>({ nearest, p_depth }));
	RID shader = motion_blur_shader.version_get_shader(motion_blur_shader_version, 0);
	RID fb = FramebufferCacheRD::get_singleton()->get_cache(internal);

	RD::get_singleton()->draw_command_begin_label("Hikari Motion Blur");
	RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(fb, RD::DRAW_IGNORE_COLOR_ALL);
	RD::get_singleton()->draw_list_bind_render_pipeline(draw_list, motion_blur_pipeline.get_render_pipeline(RD::INVALID_ID, RD::get_singleton()->framebuffer_get_format(fb), false, RD::get_singleton()->draw_list_get_current_pass()));
	RD::get_singleton()->draw_list_bind_uniform_set(draw_list, uniform_set_cache->get_cache(shader, 0, u_source, u_velocity, u_depth), 0);
	RD::get_singleton()->draw_list_set_push_constant(draw_list, &push_constant, sizeof(MotionBlurPushConstant));
	RD::get_singleton()->draw_list_draw(draw_list, false, 1u, 3u);
	RD::get_singleton()->draw_list_end();
	RD::get_singleton()->draw_command_end_label();
}

void HikariFX::debug_draw(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth, const Projection &p_projection, float p_z_far) {
	const int view = GLOBAL_GET_CACHED(int, "rendering/hikari/effects/debug_view");
	if (view <= DEBUG_VIEW_DISABLED || view >= DEBUG_VIEW_MAX || p_render_buffers.is_null() || p_depth.is_null()) {
		return;
	}

	RendererRD::TextureStorage *texture_storage = RendererRD::TextureStorage::get_singleton();
	RendererRD::MaterialStorage *material_storage = RendererRD::MaterialStorage::get_singleton();
	UniformSetCacheRD *uniform_set_cache = UniformSetCacheRD::get_singleton();

	RID render_target = p_render_buffers->get_render_target();
	RID dest_fb = texture_storage->render_target_get_rd_framebuffer(render_target);
	if (dest_fb.is_null()) {
		return;
	}

	RID black = texture_storage->texture_rd_get_default(RendererRD::TextureStorage::DEFAULT_RD_TEXTURE_BLACK);
	RID hiz = get_hiz(p_render_buffers);
	RID surface = get_surface(p_render_buffers);
	RID velocity = p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_VELOCITY) ? p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, RB_TEX_HIKARI_VELOCITY) : RID();
	RID ao_texture = p_render_buffers->has_texture(RB_SCOPE_HIKARI_FX, SNAME("ao")) ? p_render_buffers->get_texture(RB_SCOPE_HIKARI_FX, SNAME("ao")) : RID();

	DebugPushConstant push_constant = {};
	RendererRD::MaterialStorage::store_camera(p_projection.inverse(), push_constant.inv_projection);
	const Size2i internal_size = p_render_buffers->get_internal_size();
	push_constant.screen_size[0] = internal_size.x;
	push_constant.screen_size[1] = internal_size.y;
	push_constant.view = uint32_t(view);
	push_constant.hiz_level = hiz.is_valid() ? MIN(uint32_t(GLOBAL_GET_CACHED(int, "rendering/hikari/effects/debug_hiz_level")), get_hiz_levels(p_render_buffers) - 1) : 0;
	push_constant.has_surface = surface.is_valid();
	push_constant.z_far = p_z_far;

	RID sampler = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_NEAREST, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RD::Uniform u_depth(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, Vector<RID>({ sampler, p_depth }));
	RD::Uniform u_hiz(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, Vector<RID>({ sampler, hiz.is_valid() ? hiz : black }));
	RD::Uniform u_surface(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, Vector<RID>({ sampler, surface.is_valid() ? surface : black }));
	RD::Uniform u_velocity(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, Vector<RID>({ sampler, velocity.is_valid() ? velocity : black }));
	RD::Uniform u_ao(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4, Vector<RID>({ sampler, ao_texture.is_valid() ? ao_texture : black }));

	RID shader = debug_shader.version_get_shader(debug_shader_version, 0);

	RD::get_singleton()->draw_command_begin_label("Hikari FX Debug");
	RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(dest_fb);
	RD::get_singleton()->draw_list_bind_render_pipeline(draw_list, debug_pipeline.get_render_pipeline(RD::INVALID_ID, RD::get_singleton()->framebuffer_get_format(dest_fb), false, RD::get_singleton()->draw_list_get_current_pass()));
	RD::get_singleton()->draw_list_bind_uniform_set(draw_list, uniform_set_cache->get_cache(shader, 0, u_depth, u_hiz, u_surface, u_velocity, u_ao), 0);
	RD::get_singleton()->draw_list_set_push_constant(draw_list, &push_constant, sizeof(DebugPushConstant));
	RD::get_singleton()->draw_list_draw(draw_list, false, 1u, 3u);
	RD::get_singleton()->draw_list_end();
	RD::get_singleton()->draw_command_end_label();
}

int HikariFX::path_tracing_mode() {
	return CLAMP(GLOBAL_GET_CACHED(int, "rendering/hikari/effects/path_tracing/mode"), 0, 2);
}

void HikariFX::_pt_initialize(uint32_t p_max_directional_lights, bool p_radiance_is_array) {
	Vector<String> pt_modes;
	pt_modes.push_back("\n#define MODE_TRACE\n");
	pt_modes.push_back("\n#define MODE_TEMPORAL\n");
	pt_modes.push_back("\n#define MODE_DENOISE\n");
	pt_modes.push_back("\n#define MODE_APPLY\n");
	String defines = "\n#define MAX_DIRECTIONAL_LIGHT_DATA_STRUCTS " + itos(p_max_directional_lights) + "\n";
	if (p_radiance_is_array) {
		defines += "\n#define USE_RADIANCE_OCTMAP_ARRAY\n";
	}
	// The scene data block is a persistent dynamic buffer (a new offset per upload), as in the scene shaders.
	Vector<uint64_t> dynamic_buffers;
	dynamic_buffers.push_back(ShaderRD::DynamicBuffer::encode(0, 0));
	pt_shader.initialize(pt_modes, defines, Vector<RD::PipelineImmutableSampler>(), dynamic_buffers);
	pt_shader_version = pt_shader.version_create();

	// Apply: color = src + dst * src_alpha (hybrid: bounce light added, color times sky occlusion; pure: replaced,
	// fading back to the shaded color far away). Alpha kept.
	RD::PipelineColorBlendState apply = RD::PipelineColorBlendState::create_blend();
	apply.attachments.write[0].src_color_blend_factor = RD::BLEND_FACTOR_ONE;
	apply.attachments.write[0].dst_color_blend_factor = RD::BLEND_FACTOR_SRC_ALPHA;
	apply.attachments.write[0].color_blend_op = RD::BLEND_OP_ADD;
	apply.attachments.write[0].src_alpha_blend_factor = RD::BLEND_FACTOR_ZERO;
	apply.attachments.write[0].dst_alpha_blend_factor = RD::BLEND_FACTOR_ONE;
	apply.attachments.write[0].alpha_blend_op = RD::BLEND_OP_ADD;
	for (int i = 0; i < PT_MODE_MAX; i++) {
		pt_pipelines[i].setup(pt_shader.version_get_shader(pt_shader_version, i), RD::RENDER_PRIMITIVE_TRIANGLES, RD::PipelineRasterizationState(), RD::PipelineMultisampleState(), RD::PipelineDepthStencilState(), i == PT_MODE_APPLY ? apply : RD::PipelineColorBlendState::create_disabled(), 0);
	}

	pt_params_buffer = RD::get_singleton()->uniform_buffer_create(sizeof(PTParams));

	RD::SamplerState shadow;
	shadow.mag_filter = RD::SAMPLER_FILTER_LINEAR;
	shadow.min_filter = RD::SAMPLER_FILTER_LINEAR;
	shadow.enable_compare = true;
	shadow.compare_op = RD::COMPARE_OP_GREATER;
	pt_shadow_sampler = RD::get_singleton()->sampler_create(shadow);

	RD::SamplerState linear;
	linear.mag_filter = RD::SAMPLER_FILTER_LINEAR;
	linear.min_filter = RD::SAMPLER_FILTER_LINEAR;
	linear.mip_filter = RD::SAMPLER_FILTER_LINEAR;
	linear.repeat_u = RD::SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE;
	linear.repeat_v = RD::SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE;
	linear.repeat_w = RD::SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE;
	pt_linear_sampler = RD::get_singleton()->sampler_create(linear);

	pt_initialized = true;
}

void HikariFX::path_trace(Ref<RenderSceneBuffersRD> p_render_buffers, const PathTraceInput &p_input) {
	ERR_FAIL_COND(p_render_buffers.is_null() || p_input.depth.is_null() || p_input.opaque_color.is_null() || p_input.velocity.is_null());
	RID surface = get_surface(p_render_buffers);
	RID albedo = get_albedo(p_render_buffers);
	RID hiz = get_hiz(p_render_buffers);
	ERR_FAIL_COND(surface.is_null() || albedo.is_null() || hiz.is_null());
	const int mode = path_tracing_mode();
	if (mode == PATH_TRACING_OFF) {
		return;
	}
	if (!pt_initialized) {
		_pt_initialize(p_input.max_directional_lights, p_input.radiance_is_array);
	}

	UniformSetCacheRD *uniform_set_cache = UniformSetCacheRD::get_singleton();
	RendererRD::MaterialStorage *material_storage = RendererRD::MaterialStorage::get_singleton();
	RendererRD::TextureStorage *texture_storage = RendererRD::TextureStorage::get_singleton();

	static const StringName data_name = SNAME("hikari_path_trace");
	Ref<PTData> data;
	if (p_render_buffers->has_custom_data(data_name)) {
		data = p_render_buffers->get_custom_data(data_name);
	} else {
		data.instantiate();
		p_render_buffers->set_custom_data(data_name, data);
	}

	const Size2i full_size = p_render_buffers->get_internal_size();
	const int divisor = CLAMP(GLOBAL_GET_CACHED(int, "rendering/hikari/effects/path_tracing/resolution_divisor"), 1, 8);
	const Size2i trace_size(MAX(1, (full_size.x + divisor - 1) / divisor), MAX(1, (full_size.y + divisor - 1) / divisor));

	// Trace target, two history textures (in turn) and a scratch texture for the denoiser.
	// Own scope, so a new resolution divisor can drop them all at once.
	static const StringName scope = SNAME("hikari_pt");
	const StringName names[4] = { SNAME("pt_trace"), SNAME("pt_history_0"), SNAME("pt_history_1"), SNAME("pt_denoise") };
	if (p_render_buffers->has_texture(scope, names[0]) && p_render_buffers->get_texture_slice_size(scope, names[0], 0) != trace_size) {
		p_render_buffers->clear_context(scope);
	}
	for (const StringName &name : names) {
		if (!p_render_buffers->has_texture(scope, name)) {
			p_render_buffers->create_texture(scope, name, RD::DATA_FORMAT_R16G16B16A16_SFLOAT, RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT, RD::TEXTURE_SAMPLES_1, trace_size);
			data->valid = false;
		}
	}
	if (data->mode != mode) {
		data->valid = false; // Hybrid and pure keep different light in the history.
		data->mode = mode;
	}
	RID trace = p_render_buffers->get_texture(scope, names[0]);
	RID history = p_render_buffers->get_texture(scope, names[1 + data->current]);
	RID accumulated = p_render_buffers->get_texture(scope, names[2 - data->current]);
	RID scratch = p_render_buffers->get_texture(scope, names[3]);

	PTParams params = {};
	RendererRD::MaterialStorage::store_camera(p_input.reprojection, params.reprojection);
	params.size[0] = full_size.x;
	params.size[1] = full_size.y;
	params.size[2] = trace_size.x;
	params.size[3] = trace_size.y;
	const Vector3 sun = p_input.sun_direction_view.normalized();
	params.sun[0] = sun.x;
	params.sun[1] = sun.y;
	params.sun[2] = sun.z;
	params.sun[3] = p_input.sun_shadows ? 1.0f : 0.0f;
	const float inv_luminance = 1.0f / MAX(p_input.luminance_multiplier, 1e-4f);
	params.sun_color[0] = p_input.sun_color.r * inv_luminance;
	params.sun_color[1] = p_input.sun_color.g * inv_luminance;
	params.sun_color[2] = p_input.sun_color.b * inv_luminance;
	params.sky[0] = p_input.radiance_lod;
	params.sky[1] = p_input.sky_scale * inv_luminance;
	params.trace[0] = float(data->frame);
	params.trace[1] = float(CLAMP(GLOBAL_GET_CACHED(int, "rendering/hikari/effects/path_tracing/steps"), 4, 64));
	params.trace[2] = data->valid ? 1.0f : 0.0f;
	params.trace[3] = float(get_hiz_levels(p_render_buffers));
	params.look[0] = float(mode);
	params.look[1] = GLOBAL_GET_CACHED(float, "rendering/hikari/effects/path_tracing/bounce_strength");
	params.look[2] = GLOBAL_GET_CACHED(float, "rendering/hikari/effects/path_tracing/occlusion_strength");
	params.look[3] = GLOBAL_GET_CACHED(float, "rendering/hikari/effects/path_tracing/max_ray_length");
	params.fade[0] = GLOBAL_GET_CACHED(float, "rendering/hikari/effects/path_tracing/pure_fade_start");
	params.fade[1] = MAX(params.fade[0] + 1.0f, GLOBAL_GET_CACHED(float, "rendering/hikari/effects/path_tracing/pure_fade_end"));
	params.fade[2] = p_input.character_shadow_on ? 1.0f : 0.0f;
	RD::get_singleton()->buffer_update(pt_params_buffer, 0, sizeof(PTParams), &params);

	RID nearest = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_NEAREST, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RID nearest_mip = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_NEAREST_WITH_MIPMAPS, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RID linear = material_storage->sampler_rd_get_default(RSE::CANVAS_ITEM_TEXTURE_FILTER_LINEAR, RSE::CANVAS_ITEM_TEXTURE_REPEAT_DISABLED);
	RID radiance = p_input.radiance;
	if (radiance.is_null()) {
		radiance = texture_storage->texture_rd_get_default(p_input.radiance_is_array ? RendererRD::TextureStorage::DEFAULT_RD_TEXTURE_2D_ARRAY_BLACK : RendererRD::TextureStorage::DEFAULT_RD_TEXTURE_BLACK);
	}
	RID shadow_atlas = p_input.shadow_atlas;
	RID character_shadow = p_input.character_shadow.is_valid() ? p_input.character_shadow : shadow_atlas;
	if (shadow_atlas.is_null()) {
		// No directional shadows: any depth-capable texture works, the shader does not read it then.
		params.sun[3] = 0.0f;
		RD::get_singleton()->buffer_update(pt_params_buffer, 0, sizeof(PTParams), &params);
		shadow_atlas = texture_storage->texture_rd_get_default(RendererRD::TextureStorage::DEFAULT_RD_TEXTURE_DEPTH);
		character_shadow = shadow_atlas;
	}
	if (character_shadow.is_null()) {
		character_shadow = shadow_atlas;
	}

	struct Pass {
		PTMode mode;
		RID history;
		RID source;
		RID target;
		float step;
	};
	// Trace -> temporal (history -> accumulated) -> denoise twice (accumulated -> scratch -> trace) -> apply.
	// The accumulated texture stays untouched for the next frame's history.
	const Pass passes[5] = {
		{ PT_MODE_TRACE, history, trace, trace, 0.0f },
		{ PT_MODE_TEMPORAL, history, trace, accumulated, 0.0f },
		{ PT_MODE_DENOISE, history, accumulated, scratch, 1.0f },
		{ PT_MODE_DENOISE, history, scratch, trace, 2.0f },
		{ PT_MODE_APPLY, history, trace, p_input.opaque_color, 0.0f },
	};

	RD::get_singleton()->draw_command_begin_label("Hikari Path Tracing");
	for (const Pass &pass : passes) {
		RID shader = pt_shader.version_get_shader(pt_shader_version, pass.mode);
		RID fb = FramebufferCacheRD::get_singleton()->get_cache(pass.target);
		// The trace pass writes the trace texture and reads nothing of it: bind the history there instead.
		RID source = pass.mode == PT_MODE_TRACE ? history : pass.source;
		RD::Uniform u_scene(RD::UNIFORM_TYPE_UNIFORM_BUFFER_DYNAMIC, 0, p_input.scene_uniform_buffer); // Persistent, per-frame offset.
		RD::Uniform u_lights(RD::UNIFORM_TYPE_UNIFORM_BUFFER, 1, p_input.directional_light_buffer);
		RD::Uniform u_params(RD::UNIFORM_TYPE_UNIFORM_BUFFER, 2, pt_params_buffer);
		RD::Uniform u_depth(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, Vector<RID>({ nearest, p_input.depth }));
		RD::Uniform u_surface(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4, Vector<RID>({ nearest, surface }));
		RD::Uniform u_albedo(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 5, Vector<RID>({ nearest, albedo }));
		// The apply pass draws into the opaque color, so it cannot read it: give it the albedo (unused there).
		RD::Uniform u_color(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 6, Vector<RID>({ linear, pass.mode == PT_MODE_APPLY ? albedo : p_input.opaque_color }));
		RD::Uniform u_hiz(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 7, Vector<RID>({ nearest_mip, hiz }));
		RD::Uniform u_velocity(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 8, Vector<RID>({ nearest, p_input.velocity }));
		RD::Uniform u_atlas(RD::UNIFORM_TYPE_TEXTURE, 9, shadow_atlas);
		RD::Uniform u_shadow_sampler(RD::UNIFORM_TYPE_SAMPLER, 10, pt_shadow_sampler);
		RD::Uniform u_radiance(RD::UNIFORM_TYPE_TEXTURE, 11, radiance);
		RD::Uniform u_linear(RD::UNIFORM_TYPE_SAMPLER, 12, pt_linear_sampler);
		RD::Uniform u_history(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 13, Vector<RID>({ linear, pass.history }));
		RD::Uniform u_trace(RD::UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 14, Vector<RID>({ nearest, pass.mode == PT_MODE_TRACE ? scratch : source }));
		RD::Uniform u_character(RD::UNIFORM_TYPE_TEXTURE, 15, character_shadow);

		PTPushConstant push_constant = {};
		push_constant.step = pass.step;

		RD::DrawListID draw_list = RD::get_singleton()->draw_list_begin(fb, pass.mode == PT_MODE_APPLY ? RD::DRAW_DEFAULT_ALL : RD::DRAW_IGNORE_COLOR_ALL);
		RD::get_singleton()->draw_list_bind_render_pipeline(draw_list, pt_pipelines[pass.mode].get_render_pipeline(RD::INVALID_ID, RD::get_singleton()->framebuffer_get_format(fb), false, RD::get_singleton()->draw_list_get_current_pass()));
		RD::get_singleton()->draw_list_bind_uniform_set(draw_list, uniform_set_cache->get_cache(shader, 0, u_scene, u_lights, u_params, u_depth, u_surface, u_albedo, u_color, u_hiz, u_velocity, u_atlas, u_shadow_sampler, u_radiance, u_linear, u_history, u_trace, u_character), 0);
		RD::get_singleton()->draw_list_set_push_constant(draw_list, &push_constant, sizeof(PTPushConstant));
		RD::get_singleton()->draw_list_draw(draw_list, false, 1u, 3u);
		RD::get_singleton()->draw_list_end();
	}
	RD::get_singleton()->draw_command_end_label();

	data->current = 1 - data->current;
	data->valid = true;
	data->frame++;
}
