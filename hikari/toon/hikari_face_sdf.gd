class_name HikariFaceSDF
extends RefCounted
## Bakes a Genshin-style face shadow map for hikari_toon_face.gdshader from painted masks.
##
## An artist paints a few masks over the face texture's UV layout: white where the face is lit, black where it is
## in shadow, for the light at a few angles around the head (0 = straight in front, 90 = from the side, 180 =
## behind). [method bake] turns them into one smooth texture: for every texel, the light angle at which it goes
## dark, interpolated between the masks through signed distance fields, so the shadow edge moves smoothly and
## keeps the painted shapes (nose, cheeks, eye sockets) at every angle.
##
## The result is an RG8 image: red for light from the character's right, green for light from the left. Set it as
## sdf_shadow_map on the face material and turn on use_sdf_shadow.


## [param masks_right]: masks for light from the character's right, at [param angles_deg] (ascending).
## [param masks_left]: the same for light from the left; when empty, the right masks are mirrored horizontally,
## which is right only for a face UV layout that is symmetric around u = 0.5.
const NO_EDGE := 1e8 # Distances this large mean the mask has no edge (all lit or all dark).


static func bake(masks_right: Array[Image], angles_deg: PackedFloat32Array, masks_left: Array[Image] = []) -> Image:
	assert(masks_right.size() >= 2 and masks_right.size() == angles_deg.size(), "Need at least two masks, one per angle.")
	var width := masks_right[0].get_width()
	var height := masks_right[0].get_height()
	var right := _thresholds(masks_right, angles_deg, false)
	var left := _thresholds(masks_left if not masks_left.is_empty() else masks_right, angles_deg, masks_left.is_empty())

	var data := PackedByteArray()
	data.resize(width * height * 2)
	for i in width * height:
		data[i * 2] = int(round(right[i] * 255.0))
		data[i * 2 + 1] = int(round(left[i] * 255.0))
	return Image.create_from_data(width, height, false, Image.FORMAT_RG8, data)


## Per texel, the shader's threshold value for the angle at which the texel goes dark: (1 - cos(angle)) / 2.
static func _thresholds(masks: Array[Image], angles_deg: PackedFloat32Array, mirror: bool) -> PackedFloat32Array:
	var width := masks[0].get_width()
	var height := masks[0].get_height()
	var fields: Array[PackedFloat32Array] = []
	var deepest_lit := PackedFloat32Array() # Per mask: largest distance inside the lit area (0: nothing lit).
	var deepest_dark := PackedFloat32Array() # Per mask: largest distance inside the dark area (0: nothing dark).
	for mask in masks:
		assert(mask.get_width() == width and mask.get_height() == height, "All masks must have the same size.")
		var field := signed_distance(mask, mirror)
		var max_lit := 0.0
		var max_dark := 0.0
		for value in field:
			if absf(value) < NO_EDGE:
				max_lit = maxf(max_lit, value)
				max_dark = maxf(max_dark, -value)
		fields.push_back(field)
		deepest_lit.push_back(max_lit)
		deepest_dark.push_back(max_dark)

	var result := PackedFloat32Array()
	result.resize(width * height)
	for i in width * height:
		var angle := 180.0 # Lit in every mask: lit until the light is behind the head.
		if fields[0][i] < 0.0:
			angle = angles_deg[0] # Dark already in the first mask.
		else:
			for m in masks.size() - 1:
				var a := fields[m][i]
				var b := fields[m + 1][i]
				if a >= 0.0 and b < 0.0:
					if absf(a) < NO_EDGE and absf(b) < NO_EDGE:
						# The edge passes this texel between the two masks: where the interpolated distance crosses zero.
						angle = lerpf(angles_deg[m], angles_deg[m + 1], a / (a - b))
					elif absf(a) < NO_EDGE:
						# The next mask is all dark: the deepest lit texel of this mask goes dark last.
						angle = lerpf(angles_deg[m], angles_deg[m + 1], clampf(a / maxf(deepest_lit[m], 1e-3), 0.0, 1.0))
					elif absf(b) < NO_EDGE:
						# This mask is all lit: the deepest dark texel of the next mask went dark first.
						angle = lerpf(angles_deg[m + 1], angles_deg[m], clampf(-b / maxf(deepest_dark[m + 1], 1e-3), 0.0, 1.0))
					else:
						angle = (angles_deg[m] + angles_deg[m + 1]) * 0.5
					break
		result[i] = (1.0 - cos(deg_to_rad(angle))) * 0.5
	return result


## Signed distance in texels to the mask's edge: positive inside the white (lit) area, negative outside.
static func signed_distance(mask: Image, mirror := false) -> PackedFloat32Array:
	var width := mask.get_width()
	var height := mask.get_height()
	var lit := PackedByteArray()
	lit.resize(width * height)
	for y in height:
		for x in width:
			var source_x := width - 1 - x if mirror else x
			lit[y * width + x] = 1 if mask.get_pixel(source_x, y).get_luminance() >= 0.5 else 0

	var inside := _distance_to(lit, width, height, 0) # Distance from lit texels to the nearest dark one.
	var outside := _distance_to(lit, width, height, 1)
	var result := PackedFloat32Array()
	result.resize(width * height)
	for i in width * height:
		result[i] = sqrt(inside[i]) - 0.5 if lit[i] == 1 else 0.5 - sqrt(outside[i])
	return result


## Squared Euclidean distance from every texel to the nearest texel whose value is [param p_target]
## (Felzenszwalb and Huttenlocher, "Distance Transforms of Sampled Functions", 2012): one pass per row, one per column.
static func _distance_to(values: PackedByteArray, width: int, height: int, target: int) -> PackedFloat32Array:
	const FAR := 1e20
	var grid := PackedFloat32Array()
	grid.resize(width * height)
	for i in width * height:
		grid[i] = 0.0 if values[i] == target else FAR

	var line := PackedFloat32Array()
	for y in height:
		line.resize(width)
		for x in width:
			line[x] = grid[y * width + x]
		line = _distance_1d(line)
		for x in width:
			grid[y * width + x] = line[x]
	for x in width:
		line.resize(height)
		for y in height:
			line[y] = grid[y * width + x]
		line = _distance_1d(line)
		for y in height:
			grid[y * width + x] = line[y]
	return grid


## 1D squared distance transform (lower envelope of parabolas).
static func _distance_1d(f: PackedFloat32Array) -> PackedFloat32Array:
	var n := f.size()
	var d := PackedFloat32Array()
	d.resize(n)
	var v := PackedInt32Array()
	v.resize(n)
	var z := PackedFloat32Array()
	z.resize(n + 1)
	var k := 0
	v[0] = 0
	z[0] = -INF
	z[1] = INF
	for q in range(1, n):
		var s := ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k])
		while s <= z[k]:
			k -= 1
			s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k])
		k += 1
		v[k] = q
		z[k] = s
		z[k + 1] = INF
	k = 0
	for q in n:
		while z[k + 1] < q:
			k += 1
		d[q] = (q - v[k]) * (q - v[k]) + f[v[k]]
	return d
