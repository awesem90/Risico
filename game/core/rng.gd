## Seeded randomness for dice and setup.
##
## Everything random in the game goes through one of these. Passing an explicit
## seed makes a whole match reproducible, which the tests rely on and which
## build 2 needs when the dice move server-side.
class_name GameRng
extends RefCounted

var _rng := RandomNumberGenerator.new()
var seed_value: int = 0


func _init(p_seed: int = 0) -> void:
	if p_seed == 0:
		_rng.randomize()
		seed_value = int(_rng.seed)
	else:
		seed_value = p_seed
		_rng.seed = p_seed


func die() -> int:
	return _rng.randi_range(1, 6)


## n dice, highest first - the order combat compares them in.
func dice(n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(die())
	out.sort()
	out.reverse()
	return out


func pick(arr: Array):
	return arr[_rng.randi_range(0, arr.size() - 1)]


func shuffled(arr: Array) -> Array:
	var out := arr.duplicate()
	# Fisher-Yates, driven by our own generator so the seed controls it.
	for i in range(out.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out
