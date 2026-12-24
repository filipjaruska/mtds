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

func test_walking_on_after_a_dash_carries_speed() -> void:
	check_eq(MovementRules.carry_speed(220.0, 330.0, 0.0, 0.6), 330.0, "right after the dash: the carry's top")
	var mid := MovementRules.carry_speed(220.0, 330.0, 0.3, 0.6)
	check(mid > 220.0 and mid < 330.0, "easing down (%s)" % mid)
	check_eq(MovementRules.carry_speed(220.0, 330.0, 0.6, 0.6), 220.0, "back to walking")
	check(MovementRules.keeps_carry(Vector2.RIGHT, Vector2.RIGHT, 45.0), "same way: kept")
	check(MovementRules.keeps_carry(Vector2.RIGHT, Vector2(1, 1), 45.0), "45 degrees off: kept")
	check(not MovementRules.keeps_carry(Vector2.RIGHT, Vector2(1, 2), 45.0), "further: lost")
	check(not MovementRules.keeps_carry(Vector2.RIGHT, Vector2.ZERO, 45.0), "stopped: lost")

func test_the_slide_eases_out() -> void:
	check_eq(MovementRules.slide_speed(800.0, 0.0, 0.8), 800.0, "starts at the dash speed")
	var mid := MovementRules.slide_speed(800.0, 0.4, 0.8)
	check(mid < 800.0 and mid > 0.0, "slows down: %s" % mid)
	check(MovementRules.slide_speed(800.0, 0.2, 0.8) > mid, "steadily")
	check_eq(MovementRules.slide_speed(800.0, 0.8, 0.8), 0.0, "stops at the end")
	check_eq(MovementRules.slide_speed(800.0, 5.0, 0.8), 0.0, "and stays stopped")

# The haze (defaults from game_rules: radius 220, core = hitbox 26, slowest 5%).
const R := 220.0
const CORE := 26.0
const SLOWEST := 0.05

func test_the_haze_comes_from_slowing_down() -> void:
	check(is_equal_approx(MovementRules.haze_strength(200.0, 200.0, 330.0, false, 0.7, 0.15), 0.15), "walking: a little")
	check(is_equal_approx(MovementRules.haze_strength(250.0, 200.0, 330.0, false, 0.7, 0.15), 0.15), "walking fast: still a little")
	check_eq(MovementRules.haze_strength(800.0, 200.0, 330.0, true, 0.7, 0.15), 0.0, "dashing: none, even crouched")
	var crouch_walk := MovementRules.haze_strength(100.0, 200.0, 330.0, true, 0.7, 0.15)
	check(crouch_walk > 0.15 and crouch_walk < 0.5, "crouch-walking: some (%s)" % crouch_walk)
	check(is_equal_approx(MovementRules.haze_strength(0.0, 200.0, 330.0, false, 0.7, 0.15), 0.7), "standing still: most")
	check_eq(MovementRules.haze_strength(0.0, 200.0, 330.0, true, 0.7, 0.15), 1.0, "crouched and still: full")

func test_momentum_lifts_at_once_and_ebbs() -> void:
	check_eq(MovementRules.haze_momentum(0.0, 200.0, 0.016, 0.1), 200.0, "moving lifts it at once")
	check(is_equal_approx(MovementRules.haze_momentum(200.0, 0.0, 0.1, 0.1), 100.0), "stopping: half gone after one ebb")
	var after_step := 200.0
	var after_dash := 800.0
	for i in range(20): # 0.32 s
		after_step = MovementRules.haze_momentum(after_step, 0.0, 0.016, 0.1)
		after_dash = MovementRules.haze_momentum(after_dash, 0.0, 0.016, 0.1)
	check(after_step < 25.0, "a step ebbs in about 0.3 s (%s)" % after_step)
	check(after_dash > after_step * 3.0, "a dash takes longer (%s)" % after_dash)

func test_bullets_slow_more_the_deeper_they_get() -> void:
	check_eq(MovementRules.haze_factor(230.0, R, CORE, 1.0, SLOWEST), 1.0, "outside: full speed")
	check_eq(MovementRules.haze_factor(80.0, R, CORE, 0.0, SLOWEST), 1.0, "no haze: full speed")
	check(is_equal_approx(MovementRules.haze_factor(CORE, R, CORE, 1.0, SLOWEST), SLOWEST), "at the player's edge: the deepest")
	var outer := MovementRules.haze_factor(170.0, R, CORE, 1.0, SLOWEST)
	var inner := MovementRules.haze_factor(60.0, R, CORE, 1.0, SLOWEST)
	check(outer > inner and inner > SLOWEST, "deeper is slower: %s > %s" % [outer, inner])
	check(MovementRules.haze_factor(CORE, R, CORE, 0.5, SLOWEST) > SLOWEST, "a half haze slows less")
	var full_wait := 1.0 / MovementRules.haze_factor(CORE, R, CORE, 1.0, SLOWEST) - 1.0
	var half_wait := 1.0 / MovementRules.haze_factor(CORE, R, CORE, 0.5, SLOWEST) - 1.0
	check(is_equal_approx(half_wait * 2.0, full_wait), "half the haze, half the wait")

func test_a_full_haze_gives_time_to_react() -> void:
	var start := Vector2.ZERO
	var target := Vector2(600, 0)
	var reach := 600.0 - CORE
	var plain := MovementRules.travel_time(start, Vector2.RIGHT, reach, 2400.0, [], R, CORE, SLOWEST)
	check(is_equal_approx(plain, reach / 2400.0), "no haze: distance / speed")
	var hazed := MovementRules.travel_time(start, Vector2.RIGHT, reach, 2400.0, [{"center": target, "strength": 1.0}], R, CORE, SLOWEST)
	check(hazed - plain > 0.35 and hazed - plain < 0.8, "a full haze adds about two reactions' worth: +%.2f s" % (hazed - plain))
	var aside := MovementRules.travel_time(start, Vector2.RIGHT, reach, 2400.0, [{"center": Vector2(300, 400), "strength": 1.0}], R, CORE, SLOWEST)
	check(is_equal_approx(aside, plain), "a haze off the path changes nothing")

func test_still_on_the_line() -> void:
	check(MovementRules.on_line(Vector2(400, 10), Vector2.ZERO, Vector2.RIGHT, 26.0), "on it")
	check(not MovementRules.on_line(Vector2(400, 60), Vector2.ZERO, Vector2.RIGHT, 26.0), "stepped off")
	check(not MovementRules.on_line(Vector2(-40, 0), Vector2.ZERO, Vector2.RIGHT, 26.0), "behind the shooter")

func test_only_moving_in_the_extra_time_dodges() -> void:
	var fired_at := Vector2(400, 0)
	var on_time := MovementRules.dodge_point(fired_at, Vector2(400, 50), Vector2(400, 50))
	check(not MovementRules.stepped_off(fired_at, on_time, Vector2.ZERO, Vector2.RIGHT, 26.0), "moved before it would have landed: still hit")
	var late := MovementRules.dodge_point(fired_at, Vector2(400, 50), Vector2(400, 110))
	check(MovementRules.stepped_off(fired_at, late, Vector2.ZERO, Vector2.RIGHT, 26.0), "moved in the extra time: off the line")
	var grazed := Vector2(400, 22)
	check(not MovementRules.stepped_off(grazed, grazed, Vector2.ZERO, Vector2.RIGHT, 18.0), "a graze that didn't move still lands")

func test_a_haze_left_behind_fades() -> void:
	check_eq(MovementRules.haze_fade(1.0, 0.0, 0.2), 1.0, "as strong as it was the moment you move")
	check(is_equal_approx(MovementRules.haze_fade(1.0, 0.1, 0.2), 0.5), "halfway gone")
	check_eq(MovementRules.haze_fade(1.0, 0.3, 0.2), 0.0, "gone")
	check(is_equal_approx(MovementRules.haze_fade(0.4, 0.1, 0.2), 0.2), "a half-built haze fades from where it was")

func test_a_slowed_shot_that_touches_the_body_lands() -> void:
	var start := Vector2.ZERO
	var spot := Vector2(300, 0)
	var lands := func(at_due: Vector2, now: Vector2) -> bool:
		return MovementRules.slowed_shot_lands(spot, at_due, now, start, Vector2.RIGHT, 26.0)
	check(lands.call(spot, spot), "stood still: hit")
	check(lands.call(spot, spot + Vector2(0, 22)), "the bullet still touches the body: hit")
	check(not lands.call(spot, spot + Vector2(0, 40)), "stepped clear of it: dodged")
	check(lands.call(spot + Vector2(0, 30), spot), "moved off and back onto the line: hit")
	check(lands.call(spot + Vector2(0, 30), spot + Vector2(0, 45)), "only moving after it was due counts as dodging")
