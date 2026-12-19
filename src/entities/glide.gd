extends RefCounted
class_name Glide
## Smooths something that moves in steps (network updates, physics ticks) by
## easing to each new step over the usual step interval. At most one step
## behind. Jumps over `snap` (respawn, teleport) are instant.

## A longer gap than this (s) means it stood still.
const LONGEST_STEP := 0.1
## How fast the step interval estimate adapts.
const LEARN := 0.25

var snap: float
var shown: Vector2
var _from: Vector2
var _to: Vector2
## Seconds since the last step, from the start of its frame.
var _since := 0.0
var _interval := 1.0 / 60.0

func _init(at: Vector2, snap_distance: float = 160.0) -> void:
	snap = snap_distance
	shown = at
	_from = at
	_to = at

func target() -> Vector2:
	return _to

func step(at: Vector2, delta: float) -> Vector2:
	if at != _to:
		if _since <= LONGEST_STEP:
			_interval = lerpf(_interval, maxf(_since, 0.001), LEARN)
		_from = at if at.distance_to(shown) > snap else shown
		_to = at
		_since = delta
	else:
		_since += delta
	shown = _from.lerp(_to, minf(_since / _interval, 1.0))
	return shown
