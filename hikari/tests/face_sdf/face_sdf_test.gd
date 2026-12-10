extends SceneTree
# Run from a project that contains hikari/toon/hikari_face_sdf.gd: godot --headless --script face_sdf_test.gd
# HikariFaceSDF check: a 64x64 "face" with masks whose lit area is x < edge(angle). The baked red channel at each
# texel must match the analytic threshold of the angle at which the edge reaches it (within interpolation error).
func _initialize() -> void:
	var angles := PackedFloat32Array([0.0, 45.0, 90.0, 135.0, 180.0])
	var edges := [64.0, 48.0, 32.0, 16.0, 0.0] # Lit for x < edge.
	var masks: Array[Image] = []
	for e in edges:
		var img := Image.create(64, 64, false, Image.FORMAT_L8)
		for y in 64:
			for x in 64:
				img.set_pixel(x, y, Color.WHITE if x + 0.5 < e else Color.BLACK)
		masks.push_back(img)
	var t0 := Time.get_ticks_msec()
	var out := HikariFaceSDF.bake(masks, angles)
	print("bake ms ", Time.get_ticks_msec() - t0, " format ", out.get_format())
	var worst := 0.0
	for x in range(2, 62):
		# Edge passes texel center x+0.5 when edge = x+0.5 -> angle = (64 - (x+0.5)) / 64 * 180.
		var angle := (64.0 - (x + 0.5)) / 64.0 * 180.0
		var expected := (1.0 - cos(deg_to_rad(angle))) * 0.5
		var got := out.get_pixel(x, 32).r
		worst = maxf(worst, absf(got - expected))
	# Green = mirrored masks: lit for x >= 64 - edge.
	var g_expected := (1.0 - cos(deg_to_rad((10.5) / 64.0 * 180.0))) * 0.5
	print("worst red error ", worst, " green at x=10: ", out.get_pixel(10, 32).g, " expected ", g_expected)
	quit()
