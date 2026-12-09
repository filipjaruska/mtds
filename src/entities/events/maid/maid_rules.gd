extends RefCounted
class_name MaidRules
## Maid event rules. The fight is a tug of war on a 0-1 meter: clicks push it
## up, she pulls it down harder over time. Full = player wins.

enum State {
	## Circling her portal, inviting players in.
	CIRCLING,
	## Someone is in her pocket dimension; she is in there too.
	FIGHT,
	## Shot: running off, the portal closing.
	FLEEING,
	## Done (a fight is over, or nobody came): walking off.
	LEAVING,
}

const LOSE := -1
const GOING := 0
const WIN := 1
const START := 0.5

## Meter per second.
static func pull_at(elapsed: float, grace: float, pull_per_second: float, pull_ramp: float) -> float:
	if elapsed < grace:
		return 0.0
	return pull_per_second + pull_ramp * (elapsed - grace)

static func fight_step(meter: float, clicks: int, elapsed: float, delta: float, push_per_click: float,
		grace: float, pull_per_second: float, pull_ramp: float) -> float:
	var pull := pull_at(elapsed, grace, pull_per_second, pull_ramp)
	return clampf(meter + clicks * push_per_click - pull * delta, 0.0, 1.0)

## WIN, LOSE or GOING.
static func fight_result(meter: float, elapsed: float, fight_seconds: float) -> int:
	if meter >= 1.0:
		return WIN
	if meter <= 0.0 or elapsed >= fight_seconds:
		return LOSE
	return GOING

## Caps clicks to max_per_second over the whole fight (anti-autoclicker).
static func allowed_clicks(sent: int, accepted: int, elapsed: float, max_per_second: float) -> int:
	var budget := ceili(elapsed * max_per_second) + 2
	return clampi(sent, 0, maxi(budget - accepted, 0))

static func orbit_point(center: Vector2, radius: float, angle: float) -> Vector2:
	return center + Vector2.RIGHT.rotated(angle) * radius

static func can_enter(state: State, fighter: int, in_play: bool, in_peace_zone: bool) -> bool:
	return state == State.CIRCLING and fighter == 0 and in_play and not in_peace_zone
