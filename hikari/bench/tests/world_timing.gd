extends Node3D
# Main-thread cost of HikariWorld while moving (headless: scripts and scene work only). Prints the slowest frames.
var world: HikariWorld
var source: BenchWorld
var cam: Camera3D
var t := 0.0
var frame_times: Array[float] = []
var last := 0


func _ready() -> void:
	cam = Camera3D.new()
	add_child(cam)
	source = BenchWorld.new()
	world = HikariWorld.new()
	world.source = source
	world.focus = cam
	add_child(world)
	last = Time.get_ticks_usec()


func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	if t > 8.0:
		frame_times.push_back((now - last) / 1000.0)
	last = now
	t += delta
	var speed := 6.0 if t < 30.0 else 22.0
	var d := 40.0 + t * speed
	cam.position = world.to_global_position(Vector3(d * 0.3, source.height_at(d * 0.3, d) + 1.7, d))
	if t > 50.0:
		frame_times.sort()
		var n := frame_times.size()
		print("TIMING frames %d median %.2f ms p99 %.2f ms max %.2f ms worst5 %s" % [n, frame_times[n / 2], frame_times[int(n * 0.99)], frame_times[n - 1], frame_times.slice(n - 5)])
		print("STATS ", world.stats)
		get_tree().quit()
