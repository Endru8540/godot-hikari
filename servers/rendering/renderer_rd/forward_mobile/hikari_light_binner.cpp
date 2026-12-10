/**************************************************************************/
/*  hikari_light_binner.cpp                                               */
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

#include "hikari_light_binner.h"

#include "core/os/os.h"
#include "servers/rendering/renderer_rd/storage_rd/light_storage.h"

HikariLightBinner::HikariLightBinner() {
}

HikariLightBinner::~HikariLightBinner() {
	if (buffer.is_valid()) {
		RD::get_singleton()->free_rid(buffer);
	}
}

HikariLightBinner::LightBounds HikariLightBinner::_get_bounds(const RendererRD::LightStorage *p_light_storage, LightType p_type, uint32_t p_index) {
	static const RSE::LightType rs_types[LIGHT_TYPE_MAX] = { RSE::LIGHT_OMNI, RSE::LIGHT_SPOT, RSE::LIGHT_AREA };

	Vector3 position;
	Vector3 direction;
	float range = 0.0;
	float cos_spot_angle = -1.0;
	p_light_storage->positional_light_get_bounds(rs_types[p_type], p_index, position, direction, range, cos_spot_angle);

	LightBounds bounds;
	bounds.center = position;
	bounds.radius = range;

	if (p_type == LIGHT_TYPE_SPOT && cos_spot_angle > 0.0f) {
		// Tightest sphere around the cone (the full range sphere is far too loose for narrow spots).
		const float cos_angle = MIN(cos_spot_angle, 1.0f);
		if (cos_angle >= float(Math::SQRT12)) {
			// Half angle <= 45 degrees: the sphere through the apex and the cap rim.
			bounds.radius = range / (2.0f * cos_angle);
			bounds.center = position + direction * bounds.radius;
		} else {
			// Wider cones: the sphere around the cap.
			const float sin_angle = Math::sqrt(MAX(0.0f, 1.0f - cos_angle * cos_angle));
			bounds.center = position + direction * (range * cos_angle);
			bounds.radius = range * sin_angle;
		}
	}
	return bounds;
}

// Points of a view-space sphere, clipped to the near plane, where its projection reaches its extremes along one
// view axis (x or y). p_axis is the center's coordinate on that axis, p_z its view-space z (negative in front of the
// camera), p_near_z the near plane's z (negative). Candidates are the two tangent points seen from the camera (when
// in front of the near plane) and the two ends of the sphere's chord on the near plane (when the sphere crosses it);
// the projected extremes are always among them. Writes (axis coordinate, z) pairs and returns how many.
static int _sphere_axis_extremes(float p_axis, float p_z, float p_radius, float p_near_z, Vector2 r_points[4]) {
	int count = 0;
	const float length_squared = p_axis * p_axis + p_z * p_z;
	const float t_squared = length_squared - p_radius * p_radius;
	if (t_squared > 0.0f) {
		// Camera outside the sphere: rotate the center direction by the tangent angle, both ways.
		const float inv_length = 1.0f / Math::sqrt(length_squared);
		const float cos_t = Math::sqrt(t_squared) * inv_length;
		for (int side = -1; side <= 1; side += 2) {
			const float sin_t = side * p_radius * inv_length;
			const Vector2 tangent = Vector2(cos_t * p_axis + sin_t * p_z, -sin_t * p_axis + cos_t * p_z) * cos_t;
			if (tangent.y <= p_near_z) {
				r_points[count++] = tangent;
			}
		}
	}
	if (p_z + p_radius >= p_near_z) {
		const float d = p_near_z - p_z;
		const float k = Math::sqrt(MAX(0.0f, p_radius * p_radius - d * d));
		r_points[count++] = Vector2(p_axis - k, p_near_z);
		r_points[count++] = Vector2(p_axis + k, p_near_z);
	}
	return count;
}

bool HikariLightBinner::_project_sphere(const LightBounds &p_bounds, const Projection &p_projection, float p_z_near, const Size2i &p_screen_size, Rect2i &r_rect) {
	const Vector3 &c = p_bounds.center;
	const float r = p_bounds.radius;
	const float near_z = -p_z_near;

	if (c.z - r > near_z) {
		return false; // Entirely behind the near plane.
	}

	// Exact screen bounds of the sphere's part in front of the near plane, from its extreme points along X and Y.
	// They are projected with the full matrix, so off-center and flipped (render target) projections work too.
	float ndc_x[2] = { 1e20f, -1e20f };
	float ndc_y[2] = { 1e20f, -1e20f };
	for (int axis = 0; axis < 2; axis++) {
		Vector2 extremes[4];
		const int count = _sphere_axis_extremes(axis == 0 ? c.x : c.y, c.z, r, near_z, extremes);
		for (int i = 0; i < count; i++) {
			const Vector3 point = axis == 0 ? Vector3(extremes[i].x, c.y, extremes[i].y) : Vector3(c.x, extremes[i].x, extremes[i].y);
			const Plane clip = p_projection.xform4(Plane(point, 1.0));
			if (clip.d <= 1e-6f) {
				r_rect = Rect2i(Point2i(), p_screen_size); // Numerically on the camera plane: keep it safe.
				return true;
			}
			const float ndc = (axis == 0 ? clip.normal.x : clip.normal.y) / clip.d;
			float *range = axis == 0 ? ndc_x : ndc_y;
			range[0] = MIN(range[0], ndc);
			range[1] = MAX(range[1], ndc);
		}
	}
	if (ndc_x[1] < -1.0f || ndc_y[1] < -1.0f || ndc_x[0] > 1.0f || ndc_y[0] > 1.0f) {
		return false; // Off screen.
	}

	const Vector2 size(p_screen_size);
	const Vector2 pixel_min = (Vector2(MAX(ndc_x[0], -1.0f), MAX(ndc_y[0], -1.0f)) * 0.5f + Vector2(0.5f, 0.5f)) * size;
	const Vector2 pixel_max = (Vector2(MIN(ndc_x[1], 1.0f), MIN(ndc_y[1], 1.0f)) * 0.5f + Vector2(0.5f, 0.5f)) * size;
	const Point2i from(MAX(0, int(Math::floor(pixel_min.x))), MAX(0, int(Math::floor(pixel_min.y))));
	const Point2i to(MIN(p_screen_size.x, int(Math::ceil(pixel_max.x)) + 1), MIN(p_screen_size.y, int(Math::ceil(pixel_max.y)) + 1));
	if (to.x <= from.x || to.y <= from.y) {
		return false;
	}
	r_rect = Rect2i(from, to - from);
	return true;
}

void HikariLightBinner::update(const RendererRD::LightStorage *p_light_storage, const Projection &p_projection, float p_z_near, float p_z_far, const Size2i &p_screen_size, bool p_multiview) {
	const uint64_t begin_usec = OS::get_singleton()->get_ticks_usec();

	const uint32_t counts[LIGHT_TYPE_MAX] = {
		p_light_storage->get_omni_light_count(),
		p_light_storage->get_spot_light_count(),
		p_light_storage->get_area_light_count(),
	};

	const Size2i screen_size(MAX(1, p_screen_size.x), MAX(1, p_screen_size.y));
	const uint32_t tile_size = 1u << tile_shift;
	const uint32_t tiles_x = (uint32_t(screen_size.x) + tile_size - 1) >> tile_shift;
	const uint32_t tiles_y = (uint32_t(screen_size.y) + tile_size - 1) >> tile_shift;
	const uint32_t tile_count = tiles_x * tiles_y;

	// Layout.
	uint32_t words[LIGHT_TYPE_MAX];
	uint32_t zbin_offset[LIGHT_TYPE_MAX];
	uint32_t mask_offset[LIGHT_TYPE_MAX];
	uint32_t size = HEADER_SIZE;
	for (int t = 0; t < LIGHT_TYPE_MAX; t++) {
		words[t] = (counts[t] + 31) / 32;
		zbin_offset[t] = size;
		size += words[t] * ZBIN_COUNT;
	}
	for (int t = 0; t < LIGHT_TYPE_MAX; t++) {
		mask_offset[t] = size;
		size += words[t] * tile_count;
	}
	data.resize(size);
	memset(data.ptr(), 0, size * sizeof(uint32_t));

	// Light bounds, and the depth range the bins have to cover.
	const float z_near = p_z_near;
	const float z_far = p_z_far;
	float max_depth = 0.0f;
	bounds.resize(counts[LIGHT_TYPE_OMNI] + counts[LIGHT_TYPE_SPOT] + counts[LIGHT_TYPE_AREA]);
	uint32_t bounds_offset[LIGHT_TYPE_MAX];
	{
		uint32_t b = 0;
		for (int t = 0; t < LIGHT_TYPE_MAX; t++) {
			bounds_offset[t] = b;
			for (uint32_t i = 0; i < counts[t]; i++) {
				bounds[b] = _get_bounds(p_light_storage, LightType(t), i);
				max_depth = MAX(max_depth, -bounds[b].center.z + bounds[b].radius);
				b++;
			}
		}
	}
	max_depth = MIN(max_depth, z_far);
	// Bins are linear in view depth over the range the lights actually reach (not the camera's far plane),
	// so an open world with a 4 km far plane still gets fine bins around the camera.
	const float zbin_scale = max_depth > 0.0f ? float(ZBIN_COUNT) / max_depth : 0.0f;

	data[HEADER_TILE_COUNT_X] = tiles_x;
	data[HEADER_TILE_COUNT_Y] = tiles_y;
	data[HEADER_TILE_SHIFT] = tile_shift;
	{
		union {
			float f;
			uint32_t u;
		} scale_bits;
		scale_bits.f = zbin_scale;
		data[HEADER_ZBIN_SCALE] = scale_bits.u;
	}
	data[HEADER_ZBIN_COUNT] = ZBIN_COUNT;
	for (int t = 0; t < LIGHT_TYPE_MAX; t++) {
		data[HEADER_MASK_WORDS + t] = words[t];
		data[HEADER_ZBIN_OFFSET + t] = zbin_offset[t];
		data[HEADER_MASK_OFFSET + t] = mask_offset[t];
	}

	for (int t = 0; t < LIGHT_TYPE_MAX; t++) {
		if (counts[t] == 0) {
			continue;
		}
		uint32_t *zbins = &data[zbin_offset[t]];
		uint32_t *masks = &data[mask_offset[t]];

		for (uint32_t i = 0; i < counts[t]; i++) {
			const LightBounds &light = bounds[bounds_offset[t] + i];
			const float depth_min = -light.center.z - light.radius;
			const float depth_max = -light.center.z + light.radius;
			if (depth_max < 0.0f || depth_min > max_depth) {
				continue;
			}
			const uint32_t word = i >> 5;
			const uint32_t bit = 1u << (i & 31);

			// Z-bins: every bin the light's depth range overlaps gets its bit.
			const uint32_t bin_from = MIN(ZBIN_COUNT - 1, uint32_t(MAX(0.0f, depth_min) * zbin_scale));
			const uint32_t bin_to = MIN(ZBIN_COUNT - 1, uint32_t(MAX(0.0f, depth_max) * zbin_scale));
			for (uint32_t b = bin_from; b <= bin_to; b++) {
				zbins[b * words[t] + word] |= bit;
			}

			// Tile masks. With multiview the tiles of one eye do not match the other, so every tile gets the light
			// and only the z-bins cull.
			Rect2i rect;
			if (p_multiview) {
				rect = Rect2i(Point2i(), screen_size);
			} else if (!_project_sphere(light, p_projection, z_near, screen_size, rect)) {
				continue;
			}
			const uint32_t tx_from = uint32_t(rect.position.x) >> tile_shift;
			const uint32_t ty_from = uint32_t(rect.position.y) >> tile_shift;
			const uint32_t tx_to = MIN(tiles_x - 1, uint32_t(rect.position.x + rect.size.x - 1) >> tile_shift);
			const uint32_t ty_to = MIN(tiles_y - 1, uint32_t(rect.position.y + rect.size.y - 1) >> tile_shift);
			for (uint32_t ty = ty_from; ty <= ty_to; ty++) {
				uint32_t *row = masks + (ty * tiles_x) * words[t] + word;
				for (uint32_t tx = tx_from; tx <= tx_to; tx++) {
					row[tx * words[t]] |= bit;
				}
			}
		}
	}

	// Upload. The buffer only grows; the shader reads sizes from the header.
	const uint32_t bytes = size * sizeof(uint32_t);
	if (buffer.is_null() || bytes > buffer_capacity) {
		if (buffer.is_valid()) {
			RD::get_singleton()->free_rid(buffer);
		}
		buffer_capacity = MAX(bytes, buffer_capacity + buffer_capacity / 2);
		buffer_capacity = MAX(buffer_capacity, uint32_t(4096));
		buffer = RD::get_singleton()->storage_buffer_create(buffer_capacity);
	}
	RD::get_singleton()->buffer_update(buffer, 0, bytes, data.ptr());

	for (int t = 0; t < LIGHT_TYPE_MAX; t++) {
		stats.light_count[t] = counts[t];
	}
	stats.tile_count = tile_count;
	stats.buffer_bytes = bytes;
	stats.build_usec = OS::get_singleton()->get_ticks_usec() - begin_usec;
}
