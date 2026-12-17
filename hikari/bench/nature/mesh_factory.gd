class_name MeshFactory
extends RefCounted


static var _cache: = { }


static func cached(key: String, builder: Callable) -> Mesh:
	if not _cache.has(key):
		_cache[key] = builder.call()
	return _cache[key]


static func grass_clump(blades: int, segments: int, radius: = 0.22, height: = 0.55, seed: = 1) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in blades:
		var ang: = rng.randf() * TAU
		var r: = sqrt(rng.randf()) * radius
		var base: = Vector3(cos(ang) * r, 0, sin(ang) * r)
		var yaw: = rng.randf() * TAU
		var side: = Vector3(cos(yaw), 0, sin(yaw))
		var lean_dir: = Vector3(-sin(yaw), 0, cos(yaw)) * rng.randf_range(-1.0, 1.0) + base.normalized() * 0.6
		var h: = height * rng.randf_range(0.6, 1.3)
		var w: = rng.randf_range(0.016, 0.028)
		var lean: = rng.randf_range(0.08, 0.3) * h
		var shade: = rng.randf()
		var prev_l: = Vector3.ZERO
		var prev_r: = Vector3.ZERO
		for s in segments + 1:
			var t: = float(s) / segments
			var width: = w * (1.0 - t * t * 0.9) if s < segments else 0.0
			var p: = base + Vector3(0, t * h, 0) + lean_dir * lean * t * t
			var l: = p - side * width
			var rr: = p + side * width
			if s > 0:
				var t0: = float(s - 1) / segments
				var c0: = Color(t0, 1.0, shade)
				var c1: = Color(t, 1.0, shade)
				_tri(st, prev_l, prev_r, l, Vector2(0, t0), Vector2(1, t0), Vector2(0, t), c0, c0, c1)
				if s < segments:
					_tri(st, prev_r, rr, l, Vector2(1, t0), Vector2(1, t), Vector2(0, t), c0, c1, c1)
			prev_l = l
			prev_r = rr
	st.index()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ca: Color, cb: Color, cc: Color) -> void:
	for v in [[a, ua, ca], [b, ub, cb], [c, uc, cc]]:
		st.set_normal(Vector3.UP)
		st.set_uv(v[1])
		st.set_color(v[2])
		st.add_vertex(v[0])


static func flower(seed: = 3) -> ArrayMesh:
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: = 0.62
	var stem_w: = 0.014
	var top: = Vector3(0.02, h, 0.0)
	var cs: = Color(0.0, 0.0, 0.0)
	_tri(st, Vector3(-stem_w, 0, 0), Vector3(stem_w, 0, 0), top, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1), cs, cs, cs)
	var petals: = 5
	var R: = 0.17
	for p in petals:
		var a0: = TAU * p / petals
		var a1: = a0 + TAU / petals * 0.5
		var a2: = a0 - TAU / petals * 0.5
		var tip: = top + Vector3(cos(a0) * R * 0.8, R * 0.75, sin(a0) * R * 0.8)
		var s1: = top + Vector3(cos(a1) * R * 0.4, R * 0.3, sin(a1) * R * 0.4)
		var s2: = top + Vector3(cos(a2) * R * 0.4, R * 0.3, sin(a2) * R * 0.4)
		var cp: = Color(1.0, 1.0, 0.0)
		_tri(st, top, s1, tip, Vector2(0.5, 0.5), Vector2(1, 0), Vector2(1, 1), cp, cp, cp)
		_tri(st, top, tip, s2, Vector2(0.5, 0.5), Vector2(1, 1), Vector2(0, 1), cp, cp, cp)
	var cc: = Color(1.0, 0.5, 0.0)
	for k in 3:
		var a: = TAU * k / 3.0
		var b: = TAU * (k + 1) / 3.0
		_tri(st, top + Vector3(0, 0.03, 0), top + Vector3(cos(a) * 0.035, 0.02, sin(a) * 0.035),
			top + Vector3(cos(b) * 0.035, 0.02, sin(b) * 0.035), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, cc, cc, cc)
	return st.commit()


static func dandelion() -> ArrayMesh:
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: = 0.62
	var cs: = Color(0.0, 0.0, 0.0)
	_tri(st, Vector3(-0.008, 0, 0), Vector3(0.008, 0, 0), Vector3(0.0, h, 0), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, cs, cs, cs)
	var c: = Vector3(0, h + 0.05, 0)
	var r: = 0.075
	var cp: = Color(1.0, 1.0, 0.0)
	for k in 6:
		var a: = TAU * k / 6.0
		var dir: = Vector3(cos(a), 0.3 * sin(a * 2.0), sin(a)).normalized()
		var side: = dir.cross(Vector3.UP).normalized() * r * 0.35
		_tri(st, c - side, c + side, c + dir * r, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, cp, cp, cp)
		_tri(st, c - Vector3(0, r * 0.3, 0), c + Vector3(0, r * 0.3, 0), c + dir * r * 0.9 + Vector3(0, r * 0.4, 0), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, cp, cp, cp)
	return st.commit()


static func spike() -> ArrayMesh:
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: = 0.95
	var c0: = Color(0.0, 0.0, 0.3)
	var c1: = Color(1.0, 0.0, 0.3)
	_tri(st, Vector3(-0.01, 0, 0), Vector3(0.01, 0, 0), Vector3(0.03, h * 0.7, 0), Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 0.7), c0, c0, Color(0.7, 0, 0.3))
	var ch: = Color(0.9, 1.0, 0.3)
	var b: = Vector3(0.03, h * 0.66, 0)
	var t: = Vector3(0.06, h, 0)
	for sgn in [-1.0, 1.0]:
		var side: = Vector3(0, 0, 0.014 * sgn)
		_tri(st, b, b.lerp(t, 0.45) + side, t, Vector2(0, 0.7), Vector2(0.5, 0.85), Vector2(1, 1), ch, ch, ch)
		var side2: = Vector3(0.014 * sgn, 0, 0)
		_tri(st, b, b.lerp(t, 0.5) + side2, t, Vector2(0, 0.7), Vector2(0.5, 0.85), Vector2(1, 1), ch, ch, ch)
	return st.commit()


static func _trunk(st: SurfaceTool, base: Vector3, height: float, r0: float, r1: float, sides: int, segs: int, bend: Vector3) -> void:
	for s in segs:
		var t0: = float(s) / segs
		var t1: = float(s + 1) / segs
		var p0: = base + Vector3(0, height * t0, 0) + bend * t0 * t0
		var p1: = base + Vector3(0, height * t1, 0) + bend * t1 * t1
		var ra: = lerpf(r0, r1, t0)
		var rb: = lerpf(r0, r1, t1)
		for k in sides:
			var a0: = TAU * k / sides
			var a1: = TAU * (k + 1) / sides
			var n0: = Vector3(cos(a0), 0.2, sin(a0)).normalized()
			var n1: = Vector3(cos(a1), 0.2, sin(a1)).normalized()
			var v: = [p0 + Vector3(cos(a0), 0, sin(a0)) * ra, p0 + Vector3(cos(a1), 0, sin(a1)) * ra,
				p1 + Vector3(cos(a1), 0, sin(a1)) * rb, p1 + Vector3(cos(a0), 0, sin(a0)) * rb]
			var u0: = float(k) / sides
			var u1: = float(k + 1) / sides
			var quad: = [[v[0], n0, Vector2(u0, t0)], [v[2], n1, Vector2(u1, t1)], [v[1], n1, Vector2(u1, t0)],
				[v[0], n0, Vector2(u0, t0)], [v[3], n0, Vector2(u0, t1)], [v[2], n1, Vector2(u1, t1)]]
			for q in quad:
				st.set_normal(q[1])
				st.set_uv(q[2])
				st.set_color(Color(q[2].y, 1, 0))
				st.add_vertex(q[0])


static func _card(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, crown_c: Vector3, size: float,
		crown_bottom: float, crown_h: float, inner: float, uv_rect: = Rect2(0, 0, 1, 1), upright: = false) -> void:
	var out: = (center - crown_c).normalized()
	if out.length() < 0.1:
		out = Vector3.UP
	var tangent: Vector3
	var bitangent: Vector3
	if upright:
		tangent = Vector3(-out.z, 0, out.x).normalized()
		if tangent.length() < 0.1:
			tangent = Vector3.RIGHT
		bitangent = Vector3.UP.rotated(tangent, rng.randf_range(-0.5, 0.5))
	else:
		var rnd: = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		tangent = out.cross(rnd).normalized()
		bitangent = out.cross(tangent).normalized()
	var hs: = size * 0.5
	var corners: = [center - tangent * hs - bitangent * hs, center + tangent * hs - bitangent * hs,
		center + tangent * hs + bitangent * hs, center - tangent * hs + bitangent * hs]
	var uvs: = [uv_rect.position + Vector2(0, uv_rect.size.y), uv_rect.position + uv_rect.size,
		uv_rect.position + Vector2(uv_rect.size.x, 0), uv_rect.position]
	var rnd_c: = rng.randf()
	for idx in [0, 1, 2, 0, 2, 3]:
		var p: Vector3 = corners[idx]
		var n: = (p - crown_c).normalized().lerp(Vector3.UP, 0.25).normalized()
		st.set_normal(n)
		st.set_uv(uvs[idx])
		st.set_color(Color(clampf((p.y - crown_bottom) / crown_h, 0, 1), inner, rnd_c))
		st.add_vertex(p)


static func _bb_card(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, size: float, proxy_n: Vector3,
		h01: float, inner: float) -> void:
	var ang: = rng.randf() * TAU
	var rnd: = rng.randf()
	var corners: = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	var uvs: = [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for idx in [0, 1, 2, 0, 2, 3]:
		var c: Vector2 = corners[idx]
		st.set_normal(proxy_n)
		st.set_uv(uvs[idx])
		st.set_uv2(c.rotated(ang) * size * 0.5)
		st.set_color(Color(h01, inner, rnd))
		st.add_vertex(center)


## A leaf card fixed on the crown (anime open-world trees: leaf clumps lie on the crown's surface and face outward,
## they do not turn to the camera). face: the direction the card looks; proxy_n: the crown's spherical normal for the
## light. UV2 stays zero (no billboard), COLOR.a = 1 marks a card (0: the solid core).
static func _leaf_card(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, face: Vector3, size: float,
		proxy_n: Vector3, h01: float, inner: float) -> void:
	var rnd: = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
	var tangent: = face.cross(rnd).normalized()
	if tangent.length() < 0.1:
		tangent = face.cross(Vector3.RIGHT).normalized()
	var bitangent: = face.cross(tangent).normalized()
	var hs: = size * 0.5
	var corners: = [center - tangent * hs - bitangent * hs, center + tangent * hs - bitangent * hs,
		center + tangent * hs + bitangent * hs, center - tangent * hs + bitangent * hs]
	var uvs: = [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	var r: = rng.randf()
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(proxy_n)
		st.set_uv(uvs[idx])
		st.set_uv2(Vector2.ZERO)
		st.set_color(Color(h01, inner, r, 1.0))
		st.add_vertex(corners[idx])


## Spherical "proxy" normal for the light: mostly the whole crown's form (leaves lit as one mass, as in anime trees),
## a little of the clump's own roundness so the big clumps still read.
static func _proxy_normal(p: Vector3, blob_c: Vector3, crown_c: Vector3, crown_r: Vector3, cone: bool) -> Vector3:
	var n_crown: Vector3
	if cone:
		var q: = p - crown_c
		n_crown = Vector3(q.x, crown_r.y, q.z).normalized()
	else:
		n_crown = ((p - crown_c) / crown_r).normalized()
	return (n_crown * 0.82 + (p - blob_c).normalized() * 0.18 + Vector3.UP * 0.08).normalized()


## A leaf insert (the way anime open-world trees are built): one leaf-spray card folded along its twig (the texture's
## stem runs up the middle, its base at the root), the two halves dipped down like a shallow roof, the tip drooping.
## It grows from `root` along `grow` and stays fixed (no camera-facing). UV.y 1 at the root, 0 at the tip (wind uses it).
static func _leaf_insert(st: SurfaceTool, rng: RandomNumberGenerator, root: Vector3, grow: Vector3, length: float,
		fold: float, droop: float, segs: int, blob_c: Vector3, crown_c: Vector3, crown_r: Vector3, y0: float, h: float,
		cone: = false, face: = Vector3.ZERO) -> void:
	var g: = grow.normalized()
	var ridge: Vector3
	var side: Vector3
	if face != Vector3.ZERO:
		# lies on the crown like a scale: the card's face looks outward (`face`), the twig runs up along it
		side = g.cross(face).normalized()
		side = side.rotated(g, rng.randf_range(-0.35, 0.35))
		ridge = side.cross(g).normalized()
		if ridge.dot(face) < 0.0:
			ridge = -ridge
			side = -side
	else:
		# a branch shelf (firs): ridge up, the halves hang down
		var hint: = Vector3.UP if absf(g.y) < 0.85 else Vector3(rng.randfn(), 0, rng.randfn()).normalized()
		side = g.cross(hint).normalized()
		side = side.rotated(g, rng.randf_range(-0.4, 0.4))
		ridge = side.cross(g).normalized()
		if ridge.y < 0.0:
			ridge = -ridge
			side = -side
	var half_w: = length * 0.5
	var r: = rng.randf()
	var rows: = []
	for k in segs + 1:
		var t: = float(k) / segs
		var spine: = root + g * length * t - ridge * droop * length * t * t
		var row: = []
		for u in [-1.0, 0.0, 1.0]:
			var p: Vector3 = spine + side * (u * cos(fold) * half_w) - ridge * (absf(u) * sin(fold) * half_w)
			row.append([p, Vector2(0.5 + u * 0.5, 1.0 - t)])
		rows.append(row)
	for k in segs:
		for c in 2:
			var quad: = [rows[k][c], rows[k][c + 1], rows[k + 1][c + 1], rows[k + 1][c]]
			for idx in [0, 1, 2, 0, 2, 3]:
				var p: Vector3 = quad[idx][0]
				st.set_normal(_proxy_normal(p, blob_c, crown_c, crown_r, cone))
				st.set_uv(quad[idx][1])
				st.set_uv2(Vector2.ZERO)
				var inner: = 0.0 if cone else 1.0 - clampf(((p - crown_c) / crown_r).length(), 0.0, 1.0)
				st.set_color(Color(clampf((p.y - y0) / h, 0.0, 1.0), inner, r, 1.0))
				st.add_vertex(p)


## A leaf clump: inserts growing out of its middle in every direction but down (outward from the crown and a little up,
## as twigs grow), their leafy tips forming the clump's ragged outline; a small solid core keeps it from looking hollow.
static func _blob(st: SurfaceTool, rng: RandomNumberGenerator, c: Vector3, r: float, count: int, card: float,
		crown_c: Vector3, crown_r: Vector3, y0: float, h: float, cone: = false, segs: = 2, core_size: = 0.0) -> void:
	var shape: = Vector3(rng.randf_range(0.85, 1.2), rng.randf_range(0.7, 1.0), rng.randf_range(0.85, 1.2))
	if core_size > 0.0:
		_core(st, rng, c, shape * r * core_size, crown_c, crown_r, y0, h, cone)
	var n_out: = (c - crown_c).normalized() if (c - crown_c).length() > 0.2 else Vector3.UP
	for i in count:
		# spread evenly over the clump (golden spiral), jittered
		var fy: = 1.0 - 2.0 * (i + 0.5) / count
		var ring: = sqrt(maxf(0.0, 1.0 - fy * fy))
		var phi: = i * 2.39996 + rng.randf() * 0.6
		var d: = Vector3(cos(phi) * ring, fy, sin(phi) * ring)
		d = (d + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.15).normalized()
		# The twig climbs along the clump's surface and leans out of it (~35 deg), the card facing outward: seen from
		# outside every insert shows its face (no edge-on streaks), the leafy tips stick out of the outline.
		var out: = (d * 0.75 + n_out * 0.25).normalized()
		# up along the clump on its upper part, hanging down on its underside (leaves droop under a crown)
		var dir_v: = Vector3.UP if d.y > -0.3 else Vector3.DOWN
		var along: = dir_v - out * out.dot(dir_v)
		if along.length() < 0.25:
			along = Vector3(rng.randfn(), rng.randfn(), rng.randfn()).cross(out)
		along = along.normalized().rotated(out, rng.randf_range(-0.6, 0.6))
		var grow: = (along * 0.6 + out * 0.8).normalized()
		var root: = c + d * shape * r * rng.randf_range(0.2, 0.5) - grow * card * 0.2
		var length: = card * rng.randf_range(0.85, 1.15)
		_leaf_insert(st, rng, root, grow, length, rng.randf_range(0.3, 0.55), rng.randf_range(0.06, 0.18), segs, c,
			crown_c, crown_r, y0, h, cone, out)


static func _core(st: SurfaceTool, rng: RandomNumberGenerator, c: Vector3, radii: Vector3, crown_c: Vector3,
		crown_r: Vector3, y0: float, h: float, cone: = false) -> void:
	var ico: = _icosphere(0)
	var verts: PackedVector3Array = ico[0]
	var faces: PackedInt32Array = ico[1]
	for f in faces:
		var p: = c + verts[f] * radii
		var n: Vector3
		if cone:
			var q: = p - crown_c
			n = Vector3(q.x, crown_r.y, q.z).normalized()
		else:
			n = ((p - crown_c) / crown_r).normalized()
		st.set_normal(n)
		st.set_uv(Vector2(0.5, 0.5))
		st.set_uv2(Vector2.ZERO)
		st.set_color(Color(clampf((p.y - y0) / h, 0.0, 1.0), 0.55, 0.5, 0.0))
		st.add_vertex(p)


static func _commit_foliage(st: SurfaceTool, mesh: ArrayMesh, grow: float) -> void:
	st.commit(mesh)
	mesh.custom_aabb = mesh.get_aabb().grow(grow)


static func broadleaf(lod: = 0, seed: = 11) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var mesh: = ArrayMesh.new()
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bend: = Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4))
	var trunk_h: = 4.4
	_trunk(st, Vector3.ZERO, trunk_h, 0.3, 0.15, 8 if lod == 0 else 5, 4 if lod == 0 else 2, bend)
	var crown_c: = Vector3(bend.x, 6.0, bend.z)
	var crown_r: = Vector3(3.3, 2.6, 3.3)
	var blobs: Array = [[crown_c + Vector3(0, 0.9, 0), 1.9]]
	var nb: = 8
	for b in nb:
		var a: = TAU * b / nb + rng.randf_range(-0.3, 0.3)
		var up: = rng.randf_range(-0.9, 0.9)
		var c: = crown_c + Vector3(cos(a) * crown_r.x * 0.62, up * crown_r.y * 0.5, sin(a) * crown_r.z * 0.62)
		blobs.append([c, rng.randf_range(1.3, 1.8)])
		if lod == 0 and b % 2 == 0:
			var base: = Vector3(bend.x * 0.8, trunk_h * rng.randf_range(0.6, 0.9), bend.z * 0.8)
			_trunk_dir(st, base, (c - base).normalized(), (c - base).length() * 0.8, 0.09, 0.04, 5)
	st.generate_tangents()
	st.commit(mesh)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var per: = 19 if lod == 0 else 9
	for bl in blobs:
		_blob(st, rng, bl[0], bl[1], per if bl[1] < 1.85 else per + 4, (2.7 if lod == 0 else 3.1) * bl[1] / 1.6,
			crown_c, crown_r, crown_c.y - crown_r.y, crown_r.y * 2.0, false, 2 if lod == 0 else 1)
	_commit_foliage(st, mesh, 1.5)
	return mesh


static func _fir_radius(t: float, R: float) -> float:
	var r: = R * pow(1.0 - t, 1.05) * lerpf(0.55, 1.0, smoothstep(0.0, 0.14, t))
	return r * (1.0 + 0.09 * sin(t * PI * 9.0))


static func conifer(lod: = 0, seed: = 21) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var mesh: = ArrayMesh.new()
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_trunk(st, Vector3.ZERO, 3.0, 0.28, 0.14, 7 if lod == 0 else 4, 2 if lod == 0 else 1, Vector3.ZERO)
	st.generate_tangents()
	st.commit(mesh)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y0: = 1.2
	var H: = 8.8
	var R: = 2.9

	# Fir sprays: inserts growing out of the trunk in whorls, outward and drooping a little (as fir branches do),
	# a few pointing up at the top. Lit with the cone's normal from the apex.
	var apex: = Vector3(0, y0 + H, 0)
	var cone_r: = Vector3(R, R * R / H, R)
	var step: = 0.52 if lod == 0 else 0.95
	var y: = y0 + 0.2
	var whorl: = 0
	while y < y0 + H - 0.5:
		var t: = (y - y0) / H
		var r: = _fir_radius(t, R)
		var count: = maxi(4, int(TAU * r / (0.95 if lod == 0 else 1.4)))
		for k in count:
			var a: = TAU * (k + 0.5 * (whorl % 2) + rng.randf_range(-0.2, 0.2)) / count
			var radial: = Vector3(cos(a), 0, sin(a))
			var root: = Vector3(0, y + rng.randf_range(-0.1, 0.1), 0) + radial * r * 0.08
			var grow: = (radial + Vector3(0, rng.randf_range(-0.25, 0.05) + 0.9 * t * t, 0)).normalized()   # the top ones turn up
			var length: = clampf(r * 0.95 + 0.6, 0.9, 3.0) * rng.randf_range(0.9, 1.1)
			_leaf_insert(st, rng, root, grow, length, rng.randf_range(0.65, 0.95), rng.randf_range(0.18, 0.32),
				2 if lod == 0 else 1, root, apex, cone_r, y0, H, true)
		# inner sprays along the trunk, up and out: the crown is dense, the trunk does not show through
		for k in (3 if lod == 0 else 1):
			var a: = rng.randf() * TAU + k * 2.1
			var root: = Vector3(0, y, 0)
			var grow: = (Vector3(cos(a), 0.8, sin(a))).normalized()
			_leaf_insert(st, rng, root, grow, clampf(r * 0.7 + 0.5, 0.8, 1.9), 0.4, 0.15, 1, root, apex, cone_r, y0, H, true)
		y += step
		whorl += 1
	for k in 5:
		var a: = TAU * k / 5.0
		var tip_root: = Vector3(0, y0 + H - 2.0 + 0.25 * k, 0)
		_leaf_insert(st, rng, tip_root, (Vector3(cos(a) * 0.45, 1.0, sin(a) * 0.45)).normalized(), 1.5 - 0.12 * k,
			0.3, 0.08, 1, tip_root, apex, cone_r, y0, H, true)
	_commit_foliage(st, mesh, 1.0)
	return mesh


static func bush(lod: = 0, seed: = 31) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var mesh: = ArrayMesh.new()
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_trunk(st, Vector3.ZERO, 0.4, 0.07, 0.04, 4, 1, Vector3.ZERO)
	st.commit(mesh)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var crown_c: = Vector3(0, 0.7, 0)
	var crown_r: = Vector3(1.2, 0.8, 1.2)
	_blob(st, rng, crown_c + Vector3(0, 0.15, 0), 0.75, 12 if lod == 0 else 6, 1.35, crown_c, crown_r, 0.0, 1.6, false, 2 if lod == 0 else 1)
	for b in 4:
		var a: = TAU * b / 4.0 + rng.randf() * 0.5
		var c: = crown_c + Vector3(cos(a) * 0.6, rng.randf_range(-0.25, 0.1), sin(a) * 0.6)
		_blob(st, rng, c, rng.randf_range(0.5, 0.65), 7 if lod == 0 else 4, 1.15, crown_c, crown_r, 0.0, 1.6, false, 1)
	_commit_foliage(st, mesh, 0.8)
	return mesh


static func _trunk_dir(st: SurfaceTool, base: Vector3, dir: Vector3, length: float, r0: float, r1: float, sides: int) -> void:
	var up: = dir
	var side: = up.cross(Vector3.FORWARD).normalized()
	if side.length() < 0.1:
		side = Vector3.RIGHT
	var fwd: = side.cross(up).normalized()
	var p1: = base + up * length
	for k in sides:
		var a0: = TAU * k / sides
		var a1: = TAU * (k + 1) / sides
		var o0: = side * cos(a0) + fwd * sin(a0)
		var o1: = side * cos(a1) + fwd * sin(a1)
		var q: = [[base + o0 * r0, o0, 0.0], [p1 + o1 * r1, o1, 1.0], [base + o1 * r0, o1, 0.0], [base + o0 * r0, o0, 0.0], [p1 + o0 * r1, o0, 1.0], [p1 + o1 * r1, o1, 1.0]]
		for v in q:
			st.set_normal(v[1])
			st.set_uv(Vector2(float(k) / sides, v[2]))
			st.set_color(Color(0.5, 1, 0))
			st.add_vertex(v[0])


static func stump(seed: = 41) -> ArrayMesh:
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_trunk(st, Vector3(0, -0.15, 0), 0.65, 0.34, 0.28, 8, 1, Vector3.ZERO)
	var top: = Vector3(0, 0.5, 0)
	for k in 8:
		var a0: = TAU * k / 8.0
		var a1: = TAU * (k + 1) / 8.0
		for v in [[top, Vector2(0.5, 1.0)], [top + Vector3(cos(a1), 0, sin(a1)) * 0.28, Vector2(0.5, 1.0)], [top + Vector3(cos(a0), 0, sin(a0)) * 0.28, Vector2(0.5, 1.0)]]:
			st.set_normal(Vector3.UP)
			st.set_uv(v[1])
			st.set_color(Color(1, 1, 0))
			st.add_vertex(v[0])
	return st.commit()


static func butterfly() -> ArrayMesh:
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in [-1.0, 1.0]:
		var pts: = [Vector3(0, 0, -0.03), Vector3(0, 0, 0.04), Vector3(0.09 * s, 0, 0.06), Vector3(0.08 * s, 0, -0.06)]
		var cols: = [0.0, 0.0, 1.0, 1.0]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5 + 0.5 * s * cols[idx], 0.5))
			st.set_color(Color(cols[idx], 0, 0))
			st.add_vertex(pts[idx])
	return st.commit()


static func impostor_quad(width: float, height: float) -> ArrayMesh:
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: = width * 0.5
	var pts: = [Vector3(-hw, 0, 0), Vector3(hw, 0, 0), Vector3(hw, height, 0), Vector3(-hw, height, 0)]
	var uvs: = [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.BACK)
		st.set_uv(uvs[idx])
		st.add_vertex(pts[idx])
	return st.commit()


## Rocks like the anime open-world ones: blocky stone with big flat faces, a flat top (grass grows on it), chipped
## corners. Each block is an exact convex polyhedron (a box cut by random planes); formations stack several blocks
## (boulder: one or two, cliff: a stepped stack, pebble: a small chipped stone, pillar: a tall karst column).
## Flat shading per face; COLOR.r height in the formation (0 at the ground), COLOR.b random per block.
static func rock(subdiv: int, seed: int, style: = "boulder") -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blocks: = []   # [center, half size, yaw, cuts, vertical_bias]
	match style:
		"pebble":
			blocks.append([Vector3(0, 0.25, 0), Vector3(0.55, 0.32, 0.45), rng.randf() * TAU, 9, 0.0])
		"boulder":
			blocks.append([Vector3(0, 0.55, 0), Vector3(1.0, 0.7, 0.85), rng.randf() * TAU, 22, 0.2])
			if rng.randf() < 0.6:
				var a: = rng.randf() * TAU
				blocks.append([Vector3(cos(a) * 0.9, 0.35, sin(a) * 0.9), Vector3(0.55, 0.45, 0.5), rng.randf() * TAU, 10, 0.3])
		"cliff":
			# a stepped stack: a wide base, narrower blocks above, shifted, a little tilted
			var y: = 0.0
			var w: = Vector3(1.5, 0.0, 1.2)
			var off: = Vector3.ZERO
			var n: = rng.randi_range(2, 4)
			for k in n:
				var hh: = rng.randf_range(0.35, 0.6)
				blocks.append([off + Vector3(0, y + hh, 0), Vector3(w.x, hh, w.z), rng.randf_range(-0.6, 0.6), 20, 0.55])
				y += hh * 2.0 - 0.12
				w *= Vector3(rng.randf_range(0.7, 0.92), 0, rng.randf_range(0.7, 0.92))
				off += Vector3(rng.randf_range(-0.35, 0.35), 0, rng.randf_range(-0.35, 0.35))
			# a fallen block leaning at the foot
			var a2: = rng.randf() * TAU
			blocks.append([Vector3(cos(a2) * 1.6, 0.4, sin(a2) * 1.6), Vector3(0.6, 0.45, 0.5), rng.randf() * TAU, 10, 0.4])
		"pillar":
			var y: = 0.0
			var w: = rng.randf_range(2.6, 3.4)
			var off: = Vector3.ZERO
			for k in rng.randi_range(4, 6):
				var hh: = rng.randf_range(1.2, 2.2)
				blocks.append([off + Vector3(0, y + hh, 0), Vector3(w, hh, w * rng.randf_range(0.8, 1.0)), rng.randf() * TAU, 14, 0.85])
				y += hh * 2.0 - 0.2
				w *= rng.randf_range(0.82, 0.97)
				off += Vector3(rng.randf_range(-0.25, 0.25), 0, rng.randf_range(-0.25, 0.25))
	var top: = 0.01
	for bl in blocks:
		top = maxf(top, (bl[0] as Vector3).y + (bl[1] as Vector3).y)
	for bl in blocks:
		_rock_block(st, rng, bl[0], bl[1], bl[2], bl[3], bl[4], top)
	st.index()
	return st.commit()


## One convex block: a box cut by random planes (chipped corners and slanted faces); the top stays mostly flat.
static func _rock_block(st: SurfaceTool, rng: RandomNumberGenerator, c: Vector3, hs: Vector3, yaw: float, cuts: int,
		vertical_bias: float, top: float) -> void:
	var basis: = Basis(Vector3.UP, yaw)
	var planes: Array[Plane] = []
	for ax in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]:
		var n: Vector3 = basis * ax
		var ext: = absf(ax.x) * hs.x + absf(ax.y) * hs.y + absf(ax.z) * hs.z
		if ax == Vector3.UP:
			n = (n + Vector3(rng.randfn(), 0, rng.randfn()) * 0.08).normalized()   # top nearly flat
		planes.append(Plane(n, n.dot(c) + ext))
	for k in cuts:
		var n: = Vector3(rng.randfn(), rng.randfn() * (1.0 - vertical_bias) + rng.randf_range(-0.1, 0.6), rng.randfn()).normalized()
		var support: = absf(n.dot(basis.x)) * hs.x + absf(n.dot(basis.y)) * hs.y + absf(n.dot(basis.z)) * hs.z
		planes.append(Plane(n, n.dot(c) + support * rng.randf_range(0.5, 0.86)))
	var pts: = Geometry3D.compute_convex_mesh_points(planes)
	var r: = rng.randf()
	for pl in planes:
		var face: = PackedVector3Array()
		for p in pts:
			if absf(pl.distance_to(p)) < 0.002:
				var dup: = false
				for q in face:
					if q.distance_squared_to(p) < 1e-6:
						dup = true
						break
				if not dup:
					face.append(p)
		if face.size() < 3:
			continue
		var fc: = Vector3.ZERO
		for p in face:
			fc += p
		fc /= face.size()
		var u: = (face[0] - fc).normalized()
		var v: = pl.normal.cross(u)
		var sorted: = Array(face)
		sorted.sort_custom(func(p1: Vector3, p2: Vector3) -> bool:
			return atan2((p1 - fc).dot(v), (p1 - fc).dot(u)) < atan2((p2 - fc).dot(v), (p2 - fc).dot(u)))
		for i in range(1, sorted.size() - 1):
			for p: Vector3 in [sorted[0], sorted[i + 1], sorted[i]]:
				st.set_normal(pl.normal)
				st.set_color(Color(clampf(p.y / top, 0.0, 1.0), 1.0, r))
				# Smooth direction (the normal of the block's ellipsoid): the shader's texture projections follow it,
				# so the stone pattern runs on across face edges. UV = (x, z), UV2.x = y.
				var e: = basis.inverse() * (p - c)
				var sd: = (basis * Vector3(e.x / (hs.x * hs.x), e.y / (hs.y * hs.y), e.z / (hs.z * hs.z))).normalized()
				st.set_uv(Vector2(sd.x, sd.z))
				st.set_uv2(Vector2(sd.y, 0.0))
				st.add_vertex(p)


static func _icosphere(subdiv: int) -> Array:
	var t: = (1.0 + sqrt(5.0)) / 2.0
	var verts: = PackedVector3Array([
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)])
	for i in verts.size():
		verts[i] = verts[i].normalized()
	var faces: = PackedInt32Array([0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1])
	for s in subdiv:
		var mid: = { }
		var nf: = PackedInt32Array()
		for f in range(0, faces.size(), 3):
			var a: = faces[f]
			var b: = faces[f + 1]
			var c: = faces[f + 2]
			var ab: = _mid(verts, mid, a, b)
			var bc: = _mid(verts, mid, b, c)
			var ca: = _mid(verts, mid, c, a)
			nf.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
		faces = nf

	for f in range(0, faces.size(), 3):
		var tmp: = faces[f + 1]
		faces[f + 1] = faces[f + 2]
		faces[f + 2] = tmp
	return [verts, faces]


static func _mid(verts: PackedVector3Array, cache: Dictionary, a: int, b: int) -> int:
	var key: = mini(a, b) * 100000 + maxi(a, b)
	if cache.has(key):
		return cache[key]
	verts.append(((verts[a] + verts[b]) * 0.5).normalized())
	cache[key] = verts.size() - 1
	return verts.size() - 1


static func terrain_grid(size: float, n: int) -> ArrayMesh:
	var verts: = PackedVector3Array()
	var idx: = PackedInt32Array()
	var step: = size / n
	for j in n + 1:
		for i in n + 1:
			verts.append(Vector3(i * step, 0, j * step))
	for j in n:
		for i in n:
			var a: = j * (n + 1) + i
			var b: = a + 1
			var c: = a + n + 1
			var d: = c + 1
			idx.append_array([a, b, c, b, d, c])

	var border: Array = []
	for i in n + 1: border.append(i)
	for j in range(1, n + 1): border.append(j * (n + 1) + n)
	for i in range(n - 1, -1, -1): border.append(n * (n + 1) + i)
	for j in range(n - 1, 0, -1): border.append(j * (n + 1))
	border.append(0)
	var base: = verts.size()
	for k in border.size():
		var v: Vector3 = verts[border[k]]
		verts.append(Vector3(v.x, -1.0, v.z))
	for k in border.size() - 1:
		var a: int = border[k]
		var b: int = border[k + 1]
		var a2: = base + k
		var b2: = base + k + 1
		idx.append_array([a, a2, b, b, a2, b2])
		idx.append_array([a, b, a2, b, b2, a2])
	var arrays: = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var normals: = PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	arrays[Mesh.ARRAY_NORMAL] = normals
	var m: = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


# --- Props and ruins ---------------------------------------------------------------------------------------------

## A quad a, b, c, d counter-clockwise seen from outside (along n), as two front-facing triangles.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color,
		uv0: = Vector2(0, 0), uv1: = Vector2(1, 1)) -> void:
	var pts: = [a, b, c, d]
	var uvs: = [uv0, Vector2(uv1.x, uv0.y), uv1, Vector2(uv0.x, uv1.y)]
	for idx in [0, 2, 1, 0, 3, 2]:
		st.set_normal(n)
		st.set_color(col)
		st.set_uv(uvs[idx])
		st.add_vertex(pts[idx])


## A box (centre, half size, basis), flat faces; UV along the box's longest side in metres (wood grain).
static func _box(st: SurfaceTool, c: Vector3, h: Vector3, b: Basis, col: Color, top_col: = Color(0, 0, 0, -1.0)) -> void:
	var axes: = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
	for ax: Vector3 in axes:
		var n: = b * ax
		var e: = absf(ax.x) * h.x + absf(ax.y) * h.y + absf(ax.z) * h.z
		var u_ax: Vector3 = Vector3.UP if absf(ax.y) < 0.5 else Vector3.RIGHT
		var v_ax: = ax.cross(u_ax)   # u x v = ax -> CCW about the normal
		u_ax = v_ax.cross(ax)
		var eu: = absf(u_ax.x) * h.x + absf(u_ax.y) * h.y + absf(u_ax.z) * h.z
		var ev: = absf(v_ax.x) * h.x + absf(v_ax.y) * h.y + absf(v_ax.z) * h.z
		var u: = b * u_ax * eu
		var v: = b * v_ax * ev
		var fc: = c + n * e
		var fcol: = top_col if (ax == Vector3.UP and top_col.a >= 0.0) else col
		_quad(st, fc - u - v, fc + u - v, fc + u + v, fc - u + v, n, fcol, Vector2.ZERO, Vector2(eu * 2.0, ev * 2.0))


## A prism along `axis` from p0 to p1 (radius r0 -> r1, `sides` sides), with caps. COLOR.a: sway weight 0 at p0 .. 1.
static func _prism(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float, sides: int, col: Color,
		cap_col: Color, sway: = false, top_jag: = PackedFloat32Array()) -> void:
	var ax: = (p1 - p0).normalized()
	var t1: = ax.cross(Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).normalized()
	var t2: = ax.cross(t1)
	var length: = p0.distance_to(p1)
	var ring0: = []
	var ring1: = []
	for k in sides:
		var a: = TAU * k / sides
		var d: = t1 * cos(a) + t2 * sin(a)
		ring0.append(p0 + d * r0)
		var jag: = top_jag[k] if top_jag.size() == sides else 0.0
		ring1.append(p1 + d * r1 + ax * jag)
	var c0: = col
	var c1: = Color(col.r, col.g, col.b, 1.0 if sway else col.a)
	c0.a = 0.0 if sway else col.a
	for k in sides:
		var k2: = (k + 1) % sides
		var a0: Vector3 = ring0[k]
		var b0: Vector3 = ring0[k2]
		var a1: Vector3 = ring1[k]
		var b1: Vector3 = ring1[k2]
		var n: = ((a0 + b0) * 0.5 - p0 - ax * ((a0 + b0) * 0.5 - p0).dot(ax)).normalized()
		var u0: = float(k) / sides * TAU * r0
		var u1: = float(k + 1) / sides * TAU * r0
		# order a0, b0, b1, a1 is counter-clockwise seen from outside when (b0 - a0) x (a1 - a0) points out
		var quad: = [[a0, Vector2(u0, 0), c0], [b0, Vector2(u1, 0), c0], [b1, Vector2(u1, length), c1], [a1, Vector2(u0, length), c1]]
		if (b0 - a0).cross(a1 - a0).dot(n) < 0.0:
			quad = [quad[0], quad[3], quad[2], quad[1]]
		for idx in [0, 2, 1, 0, 3, 2]:
			st.set_normal(n)
			st.set_color(quad[idx][2])
			st.set_uv(quad[idx][1])
			st.add_vertex(quad[idx][0])
	for cap in 2:
		var ring: Array = ring0 if cap == 0 else ring1
		var cc: Vector3 = p0 if cap == 0 else p1 + ax * (0.0 if top_jag.is_empty() else top_jag[0] * 0.3)
		var n: = -ax if cap == 0 else ax
		for k in sides:
			var a: Vector3 = ring[k]
			var b: Vector3 = ring[(k + 1) % sides]
			var tri: = [cc, a, b]
			if (a - cc).cross(b - cc).dot(n) > 0.0:
				tri = [cc, b, a]
			for p: Vector3 in tri:
				st.set_normal(n)
				st.set_color(Color(cap_col.r, cap_col.g, cap_col.b, c1.a if cap == 1 else c0.a))
				st.set_uv(Vector2((p - cc).dot(t1), (p - cc).dot(t2)))
				st.add_vertex(p)


## A wooden fence segment along +x (3 m): one post at x = 0 and two rails to the next post.
static func fence(seed: = 51) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood: = Color(0.56, 0.42, 0.3)
	var cut: = Color(0.74, 0.6, 0.44)
	_box(st, Vector3(0, 0.55, 0), Vector3(0.07, 0.6, 0.07), Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)), wood.darkened(0.08), cut)
	for y in [0.42, 0.85]:
		var tilt: = rng.randf_range(-0.03, 0.03)
		var b: = Basis(Vector3.FORWARD, tilt)
		_box(st, Vector3(1.5, y + tilt * 1.5, 0.08), Vector3(1.55, 0.05, 0.03), b, wood, wood.lightened(0.1))
	st.generate_tangents()
	return st.commit()


## A fallen log along +x (about 4 m), moss on its top, light cut ends.
static func fallen_log(seed: = 61) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark: = Color(0.42, 0.33, 0.27)
	var cut: = Color(0.82, 0.68, 0.5)
	var r: = rng.randf_range(0.26, 0.34)
	_prism(st, Vector3(-2.0, r * 0.8, 0), Vector3(0.2, r * 0.85, 0.15), r, r * 0.95, 9, bark, cut)
	_prism(st, Vector3(0.2, r * 0.85, 0.15), Vector3(2.0, r * 0.75, 0.05), r * 0.95, r * 0.85, 9, bark, cut)
	# a broken branch stub
	_prism(st, Vector3(-0.6, r * 1.4, 0.0), Vector3(-0.3, r * 2.6, -0.3), 0.07, 0.05, 5, bark, cut)
	st.generate_tangents()
	var m: = st.commit()
	return _moss_top(m, Color(0.36, 0.56, 0.24))


## Mossy top: vertex colours of upward faces mixed toward `moss`.
static func _moss_top(m: ArrayMesh, moss: Color) -> ArrayMesh:
	var arrays: = m.surface_get_arrays(0)
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var c: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in c.size():
		var k: = smoothstep(0.45, 0.8, n[i].y)
		var a: = c[i].a
		c[i] = c[i].lerp(moss, k * 0.85)
		c[i].a = a
	arrays[Mesh.ARRAY_COLOR] = c
	var out: = ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


## A little cluster of mushrooms (red or brown caps, cream stems).
static func mushrooms(seed: = 71) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stem: = Color(0.93, 0.88, 0.76)
	var caps: = [Color(0.86, 0.26, 0.2), Color(0.72, 0.48, 0.3), Color(0.94, 0.62, 0.3)]
	var cap: Color = caps[rng.randi() % caps.size()]
	for k in rng.randi_range(3, 6):
		var a: = rng.randf() * TAU
		var d: = rng.randf_range(0.0, 0.45)
		var base: = Vector3(cos(a) * d, 0.0, sin(a) * d)
		var h: = rng.randf_range(0.18, 0.42)
		var lean: = Vector3(rng.randfn() * 0.03, 0, rng.randfn() * 0.03)
		_prism(st, base, base + Vector3(0, h, 0) + lean, 0.04, 0.03, 6, stem, stem)
		var cr: = h * rng.randf_range(0.45, 0.7)
		# cap: a low cone (flat underside, the gills darker)
		_prism(st, base + Vector3(0, h, 0) + lean, base + Vector3(0, h + cr * 0.55, 0) + lean, cr, cr * 0.15, 8, cap, cap.lerp(stem, 0.4))
	return st.commit()


## A clump of reeds: tall thin blades (green to straw at the tips) and a few cattails. COLOR.a: sway weight.
static func reeds(seed: = 81) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var green: = Color(0.36, 0.56, 0.24)
	var straw: = Color(0.72, 0.7, 0.38)
	for k in rng.randi_range(14, 20):
		var a: = rng.randf() * TAU
		var d: = rng.randf_range(0.0, 0.35)
		var base: = Vector3(cos(a) * d, 0.0, sin(a) * d)
		var h: = rng.randf_range(1.0, 1.9)
		var lean: = Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.1, 0.45) + Vector3(rng.randfn(), 0, rng.randfn()) * 0.06
		var side: = Vector3(-sin(a), 0, cos(a)).rotated(Vector3.UP, rng.randf_range(-0.8, 0.8)) * rng.randf_range(0.025, 0.04)
		var segs: = 3
		for s in segs:
			var t0: = float(s) / segs
			var t1: = float(s + 1) / segs
			var p0: = base + Vector3(0, h * t0, 0) + lean * t0 * t0 * h
			var p1: = base + Vector3(0, h * t1, 0) + lean * t1 * t1 * h
			var w0: = 1.0 - t0 * 0.85
			var w1: = 1.0 - t1 * 0.85
			var c0: = green.lerp(straw, t0 * t0)
			var c1: = green.lerp(straw, t1 * t1)
			c0.a = t0
			c1.a = t1
			var n: = side.cross(p1 - p0).normalized()
			var pts: = [p0 - side * w0, p0 + side * w0, p1 + side * w1, p1 - side * w1]
			var cols: = [c0, c0, c1, c1]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_normal((n + Vector3.UP * 0.6).normalized())
				st.set_color(cols[idx])
				st.set_uv(Vector2(0, 0))
				st.add_vertex(pts[idx])
	var brown: = Color(0.42, 0.27, 0.16)
	for k in rng.randi_range(2, 4):
		var a: = rng.randf() * TAU
		var base: = Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.05, 0.25)
		var h: = rng.randf_range(1.3, 1.8)
		var top: = base + Vector3(cos(a) * 0.15, h, sin(a) * 0.15)
		var stalk: = Color(0.5, 0.58, 0.3, 0.0)
		_prism(st, base, top, 0.012, 0.01, 4, stalk, stalk, true)
		var head0: = top - Vector3(0, 0.32, 0)
		var hc: = brown
		hc.a = 0.85
		_prism(st, head0, top - Vector3(0, 0.05, 0), 0.035, 0.035, 6, hc, hc)
	return st.commit()


## A fern: fronds (fir-spray inserts) arching out of the middle, lit as one round clump.
static func fern(seed: = 91) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c: = Vector3(0, 0.35, 0)
	var r: = Vector3(0.9, 0.5, 0.9)
	var n: = rng.randi_range(7, 9)
	for k in n:
		var a: = TAU * (k + rng.randf_range(-0.25, 0.25)) / n
		var grow: = Vector3(cos(a), rng.randf_range(0.6, 1.1), sin(a)).normalized()
		_leaf_insert(st, rng, Vector3(0, 0.02, 0), grow, rng.randf_range(0.9, 1.3), rng.randf_range(0.25, 0.4),
			rng.randf_range(0.45, 0.7), 2, c, c, r, 0.0, 1.0)
	var m: = st.commit()
	m.custom_aabb = m.get_aabb().grow(0.3)
	return m


## Ruins (old stone): "column" (a broken column on its base, a fallen drum next to it), "arch" (two piers and an
## arch of wedge stones), "wall" (courses of blocks, broken along the top).
static func ruin(kind: String, seed: = 101) -> ArrayMesh:
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var st: = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white: = Color(1, 1, 1)
	match kind:
		"column":
			_box(st, Vector3(0, 0.2, 0), Vector3(0.75, 0.2, 0.75), Basis(), white)
			_box(st, Vector3(0, 0.5, 0), Vector3(0.6, 0.1, 0.6), Basis(), white)
			var h: = rng.randf_range(2.2, 4.2)
			var jag: = PackedFloat32Array()
			for k in 10:
				jag.append(rng.randf_range(-0.5, 0.0))
			_prism(st, Vector3(0, 0.6, 0), Vector3(0, 0.6 + h, 0), 0.44, 0.4, 10, white, white, false, jag)
			if rng.randf() < 0.7:
				var a: = rng.randf() * TAU
				var p: = Vector3(cos(a), 0.0, sin(a)) * 1.6
				var dir: = Vector3(-sin(a), 0.0, cos(a))
				_prism(st, p + Vector3(0, 0.4, 0) - dir * 0.5, p + Vector3(0, 0.4, 0) + dir * 0.5, 0.4, 0.4, 10, white, white)
		"arch":
			var span: = 1.6
			var ph: = rng.randf_range(2.6, 3.2)
			for sx in [-1.0, 1.0]:
				_box(st, Vector3(sx * (span + 0.4), ph * 0.5, 0), Vector3(0.4, ph * 0.5, 0.45), Basis(), white)
			var n: = 9
			var rad: = span + 0.4
			for k in n:
				if k == n - 1 and rng.randf() < 0.4:
					continue   # a missing stone
				var a: = PI * (k + 0.5) / n
				var p: = Vector3(-cos(a) * rad, ph + sin(a) * rad * 0.85, 0)
				_box(st, p, Vector3(0.36, 0.22, 0.45), Basis(Vector3.BACK, a - PI * 0.5), white)
		"wall":
			var length: = rng.randf_range(4.0, 6.5)
			var rows: = rng.randi_range(4, 6)
			for row in rows:
				var x: = -length * 0.5 + (0.3 if row % 2 == 1 else 0.0)
				var keep: = 1.0 - float(row) / rows * 0.6
				while x < length * 0.5:
					var bl: = rng.randf_range(0.6, 1.1)
					if rng.randf() < keep:
						_box(st, Vector3(x + bl * 0.5, 0.21 + row * 0.42, rng.randf_range(-0.03, 0.03)),
							Vector3(bl * 0.5 - 0.02, 0.2, 0.32), Basis(Vector3.UP, rng.randf_range(-0.04, 0.04)), white)
					x += bl
	return st.commit()
