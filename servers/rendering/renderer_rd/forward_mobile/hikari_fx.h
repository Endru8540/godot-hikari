/**************************************************************************/
/*  hikari_fx.h                                                           */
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

#pragma once

#include "core/math/projection.h"
#include "servers/rendering/renderer_rd/pipeline_cache_rd.h"
#include "servers/rendering/renderer_rd/shaders/forward_mobile/hikari_ao.glsl.gen.h"
#include "servers/rendering/renderer_rd/shaders/forward_mobile/hikari_fx_debug.glsl.gen.h"
#include "servers/rendering/renderer_rd/shaders/forward_mobile/hikari_sun_rays.glsl.gen.h"
#include "servers/rendering/renderer_rd/shaders/forward_mobile/hikari_motion_blur.glsl.gen.h"
#include "servers/rendering/renderer_rd/shaders/forward_mobile/hikari_path_trace.glsl.gen.h"
#include "servers/rendering/renderer_rd/shaders/forward_mobile/hikari_hiz.glsl.gen.h"
#include "servers/rendering/renderer_rd/shaders/forward_mobile/hikari_taa.glsl.gen.h"
#include "servers/rendering/renderer_rd/storage_rd/render_buffer_custom_data_rd.h"
#include "servers/rendering/renderer_rd/storage_rd/render_scene_buffers_rd.h"

#define RB_SCOPE_HIKARI_FX SNAME("hikari_fx")
#define RB_TEX_HIKARI_SURFACE SNAME("surface")
#define RB_TEX_HIKARI_SURFACE_MSAA SNAME("surface_msaa")
#define RB_TEX_HIKARI_ALBEDO SNAME("albedo")
#define RB_TEX_HIKARI_ALBEDO_MSAA SNAME("albedo_msaa")
#define RB_TEX_HIKARI_HIZ SNAME("hiz")
#define RB_TEX_HIKARI_VELOCITY SNAME("velocity")

// Hikari FX: the screen buffers that the world effects (AO, SSR, fog, temporal anti-aliasing) read, on top of the
// Mobile renderer's single render pass.
//
// When an effect needs them, the frame is split after the opaque and sky subpasses (see
// RenderForwardMobile::_render_scene): the opaque pass also writes the surface buffer, depth is kept, and before the
// transparent pass HikariFX builds the Hi-Z pyramid and the velocity of moving objects. With no effect enabled none
// of this runs and the frame is the same single pass as before.
//
// Buffers, all at the internal 3D resolution unless noted:
//  - depth: the depth buffer itself (resolved when MSAA is used).
//  - surface: RGBA8, the Forward+ normal-roughness layout, so effects shared with Forward+ can read it unchanged:
//    view-space normal * 0.5 + 0.5 in RGB, roughness * 127 / 255 in A, flipped (1 - A) for dynamic objects.
//  - hiz: R32F, half resolution with mipmaps, the closest depth (the largest, depth is reversed) of each block.
//  - velocity: RG16F, screen UV of the previous frame minus the current one for moving objects; (-1, -1) elsewhere,
//    where effects derive it from depth and the camera motion (the Forward+ convention).
class HikariFX {
public:
	enum Need : uint32_t {
		NEED_DEPTH = 1 << 0,
		NEED_SURFACE = 1 << 1,
		NEED_HIZ = 1 << 2,
		NEED_VELOCITY = 1 << 3,
	};

	enum DebugView {
		DEBUG_VIEW_DISABLED,
		DEBUG_VIEW_DEPTH,
		DEBUG_VIEW_NORMALS,
		DEBUG_VIEW_ROUGHNESS,
		DEBUG_VIEW_HIZ,
		DEBUG_VIEW_VELOCITY,
		DEBUG_VIEW_AO,
		DEBUG_VIEW_MAX,
	};

	static constexpr uint32_t HIZ_MAX_LEVELS = 8;

	HikariFX();
	~HikariFX();

	// Buffers the effects enabled for this frame need (a combination of Need). 0 means the frame runs as plain
	// Mobile. Reads the project settings; effects add their own needs as they are implemented.
	static uint32_t get_needs();

	static RD::DataFormat get_surface_format() { return RD::DATA_FORMAT_R8G8B8A8_UNORM; }
	static uint32_t get_velocity_usage_bits() { return RD::TEXTURE_USAGE_SAMPLING_BIT | RD::TEXTURE_USAGE_COLOR_ATTACHMENT_BIT; }
	// Creates the surface buffer (and its MSAA twin when MSAA is used) if missing.
	void ensure_surface(Ref<RenderSceneBuffersRD> p_render_buffers);
	RID get_surface(Ref<RenderSceneBuffersRD> p_render_buffers) const;
	RID get_surface_msaa(Ref<RenderSceneBuffersRD> p_render_buffers) const;

	// Builds the Hi-Z pyramid from p_depth (sampled, single sample, internal size).
	void build_hiz(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth);
	RID get_hiz(Ref<RenderSceneBuffersRD> p_render_buffers) const;
	uint32_t get_hiz_levels(Ref<RenderSceneBuffersRD> p_render_buffers) const;

	// AO (Environment.ssao_*): computed at half resolution from the Hi-Z and the surface buffer, then multiplied into
	// p_color_target (the opaque color, before transparent objects). Needs NEED_DEPTH | NEED_SURFACE.
	struct AOSettings {
		float radius = 1.0;
		float intensity = 1.0;
		float power = 1.5;
		float sharpness = 0.98;
		int quality = 1; // 0 low, 1 medium, 2 high (rendering/hikari/effects/ao/quality).
		bool exclude_dynamic = true;
		uint32_t frame = 0; // Pattern rotation per frame, when TAA averages it.
	};
	void ao(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth, RID p_color_target, const Projection &p_projection, const AOSettings &p_settings);

	// Sun rays (rendering/hikari/effects/sun_rays/*): light shafts from the sky around the sun, added to p_color
	// (the resolved scene color, after transparent objects). Needs NEED_DEPTH.
	static bool sun_rays_enabled();
	// p_sun_elevation: world-space height of the direction toward the sun (rays fade out as it sets).
	void sun_rays(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth, RID p_color, const Projection &p_projection, const Vector3 &p_sun_direction, const Color &p_sun_color, float p_sun_elevation);

	// TAA (Viewport.use_taa): resolves the internal color texture against its history, in place. p_reprojection maps
	// the current clip position (without jitter) to the previous one; p_jitter is the current jitter in clip units.
	// Returns the TAA result; with p_copy_to_internal false it is not copied into the internal texture (motion blur
	// then reads it and writes the internal texture itself).
	RID taa_resolve(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth, RID p_velocity, const Projection &p_reprojection, const Vector2 &p_jitter, bool p_copy_to_internal = true);

	// Motion blur (rendering/hikari/post/motion_blur > 0): reads p_source (the TAA result, or a copy of the internal
	// texture when p_source is null) and writes the internal texture. Needs NEED_DEPTH | NEED_VELOCITY.
	static float motion_blur_shutter();
	void motion_blur(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_source, RID p_depth, RID p_velocity, const Projection &p_reprojection, const Vector2 &p_jitter);

	// Path tracing (rendering/hikari/effects/path_tracing/*): software rays on the GPU through the screen (depth, Hi-Z),
	// at 1/2..1/4 of the internal resolution, one ray per pixel and frame, accumulated over frames and denoised.
	// Hybrid keeps the anime shading and adds bounced light and sky occlusion; pure lights everything from the paths
	// (the sun from the shadow map). Writes into p_opaque_color before the transparent pass.
	// Needs NEED_DEPTH | NEED_SURFACE | NEED_HIZ | NEED_VELOCITY and the albedo buffer (written with the surface).
	enum PathTracingMode {
		PATH_TRACING_OFF,
		PATH_TRACING_HYBRID,
		PATH_TRACING_PURE,
	};
	static int path_tracing_mode();
	struct PathTraceInput {
		RID depth;
		RID opaque_color;
		RID velocity;
		RID scene_uniform_buffer; // RenderSceneDataRD UBO of this frame.
		RID directional_light_buffer;
		RID shadow_atlas;
		RID character_shadow; // A depth texture; used when character_shadow_on.
		bool character_shadow_on = false;
		RID radiance; // Radiance octmap (2D, or 2D array when radiance_is_array).
		bool radiance_is_array = false;
		float radiance_lod = 0.0; // Roughest level (mip, or array layer).
		uint32_t max_directional_lights = 8;
		Projection reprojection; // Current clip to previous clip.
		Vector3 sun_direction_view; // Toward the sun.
		Color sun_color; // Color * energy, linear.
		bool sun_shadows = true;
		float sky_scale = 1.0; // Radiance map to color buffer units.
		float luminance_multiplier = 1.0;
	};
	void path_trace(Ref<RenderSceneBuffersRD> p_render_buffers, const PathTraceInput &p_input);
	RID get_albedo(Ref<RenderSceneBuffersRD> p_render_buffers) const;
	RID get_albedo_msaa(Ref<RenderSceneBuffersRD> p_render_buffers) const;

	// Draws the debug view (if any) over the render target.
	void debug_draw(Ref<RenderSceneBuffersRD> p_render_buffers, RID p_depth, const Projection &p_projection, float p_z_far);

private:
	struct DebugPushConstant {
		float inv_projection[16];
		int32_t screen_size[2];
		uint32_t view;
		uint32_t hiz_level;
		uint32_t has_surface;
		float z_far;
		uint32_t pad[2];
	};

	struct HizPushConstant {
		int32_t source_size[2];
		int32_t dest_size[2];
	};

	HikariHizShaderRD hiz_shader;
	RID hiz_shader_version;
	RID hiz_pipeline;

	// Per render buffers: which of the two history textures holds the last result, and whether it is usable.
	class TAAData : public RenderBufferCustomDataRD {
		GDSOFTCLASS(TAAData, RenderBufferCustomDataRD);

	public:
		uint32_t current = 0;
		bool valid = false;
		virtual void configure(RenderSceneBuffersRD *p_render_buffers) override { valid = false; }
		virtual void free_data() override {}
	};

	struct TAAPushConstant {
		float reprojection[16];
		float screen_size[2];
		float jitter[2];
		float blend_min;
		float history_valid;
		float pad[2];
	};

	struct AOPushConstant {
		float inv_projection[16];
		float full_size[2];
		float half_size[2];
		float radius;
		float intensity;
		float power;
		float sharpness;
		uint32_t slices;
		uint32_t steps;
		uint32_t frame;
		uint32_t flags;
		float proj_scale;
		float pad[3];
	};

	enum AOMode {
		AO_MODE_AO,
		AO_MODE_BLUR,
		AO_MODE_APPLY,
		AO_MODE_MAX,
	};

	HikariAoShaderRD ao_shader;
	RID ao_shader_version;
	PipelineCacheRD ao_pipelines[AO_MODE_MAX];

	struct SunRaysPushConstant {
		float sun_uv[2];
		float aspect;
		float intensity;
		float sun_color[3];
		float fade;
		float step_scale;
		float decay;
		uint32_t samples;
		float radius;
	};

	enum SunRaysMode {
		SUN_RAYS_MODE_MASK,
		SUN_RAYS_MODE_BLUR,
		SUN_RAYS_MODE_APPLY,
		SUN_RAYS_MODE_MAX,
	};

	HikariSunRaysShaderRD sun_rays_shader;
	RID sun_rays_shader_version;
	PipelineCacheRD sun_rays_pipelines[SUN_RAYS_MODE_MAX];

	struct MotionBlurPushConstant {
		float reprojection[16];
		float screen_size[2];
		float jitter[2];
		float shutter;
		float max_pixels;
		uint32_t samples;
		float pad;
	};

	HikariMotionBlurShaderRD motion_blur_shader;
	RID motion_blur_shader_version;
	PipelineCacheRD motion_blur_pipeline;

	HikariTaaShaderRD taa_shader;
	RID taa_shader_version;
	PipelineCacheRD taa_pipeline;

	HikariFxDebugShaderRD debug_shader;
	RID debug_shader_version;
	PipelineCacheRD debug_pipeline;

	// Path tracing.
	class PTData : public RenderBufferCustomDataRD {
		GDSOFTCLASS(PTData, RenderBufferCustomDataRD);

	public:
		uint32_t current = 0;
		uint32_t frame = 0;
		bool valid = false;
		int mode = 0;
		virtual void configure(RenderSceneBuffersRD *p_render_buffers) override { valid = false; }
		virtual void free_data() override {}
	};

	struct PTParams { // std140, matches Params in hikari_path_trace.glsl.
		float reprojection[16];
		float size[4];
		float sun[4];
		float sun_color[4];
		float sky[4];
		float trace[4];
		float look[4];
		float fade[4];
	};

	struct PTPushConstant {
		float step;
		float pad[3];
	};

	enum PTMode {
		PT_MODE_TRACE,
		PT_MODE_TEMPORAL,
		PT_MODE_DENOISE,
		PT_MODE_APPLY,
		PT_MODE_MAX,
	};

	HikariPathTraceShaderRD pt_shader;
	RID pt_shader_version;
	PipelineCacheRD pt_pipelines[PT_MODE_MAX];
	bool pt_initialized = false;
	RID pt_params_buffer;
	RID pt_shadow_sampler;
	RID pt_linear_sampler;
	void _pt_initialize(uint32_t p_max_directional_lights, bool p_radiance_is_array);

	static uint32_t _hiz_level_count(const Size2i &p_internal_size);
};
