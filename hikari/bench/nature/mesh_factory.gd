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


static func _blob(st: SurfaceTool, rng: RandomNumberGenerator, c: Vector3, r: float, count: int, card: float,
		crown_c: Vector3, crown_r: Vector3, y0: float, h: float, cone: = false) -> void:

	var shape: = Vector3(rng.randf_range(0.8, 1.3), rng.randf_range(0.65, 1.05), rng.randf_range(0.8, 1.3))
	_core(st, rng, c, shape * r * 0.45, crown_c, crown_r, y0, h, cone) # Small: the cards cover it, it only fills gaps.
	for i in count:

		var d: = Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var outer: = rng.randf() < 0.8
		var p: = c + d * shape * r * (rng.randf_range(0.8, 1.0) if outer else rng.randf_range(0.3, 0.65))
		var n_blob: = (p - c).normalized()
		var n_crown: Vector3
		if cone:
			var q: = p - crown_c
			n_crown = Vector3(q.x, crown_r.y, q.z).normalized()
		else:
			n_crown = ((p - crown_c) / crown_r).normalized()
		var n: = (n_blob * 0.1 + n_crown * 0.9).normalized()
		var inner: = 1.0 - clampf(((p - crown_c) / crown_r).length(), 0.0, 1.0)
		# Facing out of the clump, a little up (clumps catch the sky), turned at random about that direction.
		var face: = (n_blob * 0.65 + n_crown * 0.35 + Vector3.UP * 0.3).normalized()
		face = face.rotated(Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized(), rng.randf_range(-0.35, 0.35))
		_leaf_card(st, rng, p, face, card * rng.randf_range(0.85, 1.2), n, clampf((p.y - y0) / h, 0.0, 1.0), inner)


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
	var per: = 22 if lod == 0 else 9
	for bl in blobs:
		_blob(st, rng, bl[0], bl[1], per if bl[1] < 1.85 else per + 6, 2.0 if lod == 0 else 2.6, crown_c, crown_r, crown_c.y - crown_r.y, crown_r.y * 2.0)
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

	var segs: = 8 if lod == 0 else 6
	var rings: = 8 if lod == 0 else 5
	for k in rings:
		var t0: = float(k) / rings
		var t1: = float(k + 1) / rings
		for sgi in segs:
			var a0: = TAU * sgi / segs
			var a1: = TAU * (sgi + 1) / segs
			var pts: = []
			for tt in [[t0, a0], [t1, a0], [t1, a1], [t0, a1]]:
				var r: = _fir_radius(tt[0], R) * 0.8
				var dr: = (_fir_radius(minf(tt[0] + 0.01, 1.0), R) - _fir_radius(tt[0], R)) * 0.8 / (0.01 * H)
				var n: = Vector3(cos(tt[1]), -dr, sin(tt[1])).normalized()
				pts.append([Vector3(cos(tt[1]) * r, y0 + tt[0] * H, sin(tt[1]) * r), n, tt[0]])
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_normal(pts[idx][1])
				st.set_uv(Vector2(0.5, 0.5))
				st.set_uv2(Vector2.ZERO)
				st.set_color(Color(pts[idx][2], 0.55, 0.5))
				st.add_vertex(pts[idx][0])

	var step: = 0.5 if lod == 0 else 0.9
	var y: = y0 + 0.15
	while y < y0 + H - 0.2:
		var t: = (y - y0) / H
		var r: = _fir_radius(t, R)
		var dr: = (_fir_radius(minf(t + 0.01, 1.0), R) - r) / (0.01 * H)
		var count: = maxi(3, int(TAU * r / (0.7 if lod == 0 else 1.2)))
		for k in count:
			var a: = TAU * (k + rng.randf() * 0.8) / count
			var rr: = r * rng.randf_range(0.88, 1.02)
			var p: = Vector3(cos(a) * rr, y + rng.randf_range(-0.12, 0.12), sin(a) * rr)
			var n: = Vector3(cos(a), -dr, sin(a)).normalized()
			var size: = lerpf(0.8, 1.2, clampf(r / R, 0.0, 1.0)) * (1.0 if lod == 0 else 1.6)
			_bb_card(st, rng, p, size, n, t, 0.0)
		y += step
	_bb_card(st, rng, Vector3(0, y0 + H - 0.25, 0), 0.7, Vector3.UP, 1.0, 0.0)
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
	_blob(st, rng, crown_c + Vector3(0, 0.15, 0), 0.75, 24 if lod == 0 else 10, 0.95, crown_c, crown_r, 0.0, 1.6)
	for b in 4:
		var a: = TAU * b / 4.0 + rng.randf() * 0.5
		var c: = crown_c + Vector3(cos(a) * 0.6, rng.randf_range(-0.25, 0.1), sin(a) * 0.6)
		_blob(st, rng, c, rng.randf_range(0.5, 0.65), 15 if lod == 0 else 6, 0.85, crown_c, crown_r, 0.0, 1.6)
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


static func rock(subdiv: int, seed: int, style: = "boulder") -> ArrayMesh:
	var verts: PackedVector3Array
	var faces: PackedInt32Array
	var ico: = _icosphere(subdiv)
	verts = ico[0]
	faces = ico[1]
	var noise: = FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.9
	noise.fractal_octaves = 3
	var rng: = RandomNumberGenerator.new()
	rng.seed = seed
	var planes: Array = []
	for k in (16 if style != "pebble" else 7):
		var n: = Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 1), rng.randf_range(-1, 1)).normalized()
		planes.append([n, rng.randf_range(0.55, 0.8)])
	var stretch: = Vector3(1.0, 0.72, 0.9)
	if style == "cliff":
		stretch = Vector3(1.25, 1.2, 1.0)
	elif style == "pebble":
		stretch = Vector3(1.0, 0.55, 0.8)
	var facet_n: = PackedVector3Array()
	facet_n.resize(verts.size())
	var facet_w: = PackedFloat32Array()
	facet_w.resize(verts.size())
	for i in verts.size():
		var p: = verts[i]
		p *= 1.0 + noise.get_noise_3dv(p * 1.3) * 0.16
		var best: = 0.0
		for pl in planes:
			var d: float = p.dot(pl[0]) - pl[1]
			if d > 0.0:
				p -= pl[0] * d
				if d > best:
					best = d
					facet_n[i] = pl[0]
		facet_w[i] = clampf(best / 0.06, 0.0, 1.0)
		verts[i] = p * stretch

	var normals: = PackedVector3Array()
	normals.resize(verts.size())
	for f in range(0, faces.size(), 3):
		var a: = verts[faces[f]]
		var b: = verts[faces[f + 1]]
		var c: = verts[faces[f + 2]]
		var fn: = (b - a).cross(c - a)
		normals[faces[f]] += fn
		normals[faces[f + 1]] += fn
		normals[faces[f + 2]] += fn
	for i in normals.size():
		var sm: = normals[i].normalized()
		if facet_w[i] > 0.0:
			var fnw: = (facet_n[i] / stretch).normalized()
			sm = sm.lerp(fnw, facet_w[i] * 0.85).normalized()
		normals[i] = sm

	var min_y: = 1000000000.0
	for v in verts:
		min_y = minf(min_y, v.y)
	var arrays: = []
	arrays.resize(Mesh.ARRAY_MAX)
	var colors: = PackedColorArray()
	for i in verts.size():
		verts[i].y -= min_y * 0.35
		colors.append(Color(clampf(verts[i].y, 0, 1), 1, rng.randf()))
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = faces
	var m: = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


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
