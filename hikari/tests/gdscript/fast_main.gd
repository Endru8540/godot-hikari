extends Node
func _ready() -> void:
	var b := FastBase.new()
	var d := FastDerived.new()
	print("FASTTEST conv=", d.conv_test(), " base f=", b.f(1), " derived f=", d.f(1), " h=", d.h(), " defaults=", d.use_defaults())
	b.free(); d.free()
	get_tree().quit()
