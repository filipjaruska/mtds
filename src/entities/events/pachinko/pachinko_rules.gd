extends RefCounted
class_name PachinkoRules
## Pachinko balls. Win or lose is rolled first, then a bounce path that lands
## there is made, so every peer can replay the same path. Middle pocket (0) wins.

const ROWS := 6

## `count` balls: [{path: Array[int] (ROWS bounces of -1 or +1), win: bool}].
static func roll_balls(count: int, win_chance: float, rng: RandomNumberGenerator) -> Array:
	var balls: Array = []
	for i in range(count):
		var win := rng.randf() < win_chance
		balls.append({"path": _path_to(win, rng), "win": win})
	return balls

## Sum of the bounces. 0 is the middle pocket.
static func pocket(path: Array) -> int:
	var sum := 0
	for step in path:
		sum += step
	return sum

static func is_win(path: Array) -> bool:
	return pocket(path) == 0

static func _path_to(win: bool, rng: RandomNumberGenerator) -> Array[int]:
	var path: Array[int] = []
	if win:
		# Equal lefts and rights (ROWS is even).
		for i in range(ROWS):
			path.append(-1 if i % 2 == 0 else 1)
		for i in range(path.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp := path[i]
			path[i] = path[j]
			path[j] = tmp
		return path
	while true:
		path.clear()
		for i in range(ROWS):
			path.append(-1 if rng.randf() < 0.5 else 1)
		if pocket(path) != 0:
			return path
	return path
