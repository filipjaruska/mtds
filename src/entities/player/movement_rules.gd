extends RefCounted
class_name MovementRules
## Movement math, pure (PlayerController uses it, tests check it).
##   Walk   control: starts and stops at once.
##   Crouch information: see more, move slower.
##   Dash   reposition: a burst along the movement keys.

## Ramps from `base` to `top` over `ramp` seconds of walking.
static func walk_speed(base: float, top: float, walked: float, ramp: float) -> float:
	if ramp <= 0.0:
		return top
	return lerpf(base, top, clampf(walked / ramp, 0.0, 1.0))

## Full length even on a half-tilted stick. No keys held: toward the aim.
static func dash_direction(move: Vector2, aim: Vector2) -> Vector2:
	if move.length() > 0.1:
		return move.normalized()
	return aim.normalized() if aim.length() > 0.0 else Vector2.RIGHT
