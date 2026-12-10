extends "res://tests/test_case.gd"
## The maid (MaidEvent): the fight in her pocket dimension, her walk round the
## portal and who may step in.

const State := MaidRules.State
# MaidEvent's default fight numbers.
const PUSH := 0.035
const GRACE := 0.4
const PULL := 0.18
const RAMP := 0.005
const SECONDS := 8.0 # MaidEvent.fight_seconds

## Plays a whole fight at `clicks_per_second`; returns [result, seconds].
func _fight(clicks_per_second: float) -> Array:
	var meter := MaidRules.START
	var elapsed := 0.0
	var owed := 0.0
	var delta := 1.0 / 60.0
	while true:
		elapsed += delta
		owed += clicks_per_second * delta
		var clicks := floori(owed)
		owed -= clicks
		meter = MaidRules.fight_step(meter, clicks, elapsed, delta, PUSH, GRACE, PULL, RAMP)
		var result := MaidRules.fight_result(meter, elapsed, SECONDS)
		if result != MaidRules.GOING:
			return [result, elapsed]
	return []

func test_clicks_fill_the_meter_and_she_empties_it() -> void:
	var up := MaidRules.fight_step(0.5, 2, 2.0, 0.1, PUSH, GRACE, PULL, RAMP)
	check(up > 0.5, "clicks push it up: %s" % up)
	var down := MaidRules.fight_step(0.5, 0, 2.0, 0.1, PUSH, GRACE, PULL, RAMP)
	check(down < 0.5, "she pulls it down: %s" % down)
	check_eq(MaidRules.fight_step(0.5, 0, 0.3, 0.1, PUSH, GRACE, PULL, RAMP), 0.5, "not during the grace at the start")
	check(MaidRules.pull_at(6.0, GRACE, PULL, RAMP) > MaidRules.pull_at(2.0, GRACE, PULL, RAMP), "she pulls harder as it goes on")
	check_eq(MaidRules.fight_step(0.98, 5, 2.0, 0.1, PUSH, GRACE, PULL, RAMP), 1.0, "never past full")
	check_eq(MaidRules.fight_step(0.01, 0, 2.0, 0.5, PUSH, GRACE, PULL, RAMP), 0.0, "never below empty")

func test_how_a_fight_ends() -> void:
	check_eq(MaidRules.fight_result(1.0, 2.0, SECONDS), MaidRules.WIN, "full: the player wins")
	check_eq(MaidRules.fight_result(0.0, 2.0, SECONDS), MaidRules.LOSE, "empty: she wins")
	check_eq(MaidRules.fight_result(0.7, SECONDS, SECONDS), MaidRules.LOSE, "out of time: she wins")
	check_eq(MaidRules.fight_result(0.7, 2.0, SECONDS), MaidRules.GOING)

func test_fast_clicking_wins_slow_clicking_loses() -> void:
	check_eq(_fight(0.0)[0], MaidRules.LOSE, "no clicks: lost")
	check(_fight(0.0)[1] < 4.0, "and quickly: %s s" % _fight(0.0)[1])
	check_eq(_fight(7.0)[0], MaidRules.LOSE, "7 clicks a second is not enough")
	check_eq(_fight(8.0)[0], MaidRules.WIN, "8 clicks a second just breaks free")
	check(_fight(8.0)[1] > 4.0, "but it takes a while: %s s" % _fight(8.0)[1])
	check_eq(_fight(10.0)[0], MaidRules.WIN, "10 a second wins")
	check(_fight(10.0)[1] > 2.0 and _fight(10.0)[1] < 4.0, "in about 3 s: %s s" % _fight(10.0)[1])
	check(_fight(15.0)[1] > 1.0, "even the click cap takes over a second: %s s" % _fight(15.0)[1])

func test_clicks_are_capped() -> void:
	check_eq(MaidRules.allowed_clicks(5, 0, 0.0, 15.0), 2, "a couple at once at the very start")
	check_eq(MaidRules.allowed_clicks(5, 0, 1.0, 15.0), 5, "a second in, five fit")
	check_eq(MaidRules.allowed_clicks(100, 0, 1.0, 15.0), 17, "no more than 15 a second (+2)")
	check_eq(MaidRules.allowed_clicks(10, 17, 1.0, 15.0), 0, "the budget is spent")
	check_eq(MaidRules.allowed_clicks(-3, 0, 1.0, 15.0), 0, "never negative")

func test_she_walks_round_the_portal() -> void:
	var center := Vector2(100, 50)
	for angle in [0.0, 1.0, 2.5, 4.0]:
		check(is_equal_approx(MaidRules.orbit_point(center, 90.0, angle).distance_to(center), 90.0), "on the circle at %s" % angle)

func test_who_may_step_in() -> void:
	check(MaidRules.can_enter(State.CIRCLING, 0, true, false), "a player in play, while she waits")
	check(not MaidRules.can_enter(State.CIRCLING, 7, true, false), "one fighter only")
	check(not MaidRules.can_enter(State.FIGHT, 0, true, false), "not during a fight")
	check(not MaidRules.can_enter(State.FLEEING, 0, true, false), "not once she runs")
	check(not MaidRules.can_enter(State.CIRCLING, 0, false, false), "not dead or already pocketed")
	check(not MaidRules.can_enter(State.CIRCLING, 0, true, true), "not from a no-fighting zone")
