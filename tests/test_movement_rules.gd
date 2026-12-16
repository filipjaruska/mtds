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

# The stillness haze (defaults from game_rules: radius 150, core = hitbox 26, slowest 5%).
const R := 150.0
const CORE := 26.0
const SLOWEST := 0.05

func test_the_haze_builds_while_still() -> void:
	check_eq(MovementRules.haze_strength(0.2, 0.3, 1.5), 0.0, "nothing at first")
	check(is_equal_approx(MovementRules.haze_strength(1.05, 0.3, 1.5), 0.5), "halfway")
	check_eq(MovementRules.haze_strength(5.0, 0.3, 1.5), 1.0, "full, and no more")

func test_bullets_slow_more_the_deeper_they_get() -> void:
	check_eq(MovementRules.haze_factor(200.0, R, CORE, 1.0, SLOWEST), 1.0, "outside: full speed")
	check_eq(MovementRules.haze_factor(80.0, R, CORE, 0.0, SLOWEST), 1.0, "no haze: full speed")
	check(is_equal_approx(MovementRules.haze_factor(CORE, R, CORE, 1.0, SLOWEST), SLOWEST), "at the player's edge: the deepest")
	var outer := MovementRules.haze_factor(120.0, R, CORE, 1.0, SLOWEST)
	var inner := MovementRules.haze_factor(60.0, R, CORE, 1.0, SLOWEST)
	check(outer > inner and inner > SLOWEST, "deeper is slower: %s > %s" % [outer, inner])
	check(MovementRules.haze_factor(CORE, R, CORE, 0.5, SLOWEST) > SLOWEST, "a half haze slows less")

func test_a_full_haze_gives_time_to_react() -> void:
	var start := Vector2.ZERO
	var target := Vector2(600, 0)
	var reach := 600.0 - CORE
	var plain := MovementRules.travel_time(start, Vector2.RIGHT, reach, 2400.0, [], R, CORE, SLOWEST)
	check(is_equal_approx(plain, reach / 2400.0), "no haze: distance / speed")
	var hazed := MovementRules.travel_time(start, Vector2.RIGHT, reach, 2400.0, [{"center": target, "strength": 1.0}], R, CORE, SLOWEST)
	check(hazed - plain > 0.2 and hazed - plain < 0.5, "a full haze adds about a reaction's worth: +%.2f s" % (hazed - plain))
	var aside := MovementRules.travel_time(start, Vector2.RIGHT, reach, 2400.0, [{"center": Vector2(300, 400), "strength": 1.0}], R, CORE, SLOWEST)
	check(is_equal_approx(aside, plain), "a haze off the path changes nothing")
	var both := MovementRules.travel_time(start, Vector2.RIGHT, reach, 2400.0,
		[{"center": target, "strength": 1.0}, {"center": start, "strength": 1.0}], R, CORE, SLOWEST)
	check(both > hazed + 0.1, "the shooter's own haze slows its shots too: +%.2f s" % (both - hazed))

func test_still_on_the_line() -> void:
	check(MovementRules.on_line(Vector2(400, 10), Vector2.ZERO, Vector2.RIGHT, 26.0), "on it")
	check(not MovementRules.on_line(Vector2(400, 60), Vector2.ZERO, Vector2.RIGHT, 26.0), "stepped off")
	check(not MovementRules.on_line(Vector2(-40, 0), Vector2.ZERO, Vector2.RIGHT, 26.0), "behind the shooter")

func test_a_haze_left_behind_fades() -> void:
	check_eq(MovementRules.haze_fade(1.0, 0.0, 0.2), 1.0, "as strong as it was the moment you move")
	check(is_equal_approx(MovementRules.haze_fade(1.0, 0.1, 0.2), 0.5), "halfway gone")
	check_eq(MovementRules.haze_fade(1.0, 0.3, 0.2), 0.0, "gone")
	check(is_equal_approx(MovementRules.haze_fade(0.4, 0.1, 0.2), 0.2), "a half-built haze fades from where it was")
