/**************************************************************************/
/*  hikari_light_binner.h                                                 */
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
#include "core/templates/local_vector.h"
#include "servers/rendering/rendering_device.h"

namespace RendererRD {
class LightStorage;
}

// Hikari light culling: z-binning + screen tile bit masks (Drobot, "Improved Culling for Tiled and Clustered
// Rendering", SIGGRAPH 2017).
//
// Every frame the visible omni, spot and area lights are:
//  - binned along view depth: each z-bin stores one bit per light whose depth range overlaps it,
//  - rasterized conservatively into screen tiles: each tile stores one bit per light, from the exact screen bounds
//    of the light's sphere clipped to the near plane (Mara and McGuire, "2D Polyhedral Bounds of a Clipped,
//    Perspective-Projected 3D Sphere", JCGT 2013).
// A fragment ANDs the mask of its z-bin with the mask of its tile and walks only the set bits. The result is as
// selective as a froxel grid (a light must reach both the fragment's depth slice and its tile) but costs
// bins + tiles masks instead of bins x tiles, and needs no light sorting. Drobot's original stores an index range
// per bin, which only culls well when lights are sorted by view depth.
// This replaces the Mobile renderer's 8-lights-per-object lists: there is no per-object limit, no per-object light
// pairing on the CPU and no pipeline variants per light count.
//
// All data lives in one storage buffer (set 1, binding 26 of the mobile scene shader). Layout, in uints:
//   [0, HEADER_SIZE)     header, see the HEADER_* offsets below
//   z-bin masks          per light type, per bin: `words` uints (one bit per light)
//   tile masks           per light type, per tile: `words` uints (one bit per light)
class HikariLightBinner {
public:
	enum LightType {
		LIGHT_TYPE_OMNI,
		LIGHT_TYPE_SPOT,
		LIGHT_TYPE_AREA,
		LIGHT_TYPE_MAX,
	};

	enum {
		HEADER_TILE_COUNT_X = 0,
		HEADER_TILE_COUNT_Y = 1,
		HEADER_TILE_SHIFT = 2,
		HEADER_ZBIN_SCALE = 3, // float bits: bin = uint(view_depth * scale).
		HEADER_ZBIN_COUNT = 4,
		HEADER_MASK_WORDS = 5, // + light type: uints per tile for that type.
		HEADER_ZBIN_OFFSET = 8, // + light type: offset of that type's z-bins.
		HEADER_MASK_OFFSET = 11, // + light type: offset of that type's tile masks.
		HEADER_SIZE = 16,
	};

	static constexpr uint32_t ZBIN_COUNT = 256;

	struct Stats {
		uint32_t light_count[LIGHT_TYPE_MAX] = {};
		uint32_t tile_count = 0;
		uint32_t buffer_bytes = 0;
		uint64_t build_usec = 0;
	};

	HikariLightBinner();
	~HikariLightBinner();

	// Tile edge in pixels: 8, 16, 32 or 64 (other values round to the nearest of these).
	void set_tile_size(int p_size) { tile_shift = p_size <= 11 ? 3 : (p_size <= 23 ? 4 : (p_size <= 47 ? 5 : 6)); }

	// Builds the bins and masks for the lights LightStorage holds for the current camera, and uploads them.
	// p_projection is the camera projection as the shaders use it (including the Y flip of the render target),
	// p_screen_size the internal render size in pixels.
	void update(const RendererRD::LightStorage *p_light_storage, const Projection &p_projection, float p_z_near, float p_z_far, const Size2i &p_screen_size, bool p_multiview);

	// Buffer to bind; always valid after the first update() (an empty header when no lights are visible).
	RID get_buffer() const { return buffer; }
	const Stats &get_stats() const { return stats; }

private:
	struct LightBounds {
		Vector3 center; // View space.
		float radius = 0.0;
	};

	LocalVector<uint32_t> data;
	LocalVector<LightBounds> bounds;
	RID buffer;
	uint32_t buffer_capacity = 0; // In bytes.
	uint32_t tile_shift = 5; // 32x32 pixel tiles.
	Stats stats;

	static LightBounds _get_bounds(const RendererRD::LightStorage *p_light_storage, LightType p_type, uint32_t p_index);
	static bool _project_sphere(const LightBounds &p_bounds, const Projection &p_projection, float p_z_near, const Size2i &p_screen_size, Rect2i &r_rect);
};
