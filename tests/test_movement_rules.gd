extends "res://tests/test_case.gd"
## Movement math: the dash direction (and, as it grows, the walk build-up,
## the slide and the stillness haze).

func test_dash_goes_along_the_movement_keys() -> void:
	check_eq(MovementRules.dash_direction(Vector2(1, 0), Vector2(0, 1)), Vector2(1, 0), "keys win over the aim")
	check(MovementRules.dash_direction(Vector2(0.4, 0), Vector2.ZERO).is_equal_approx(Vector2(1, 0)), "a half-tilted stick still dashes all the way")

func test_dash_without_keys_goes_toward_the_aim() -> void:
	check(MovementRules.dash_direction(Vector2.ZERO, Vector2(0, -3)).is_equal_approx(Vector2(0, -1)), "no keys: toward the aim")
	check_eq(MovementRules.dash_direction(Vector2.ZERO, Vector2.ZERO), Vector2.RIGHT, "nothing at all: still somewhere")

func test_walking_builds_up_a_little_speed() -> void:
	check_eq(MovementRules.walk_speed(200.0, 220.0, 0.0, 3.0), 200.0, "starts at the walk speed")
	check_eq(MovementRules.walk_speed(200.0, 220.0, 1.5, 3.0), 210.0, "halfway")
	check_eq(MovementRules.walk_speed(200.0, 220.0, 9.0, 3.0), 220.0, "no more than the top")
	check_eq(MovementRules.walk_speed(200.0, 220.0, 1.0, 0.0), 220.0, "no ramp: the top at once")

func test_the_slide_eases_out() -> void:
	check_eq(MovementRules.slide_speed(800.0, 0.0, 0.8), 800.0, "starts at the dash speed")
	var mid := MovementRules.slide_speed(800.0, 0.4, 0.8)
	check(mid < 800.0 and mid > 0.0, "slows down: %s" % mid)
	check(MovementRules.slide_speed(800.0, 0.2, 0.8) > mid, "steadily")
	check_eq(MovementRules.slide_speed(800.0, 0.8, 0.8), 0.0, "stops at the end")
	check_eq(MovementRules.slide_speed(800.0, 5.0, 0.8), 0.0, "and stays stopped")
