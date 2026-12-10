class_name FastRC
extends RefCounted
static var holder: Array = []
var value := 7
signal ping
func keep() -> void:
	holder.append(self)
func drop_and_read() -> int:
	return _drop() + value
func _drop() -> int:
	holder.clear() # The last outside reference goes away during the call.
	return value * 2
func me() -> FastRC:
	return self
func chain(n: int) -> int:
	return 0 if n == 0 else 1 + chain(n - 1)
func waits() -> int:
	await ping
	return value + 1
func start_wait() -> int:
	return await waits()
func strings(s: String, v: Vector3, t: Transform3D, d: Dictionary) -> String:
	return s + str(v) + str(t.origin) + str(d.size())
func use_strings() -> String:
	return strings("a", Vector3(1, 2, 3), Transform3D(Basis(), Vector3(4, 5, 6)), {1: 2})
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		print("FASTRC freed value=", value)
