extends RefCounted
class_name MovementRules
## Movement math for PlayerController.
##   Walk: instant start/stop. Crouch: see more, move slower.
##   Dash: a burst; walking on the same way keeps some speed.
##   Slide: dash + Ctrl, slows down on a fixed line, ends crouched.
##   Haze: slows bullets around players who slow down.

## Ramps from `base` to `top` over `ramp` seconds of walking.
static func walk_speed(base: float, top: float, walked: float, ramp: float) -> float:
	if ramp <= 0.0:
		return top
	return lerpf(base, top, clampf(walked / ramp, 0.0, 1.0))

## After a dash: eases from `top` down to `walk`.
static func carry_speed(walk: float, top: float, elapsed: float, seconds: float) -> float:
	if seconds <= 0.0:
		return walk
	var left := clampf(1.0 - elapsed / seconds, 0.0, 1.0)
	return lerpf(walk, top, left * left)

## Still walking within `max_degrees` of the dash direction?
static func keeps_carry(dash_dir: Vector2, move: Vector2, max_degrees: float) -> bool:
	if move.length() < 0.1 or dash_dir == Vector2.ZERO:
		return false
	return move.normalized().dot(dash_dir.normalized()) >= cos(deg_to_rad(max_degrees)) - 0.0001

## Eases from `start` to 0 over `seconds`.
static func slide_speed(start: float, elapsed: float, seconds: float) -> float:
	if seconds <= 0.0:
		return 0.0
	var left := clampf(1.0 - elapsed / seconds, 0.0, 1.0)
	return start * left * left

## Speed rises instantly, falls by half every `ebb` seconds.
static func haze_momentum(momentum: float, speed: float, delta: float, ebb: float) -> float:
	return maxf(momentum * pow(0.5, delta / maxf(ebb, 0.001)), speed)

## 0 above `fast`, `moving` at walk speed, up to 1 crouched (`standing` when standing).
static func haze_strength(momentum: float, walk: float, fast: float, crouched: bool, standing: float, moving: float) -> float:
	if momentum > fast:
		return 0.0
	var calm := clampf(1.0 - momentum / maxf(walk, 1.0), 0.0, 1.0)
	return lerpf(moving, 1.0 if crouched else standing, calm * calm)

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

## Whether a haze-slowed shot lands: it touches the body where it stands `now`,
## or the player didn't step off the line after `due`.
static func slowed_shot_lands(fired_at: Vector2, at_due: Vector2, now: Vector2, start: Vector2, dir: Vector2, reach: float) -> bool:
	return on_line(now, start, dir, reach) or not stepped_off(fired_at, dodge_point(fired_at, at_due, now), start, dir, reach)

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
