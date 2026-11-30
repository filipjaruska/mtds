extends "res://tests/test_case.gd"
## Pachinko: the balls' bounce paths and which ones win.

func test_paths_land_where_they_were_rolled() -> void:
	var rng := RandomNumberGenerator.new()
	for game_seed in range(50):
		rng.seed = game_seed
		for ball in PachinkoRules.roll_balls(3, 0.5, rng):
			check_eq(ball.path.size(), PachinkoRules.ROWS, "a bounce per row")
			check(ball.path.all(func(step): return step == -1 or step == 1), "left or right")
			check_eq(PachinkoRules.is_win(ball.path), ball.win, "a winning ball lands in the middle, a losing one does not")

func test_win_chance() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var wins := 0
	for ball in PachinkoRules.roll_balls(3000, 1.0 / 3.0, rng):
		if ball.win:
			wins += 1
	check(wins > 850 and wins < 1150, "about a third win: %d of 3000" % wins)
	check(PachinkoRules.roll_balls(20, 0.0, rng).all(func(b): return not b.win), "chance 0: never")
	check(PachinkoRules.roll_balls(20, 1.0, rng).all(func(b): return b.win), "chance 1: always")

func test_pockets() -> void:
	check_eq(PachinkoRules.pocket([1, 1, -1, 1, -1, -1]), 0)
	check_eq(PachinkoRules.pocket([1, 1, 1, 1, 1, 1]), 6)
	check(not PachinkoRules.is_win([1, 1, 1, -1, -1, 1]))
