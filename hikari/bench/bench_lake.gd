class_name BenchLake
extends RefCounted
## Ground with a ring of water around the center (the characters' island), for the water stage and tests.
## The ring runs from 4.6 m to 9.2 m from the center, up to 1.7 m deep, with a sandy bottom.

const INNER := 4.6
const OUTER := 9.2
const DEPTH := 1.7
const WATER_LEVEL := -0.22
const DETAIL_HALF := 12.0
const DETAIL_STEP := 0.125
const FAR_HALF := 80.0


static func height(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var dip := smoothstep(INNER, INNER + 1.1, r) * (1.0 - smoothstep(OUTER - 1.6, OUTER, r))
	# Uneven bottom, no visible pattern.
	var bumps := sin(x * 0.9 + 1.3) * cos(z * 1.1 - 0.4) * 0.18 + sin(x * 2.3 - z * 1.7) * 0.06
	return -DEPTH * dip + bumps * dip


## Adds the terrain and the water under p_parent; returns them.
static func build(p_parent: Node, p_ground_color: Color) -> Array[Node3D]:
	return [build_terrain(p_parent, p_ground_color), build_water(p_parent)]


## The ground with the lake bed. It casts no shadows: it is nearly flat, and its many small triangles would be drawn
## again in every shadow cascade.
static func build_terrain(p_parent: Node, p_ground_color: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sand := Color(0.78, 0.72, 0.56)
	var n := int(DETAIL_HALF * 2.0 / DETAIL_STEP)
	for iz in n + 1:
		for ix in n + 1:
			var x := -DETAIL_HALF + ix * DETAIL_STEP
			var z := -DETAIL_HALF + iz * DETAIL_STEP
			var y := height(x, z)
			st.set_color(p_ground_color.lerp(sand, smoothstep(0.0, -0.35, y + 0.05)))
			st.set_uv(Vector2(x, z))
			st.add_vertex(Vector3(x, y, z))
	for iz in n:
		for ix in n:
			var i := iz * (n + 1) + ix
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + n + 1)
			st.add_index(i + 1)
			st.add_index(i + n + 2)
			st.add_index(i + n + 1)
	# Flat ground around the detailed square.
	var base := (n + 1) * (n + 1)
	var rects := [
		Rect2(-FAR_HALF, -FAR_HALF, FAR_HALF * 2.0, FAR_HALF - DETAIL_HALF),
		Rect2(-FAR_HALF, DETAIL_HALF, FAR_HALF * 2.0, FAR_HALF - DETAIL_HALF),
		Rect2(-FAR_HALF, -DETAIL_HALF, FAR_HALF - DETAIL_HALF, DETAIL_HALF * 2.0),
		Rect2(DETAIL_HALF, -DETAIL_HALF, FAR_HALF - DETAIL_HALF, DETAIL_HALF * 2.0),
	]
	for rect: Rect2 in rects:
		for corner in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
			st.set_color(p_ground_color)
			st.set_uv(corner)
			st.add_vertex(Vector3(corner.x, 0.0, corner.y))
		for k in [0, 1, 3, 1, 2, 3]:
			st.add_index(base + k)
		base += 4
	st.generate_normals()
	var terrain := MeshInstance3D.new()
	terrain.name = "LakeTerrain"
	terrain.mesh = st.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.85
	terrain.material_override = material
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p_parent.add_child(terrain)
	return terrain


static func build_water(p_parent: Node) -> HikariWater:
	var water := HikariWater.new()
	water.name = "Lake"
	water.size = Vector2(OUTER * 2.0 + 1.0, OUTER * 2.0 + 1.0)
	water.position.y = WATER_LEVEL
	p_parent.add_child(water)
	return water
