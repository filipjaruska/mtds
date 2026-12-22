extends RefCounted
class_name NetMotion
## One player's recent path, stamped with the match clock (NetClock).
## Other players are drawn along it a little in the past, so an update that
## arrives late doesn't stop them; the host rewinds hitboxes along it to check
## shots against what the shooter saw (Rewind).

## Seconds of path kept (more than Rewind.MAX_BACK).
const KEEP := 1.0
## When updates are late it keeps going the same way this long (s), then waits.
const MAX_GUESS := 0.05
## A wrong guess is eased out over about this long (s).
const SETTLE := 0.05
## Steps longer than this (s) mean it stood still or paused.
const LONGEST_STEP := 0.1

## Farther than this between two updates is a teleport (respawn, swap): no gliding across.
var snap: float
var _times := PackedFloat64Array()
var _points := PackedVector2Array()
var _turns := PackedFloat32Array()
var _shown := Vector2.INF
var _shown_at := 0.0
var _correction := Vector2.ZERO
var _fresh := false

func _init(snap_distance: float = 160.0) -> void:
	snap = snap_distance

func is_empty() -> bool:
	return _times.is_empty()

func latest_time() -> float:
	return _times[-1] if not _times.is_empty() else -INF

## Adds where it was at `time`. Returns false for an older update than the last.
## A big step back means the clock was reset (a new match clock): starts over.
func add(time: float, point: Vector2, turn: float) -> bool:
	if not _times.is_empty() and time <= _times[-1]:
		if _times[-1] - time < 0.5:
			return false
		_times.clear()
		_points.clear()
		_turns.clear()
	_times.append(time)
	_points.append(point)
	_turns.append(turn)
	var old := 0
	while old < _times.size() - 2 and _times[old + 1] < time - KEEP:
		old += 1
	if old > 0:
		_times = _times.slice(old)
		_points = _points.slice(old)
		_turns = _turns.slice(old)
	_fresh = true
	return true

## Where it was at `time`: between the updates around it, or a short guess past the last.
func position_at(time: float) -> Vector2:
	var n := _times.size()
	if n == 0:
		return Vector2.ZERO
	if time <= _times[0]:
		return _points[0]
	if time >= _times[n - 1]:
		if n < 2:
			return _points[n - 1]
		var step := _times[n - 1] - _times[n - 2]
		var moved := _points[n - 1] - _points[n - 2]
		if step <= 0.0 or step > LONGEST_STEP or moved.length() > snap:
			return _points[n - 1]
		return _points[n - 1] + moved / step * minf(time - _times[n - 1], MAX_GUESS)
	var i := _before(time)
	var a := _points[i]
	var b := _points[i + 1]
	if a.distance_to(b) > snap:
		return a
	return a.lerp(b, (time - _times[i]) / (_times[i + 1] - _times[i]))

## Aim at `time` (no guessing past the last update).
func turn_at(time: float) -> float:
	var n := _times.size()
	if n == 0:
		return 0.0
	if time <= _times[0]:
		return _turns[0]
	if time >= _times[n - 1]:
		return _turns[n - 1]
	var i := _before(time)
	return lerp_angle(_turns[i], _turns[i + 1], (time - _times[i]) / (_times[i + 1] - _times[i]))

## Where to draw it this frame: position_at(time), with a wrong guess eased
## out instead of jumping when the real update arrives.
func draw(time: float, delta: float) -> Vector2:
	var target := position_at(time)
	if not _shown.is_finite():
		_shown = target
		_shown_at = time
		_fresh = false
		return target
	if _fresh:
		# What we drew last frame vs. where it really was then.
		_correction = _shown - position_at(_shown_at)
		_fresh = false
		if _correction.length() > snap:
			_correction = Vector2.ZERO
	_correction *= exp(-delta / SETTLE)
	_shown = target + _correction
	_shown_at = time
	return _shown

## Index of the last update at or before `time` (time is inside the path).
func _before(time: float) -> int:
	var lo := 0
	var hi := _times.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if _times[mid] <= time:
			lo = mid
		else:
			hi = mid
	return lo
