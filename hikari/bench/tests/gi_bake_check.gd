extends Node3D
func _ready() -> void:
	var sun := DirectionalLight3D.new()
	add_child(sun)
	BenchLake.build_terrain(self, Color(0.4, 0.6, 0.3))
	BenchLake.build_water(self)
	var atm := HikariAtmosphere.new()
	atm.sun = sun
	add_child(atm)
	var gi := HikariGI.new()
	gi.size = Vector3(26, 10, 26); gi.position = Vector3(0, 3, 0); gi.rays = 64
	gi.atmosphere = atm; gi.bake_root = self
	add_child(gi)
	var s := await gi.bake()
	var sky := gi.data.sky
	var mn := 9.0; var mx := -9.0; var bmax := 0.0
	for i in range(0, sky.size(), 4):
		mn = minf(mn, sky[i]); mx = maxf(mx, sky[i])
	for i in range(0, gi.data.bounce_a.size(), 4):
		bmax = maxf(bmax, gi.data.bounce_a[i + 1])
	print("CHECK baked ", gi.data.grid, " ", s, " s sky ", mn, "..", mx, " bounce g max ", bmax)
	get_tree().quit()
