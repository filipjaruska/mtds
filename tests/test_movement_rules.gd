extends "res://tests/test_case.gd"
## Movement math: the dash direction (and, as it grows, the walk build-up,
## the slide and the stillness haze).

func test_dash_goes_along_the_movement_keys() -> void:
	check_eq(MovementRules.dash_direction(Vector2(1, 0), Vector2(0, 1)), Vector2(1, 0), "keys win over the aim")
	check(MovementRules.dash_direction(Vector2(0.4, 0), Vector2.ZERO).is_equal_approx(Vector2(1, 0)), "a half-tilted stick still dashes all the way")

func test_dash_without_keys_goes_toward_the_aim() -> void:
	check(MovementRules.dash_direction(Vector2.ZERO, Vector2(0, -3)).is_equal_approx(Vector2(0, -1)), "no keys: toward the aim")
	check_eq(MovementRules.dash_direction(Vector2.ZERO, Vector2.ZERO), Vector2.RIGHT, "nothing at all: still somewhere")
