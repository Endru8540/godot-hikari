# GDScript micro-benchmarks (ns per iteration). Run from a scene: load("res://gdbench_runner.gd").new().run().
# GDB_ONLY=call runs only the self-call kernel, GDB_N sets the iteration count (for callgrind).
extends RefCounted
# GDScript micro-benchmarks of typical game code. Each kernel runs N iterations; prints ns per iteration.
# Usage: godot --headless --path . --script gdbench.gd

var N := 2_000_000

func run() -> void:
	var only := OS.get_environment("GDB_ONLY")
	if OS.get_environment("GDB_N") != "":
		N = int(OS.get_environment("GDB_N"))
	if only == "call":
		_call_typed()
		return
	var results := {}
	results["int loop typed"] = _time(_int_typed)
	results["int loop untyped"] = _time(_int_untyped)
	results["float math typed"] = _time(_float_typed)
	results["Vector3 math typed"] = _time(_vec_typed)
	results["Vector3 math untyped"] = _time(_vec_untyped)
	results["call typed func"] = _time(_call_typed)
	results["PackedFloat32Array sum"] = _time(_packed_sum)
	results["Array[int] sum"] = _time(_array_sum)
	results["Dictionary StringName get"] = _time(_dict_get)
	results["Node3D.position += "] = _time(_node_prop)
	results["RefCounted.new()"] = _time(_new_obj)
	for k in results:
		print("%-28s %8.1f ns/iter" % [k, results[k]])

func _time(f: Callable) -> float:
	f.call() # Warm up.
	var best := INF
	for r in 3:
		var t := Time.get_ticks_usec()
		f.call()
		best = minf(best, float(Time.get_ticks_usec() - t))
	return best * 1000.0 / N

func _int_typed() -> void:
	var s: int = 0
	for i: int in N:
		s += i * 3 + (i >> 2)
	_sink(s)

func _int_untyped() -> void:
	var s = 0
	for i in N:
		s += i * 3 + (i >> 2)
	_sink(s)

func _float_typed() -> void:
	var s: float = 0.0
	var x: float = 0.0
	for i: int in N:
		x += 0.001
		s += x * x * 0.5 - x
	_sink(s)

func _vec_typed() -> void:
	var v := Vector3(1, 2, 3)
	var a := Vector3(0.1, 0.2, 0.3)
	var d: float = 0.0
	for i: int in N:
		v = v * 0.999 + a
		d += v.dot(a)
	_sink(d)

func _vec_untyped() -> void:
	var v = Vector3(1, 2, 3)
	var a = Vector3(0.1, 0.2, 0.3)
	var d = 0.0
	for i in N:
		v = v * 0.999 + a
		d += v.dot(a)
	_sink(d)

func _add(a: int, b: int) -> int:
	return a + b

func _call_typed() -> void:
	var s: int = 0
	for i: int in N:
		s = _add(s, i)
	_sink(s)

var packed := PackedFloat32Array()
var typed_array: Array[int] = []

func _packed_sum() -> void:
	if packed.is_empty():
		packed.resize(N)
	var s: float = 0.0
	for x: float in packed:
		s += x
	_sink(s)

func _array_sum() -> void:
	if typed_array.is_empty():
		typed_array.resize(N)
	var s: int = 0
	for x: int in typed_array:
		s += x
	_sink(s)

var dict := {&"health": 10, &"speed": 2, &"armor": 3}

func _dict_get() -> void:
	var s: int = 0
	for i: int in N:
		s += dict[&"speed"]
	_sink(s)

var node: Node3D

func _node_prop() -> void:
	if node == null:
		node = Node3D.new()
	for i: int in N:
		node.position += Vector3(0.001, 0, 0)
	_sink(node.position.x)

func _new_obj() -> void:
	for i: int in N:
		var o := RefCounted.new()
	_sink(0)

var sink_value: Variant
func _sink(v: Variant) -> void:
	sink_value = v
