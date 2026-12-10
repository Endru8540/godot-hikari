extends SceneTree
# Runs the benchmark's last stage briefly, then drives the free camera with mouse and touch events and saves
# screenshots to /tmp/freecam_*.png. Run with HIKARI_BENCH_QUICK=1 and -- --stage=1.

var bench: Node
var step := 0
var wait := 0

func _initialize() -> void:
	change_scene_to_file("res://main.tscn")

func _process(_delta: float) -> bool:
	if bench == null:
		bench = current_scene
		return false
	if not bench.finished:
		return false
	wait += 1
	if wait < 5:
		return false
	wait = 0
	match step:
		0:
			_shot("0_results")
			bench._toggle_free_camera()
		1:
			_shot("1_free")
			var drag := InputEventMouseMotion.new()
			drag.button_mask = MOUSE_BUTTON_MASK_LEFT
			drag.relative = Vector2(260, -60)
			Input.parse_input_event(drag)
		2:
			_shot("2_rotated")
			for i in 12:
				var wheel := InputEventMouseButton.new()
				wheel.button_index = MOUSE_BUTTON_WHEEL_UP
				wheel.pressed = true
				Input.parse_input_event(wheel)
		3:
			_shot("3_zoomed")
			var t0 := InputEventScreenTouch.new(); t0.index = 0; t0.position = Vector2(500, 360); t0.pressed = true
			var t1 := InputEventScreenTouch.new(); t1.index = 1; t1.position = Vector2(700, 360); t1.pressed = true
			Input.parse_input_event(t0); Input.parse_input_event(t1)
			var d := InputEventScreenDrag.new(); d.index = 1; d.position = Vector2(600, 360); d.relative = Vector2(-100, 0)
			Input.parse_input_event(d)
		4:
			_shot("4_pinched_out")
			print("FREECAM distance=", bench.orbit_distance, " yaw=", bench.orbit_yaw, " pitch=", bench.orbit_pitch)
			quit()
	step += 1
	return false

func _shot(p_name: String) -> void:
	root.get_texture().get_image().save_png("/tmp/freecam_%s.png" % p_name)
