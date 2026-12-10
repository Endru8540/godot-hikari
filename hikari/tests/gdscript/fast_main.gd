extends Node
func _ready() -> void:
	var b := FastBase.new()
	var d := FastDerived.new()
	print("FASTTEST conv=", d.conv_test(), " base f=", b.f(1), " derived f=", d.f(1), " h=", d.h(), " defaults=", d.use_defaults())
	b.free(); d.free()
	var r := FastRC.new()
	r.keep()
	r = null # Only the static holder keeps it now.
	print("FASTTEST drop=", FastRC.holder[0].drop_and_read())
	var r2 := FastRC.new()
	print("FASTTEST me=", r2.me() == r2, " chain=", r2.chain(50), " str=", r2.use_strings(), " refs=", r2.get_reference_count())
	var r3 := FastRC.new()
	var st = r3.call("start_wait")
	r3.ping.emit()
	print("FASTTEST await refs=", r3.get_reference_count(), " st=", st != null)
	r2 = null
	r3 = null
	get_tree().quit()
