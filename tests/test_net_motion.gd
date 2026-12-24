extends "res://tests/test_case.gd"
## NetMotion and NetClock: other players drawn a little in the past along
## their stamped path, and the delay chosen from the updates that arrive.

const SPEED := 200.0

func test_between_updates_it_is_where_it_was() -> void:
	var m := NetMotion.new()
	m.add(1.0, Vector2(0, 0), 0.0)
	m.add(1.1, Vector2(20, 0), PI / 2.0)
	check_eq(m.position_at(1.05).x, 10.0, "halfway")
	check_eq(m.position_at(0.5).x, 0.0, "before the first update: the first")
	check_eq(m.turn_at(1.05), PI / 4.0, "aim halfway")

func test_late_updates_are_guessed_briefly() -> void:
	var m := NetMotion.new()
	m.add(1.0, Vector2(0, 0), 0.0)
	m.add(1.01, Vector2(2, 0), 0.0)
	check_eq(m.position_at(1.03).x, 6.0, "keeps going the same way")
	var far := 2.0 + SPEED * NetMotion.MAX_GUESS
	check_eq(m.position_at(5.0).x, far, "then waits (%.0f px at most)" % far)

func test_a_teleport_is_not_glided_across() -> void:
	var m := NetMotion.new()
	m.add(1.0, Vector2(0, 0), 0.0)
	m.add(1.01, Vector2(1000, 0), 0.0)
	check_eq(m.position_at(1.005).x, 0.0, "stays until the jump")
	check_eq(m.position_at(1.02).x, 1000.0, "then is there, no guessing past a jump")

func test_old_and_repeated_updates_are_ignored() -> void:
	var m := NetMotion.new()
	check(m.add(1.0, Vector2(0, 0), 0.0), "first")
	check(not m.add(1.0, Vector2(5, 0), 0.0), "same time")
	check(not m.add(0.9, Vector2(5, 0), 0.0), "older")
	check(m.add(-50.0, Vector2(7, 0), 0.0), "a new match clock starts over")
	check_eq(m.position_at(-50.0).x, 7.0, "path restarted")

func test_keeps_one_second() -> void:
	var m := NetMotion.new()
	for i in range(300):
		m.add(i * 0.01, Vector2(i, 0), 0.0)
	check_eq(m.position_at(0.0).x, 199.0, "older than %.0f s is dropped" % NetMotion.KEEP)

func test_a_wrong_guess_eases_out() -> void:
	var m := NetMotion.new()
	m.add(1.0, Vector2(0, 0), 0.0)
	m.add(1.01, Vector2(2, 0), 0.0)
	var t := 1.0
	var dt := 1.0 / 144.0
	var shown := Vector2.ZERO
	while t < 1.04: # past the last update: guessing it keeps walking right
		t += dt
		shown = m.draw(t, dt)
	# It had stopped at 1.01.
	m.add(1.05, Vector2(2, 0), 0.0)
	var jump := absf(m.draw(t + dt, dt).x - shown.x)
	check(jump < 2.0, "no jump back when the truth arrives (moved %.1f px)" % jump)
	for i in range(60):
		t += dt
		shown = m.draw(t, dt)
	check(absf(shown.x - 2.0) < 0.1, "settles where it really is (%.2f)" % shown.x)

## A player walking right, updates sent every `send` s and arriving `late(i)`
## s after; drawn every `frame` s at `delay` behind. Returns frames that stood still.
func _stalls(send: float, frame: float, delay: float, late: Callable) -> int:
	var m := NetMotion.new()
	var arrivals: Array = []
	var i := 0
	while i * send < 3.0:
		arrivals.append([i * send + late.call(i), i * send])
		i += 1
	arrivals.sort_custom(func(a, b): return a[0] < b[0])
	var next := 0
	var last := m.draw(0.0, frame)
	var still := 0
	var t := 0.0
	while t < 3.0:
		t += frame
		while next < arrivals.size() and arrivals[next][0] <= t:
			m.add(arrivals[next][1], Vector2(arrivals[next][1] * SPEED, 0), 0.0)
			next += 1
		var shown := m.draw(t - delay, frame)
		if t > 0.5 and shown.x - last.x < SPEED * frame * 0.25:
			still += 1
		last = shown
	return still

func test_late_updates_dont_stop_it() -> void:
	# Every 20th update 30 ms late, the rest 5-15 ms: the old Glide stood still on these.
	var late := func(i: int) -> float: return 0.03 if i % 20 == 0 else 0.005 + (i % 7) * 0.0015
	var still := _stalls(1.0 / 60.0, 1.0 / 144.0, 0.035, late)
	check(still == 0, "drawn 35 ms back it never stands still (%d frames)" % still)
	still = _stalls(1.0 / 60.0, 1.0 / 144.0, 0.02, late)
	check(still < 10, "a smaller delay guesses through the late ones (%d frames still)" % still)

func test_clock_takes_the_quickest_ping() -> void:
	var pings := [[0.050, 3.0], [0.012, 2.5], [0.030, 2.8]]
	check_eq(NetClock.best_offset(pings), 2.5)

func test_delay_covers_most_updates() -> void:
	var needs: Array = []
	for i in range(100):
		needs.append(0.01 + i * 0.0001)
	needs[50] = 0.2 # one very late update doesn't decide the delay
	var delay := NetClock.quantile(needs, NetClock.COVER)
	check(delay > 0.018 and delay < 0.021, "95%% of updates covered: %.4f" % delay)

func test_shots_are_checked_at_most_a_quarter_second_back() -> void:
	check_eq(Rewind.time_for(9.9, 10.0), 9.9, "where the shooter saw them")
	check_eq(Rewind.time_for(5.0, 10.0), 10.0 - Rewind.MAX_BACK, "a very slow connection gets %.2f s" % Rewind.MAX_BACK)
	check_eq(Rewind.time_for(10.5, 10.0), 10.0, "never ahead of now")
	check_eq(Rewind.time_for(-1.0, 10.0), 10.0, "no time sent: now")

func test_a_shot_fired_before_dying_still_lands() -> void:
	check(CombatServer.fired_in_time(true, -INF, -1.0, 10.0), "alive: always")
	check(CombatServer.fired_in_time(false, 10.0, 9.98, 10.05), "fired 20 ms before dying, arrived after: a trade")
	check(not CombatServer.fired_in_time(false, 10.0, 10.01, 10.05), "fired after dying: no")
	check(not CombatServer.fired_in_time(false, 10.0, 9.9, 10.0 + Rewind.MAX_BACK + 0.01), "arrived too long after: no")
	check(not CombatServer.fired_in_time(false, 10.0, -1.0, 10.01), "no trigger time sent: no")

func test_a_bullet_shows_a_hit_only_when_the_host_says_so() -> void:
	var c := HitConfirms.new()
	var a := HitConfirms.key(5, 1, 0)
	c.expect(a, 0.0)
	check(c.arrived(a, Vector2(10, 0), Vector2.RIGHT, 0.2) == null, "reached the player: waits for the word")
	check_eq(c.confirm(a, true, Vector2(99, 0), 0.23), {"at": Vector2(10, 0), "dir": Vector2.RIGHT}, "landed: blood where it was drawn")
	var b := HitConfirms.key(5, 2, 0)
	c.expect(b, 0.0)
	c.arrived(b, Vector2.ZERO, Vector2.RIGHT, 0.2)
	check(c.confirm(b, false, Vector2.ZERO, 0.22).is_empty(), "dodged: nothing")
	var early := HitConfirms.key(5, 3, 0)
	c.expect(early, 0.0)
	c.confirm(early, true, Vector2.ZERO, 0.05)
	check(c.arrived(early, Vector2.ZERO, Vector2.RIGHT, 0.1) == true, "the word came first: shown on arrival")
	check_eq(c.confirm(HitConfirms.key(5, 4, 0), true, Vector2(7, 7), 0.3).get("at"), Vector2(7, 7),
		"drawn missing here but it landed: shown where the host saw it")
	var lost := HitConfirms.key(5, 5, 0)
	c.expect(lost, 0.0)
	c.arrived(lost, Vector2.ZERO, Vector2.RIGHT, 0.2)
	c.expire(0.2 + HitConfirms.WAIT + 0.01)
	check(c.confirm(lost, true, Vector2(1, 1), 1.0).get("at") == Vector2(1, 1), "a word too late shows at the host's spot")
	c.expire(10.0)
	check_eq(c.waiting_count(), 0, "nothing kept")

func test_shots_start_where_the_shooter_stood() -> void:
	check_eq(CombatServer.shooter_spot(Vector2(130, 0), Vector2(100, 0), 150.0), Vector2(130, 0), "its own spot (the host's view trails)")
	check_eq(CombatServer.shooter_spot(Vector2(400, 0), Vector2(100, 0), 150.0), Vector2(100, 0), "too far from the host's view: the host's")
	check_eq(CombatServer.shooter_spot(Vector2.INF, Vector2(100, 0), 150.0), Vector2(100, 0), "not sent: the host's")
