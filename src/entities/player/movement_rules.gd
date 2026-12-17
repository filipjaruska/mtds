extends RefCounted
class_name MovementRules
## Movement math, pure (PlayerController uses it, tests check it).
##   Walk   control: starts and stops at once.
##   Crouch information: see more, move slower.
##   Dash   reposition: a burst along the movement keys.
##   Slide  dash + Ctrl: carry on, slowing down, on a committed line, with the
##          crouch's wide view and no firing slowdown; it ends in a crouch.
##   Haze   slowing down: bullets crossing it slow down (everyone's Superhot).

## Ramps from `base` to `top` over `ramp` seconds of walking.
static func walk_speed(base: float, top: float, walked: float, ramp: float) -> float:
	if ramp <= 0.0:
		return top
	return lerpf(base, top, clampf(walked / ramp, 0.0, 1.0))

## Eases from `start` to 0 over `seconds`.
static func slide_speed(start: float, elapsed: float, seconds: float) -> float:
	if seconds <= 0.0:
		return 0.0
	var left := clampf(1.0 - elapsed / seconds, 0.0, 1.0)
	return start * left * left

## Speed rises instantly, falls by half every `ebb` seconds.
static func haze_momentum(momentum: float, speed: float, delta: float, ebb: float) -> float:
	return maxf(momentum * pow(0.5, delta / maxf(ebb, 0.001)), speed)

## A haze's strength (0..1) at `momentum`: none at `walk` speed or faster,
## growing as the player slows, most near a stop; crouched it reaches 1,
## standing `standing`.
static func haze_strength(momentum: float, walk: float, crouched: bool, standing: float) -> float:
	var calm := clampf(1.0 - momentum / maxf(walk, 1.0), 0.0, 1.0)
	return calm * calm * (1.0 if crouched else standing)

## Strength of a left-behind haze, gone after `fade`.
static func haze_fade(from: float, since: float, fade: float) -> float:
	if fade <= 0.0:
		return 0.0
	return maxf(from * (1.0 - since / fade), 0.0)

## Bullet speed factor (1 = full) at `dist`: full outside `radius`, slowest at `core`.
static func haze_factor(dist: float, radius: float, core: float, strength: float, slowest: float) -> float:
	if strength <= 0.0 or dist >= radius:
		return 1.0
	var x := clampf((dist - core) / maxf(radius - core, 1.0), 0.0, 1.0)
	# Added time scales linearly with strength.
	var deepest := 1.0 / (1.0 + strength * (1.0 / maxf(slowest, 0.001) - 1.0))
	return lerpf(deepest, 1.0, x * x)

## Overlapping hazes multiply.
static func slow_at(point: Vector2, hazes: Array, radius: float, core: float, slowest: float) -> float:
	var factor := 1.0
	for h in hazes:
		factor *= haze_factor(point.distance_to(h.center), radius, core, h.strength, slowest)
	return factor

## Travel time through hazes. Without hazes: distance / speed.
static func travel_time(start: Vector2, dir: Vector2, distance: float, speed: float, hazes: Array,
		radius: float, core: float, slowest: float) -> float:
	speed = maxf(speed, 1.0)
	var near: Array = []
	for h in hazes:
		var t := clampf((h.center - start).dot(dir), 0.0, distance)
		if (start + dir * t).distance_to(h.center) < radius:
			near.append(h)
	if near.is_empty() or distance <= 0.0:
		return distance / speed
	const STEPS := 96
	var step := distance / STEPS
	var time := 0.0
	for i in range(STEPS):
		var at := start + dir * (step * (i + 0.5))
		time += step / (speed * slow_at(at, near, radius, core, slowest))
	return time

## Only movement after `due` (unslowed arrival time) counts as dodging.
static func dodge_point(fired_at: Vector2, at_due: Vector2, now: Vector2) -> Vector2:
	return fired_at + (now - at_due)

## Off the line by more than `reach`, and farther than when fired.
static func stepped_off(fired_at: Vector2, stood: Vector2, start: Vector2, dir: Vector2, reach: float) -> bool:
	if not on_line(stood, start, dir, reach):
		return off_line(stood, start, dir) > off_line(fired_at, start, dir)
	return false

static func off_line(point: Vector2, start: Vector2, dir: Vector2) -> float:
	return (start + dir * maxf((point - start).dot(dir), 0.0)).distance_to(point)

static func on_line(point: Vector2, start: Vector2, dir: Vector2, reach: float) -> bool:
	var t := (point - start).dot(dir)
	if t < 0.0:
		return false
	return (start + dir * t).distance_to(point) <= reach

## Full length even on a half-tilted stick. No keys held: toward the aim.
static func dash_direction(move: Vector2, aim: Vector2) -> Vector2:
	if move.length() > 0.1:
		return move.normalized()
	return aim.normalized() if aim.length() > 0.0 else Vector2.RIGHT
