class_name FastBase
extends Node
func g(x: int) -> int:
	return x + 1
func f(x: int) -> int:
	return g(x) * 10
func h() -> String:
	return get_class() + ":" + str(get_child_count())
func defaults(a: int, b: int = 5) -> int:
	return a + b
func use_defaults() -> int:
	return defaults(1) + defaults(1, 2)
func takes_float(x: float) -> float:
	return x * 0.5
func takes_typed(a: Array[int]) -> int:
	return a.size()
func takes_vec(v: Vector3) -> float:
	return v.length()
func conv_test() -> String:
	var arr: Array[int] = [1, 2, 3]
	return str(takes_float(3), ",", takes_typed(arr), ",", takes_vec(Vector3(3, 4, 0)))
