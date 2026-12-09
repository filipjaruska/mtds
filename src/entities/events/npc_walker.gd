extends RefCounted
class_name NpcWalker
## Host-side NPC pathing on the map's walk grid: wander(), approach(), flee().
## Repaths when stuck. With `area` set it stays inside it.

## Rest between wander spots, msec.
const REST_MIN_MSEC := 700
const REST_MAX_MSEC := 2000
## Stuck after barely moving this long.
const STUCK_SECONDS := 0.6
## How often approach() repaths.
const REPATH_MSEC := 500

var body: CharacterBody2D
var map: GameMap
var rng: RandomNumberGenerator
## Global coordinates. Empty = anywhere.
var area := Rect2()

var _path := PackedVector2Array()
var _rest_until := 0
var _repath_at := 0
var _stuck := 0.0

func _init(npc_body: CharacterBody2D, on_map: GameMap, random: RandomNumberGenerator) -> void:
	body = npc_body
	map = on_map
	rng = random

## The spot farthest from players, out of a few random ones.
static func spot_away_from_players(on_map: GameMap, random: RandomNumberGenerator) -> Vector2:
	var fallback := _fallback_spot(on_map)
	var best := fallback
	var best_gap := -1.0
	for attempt in range(8):
		var spot := on_map.random_walkable_point(random, fallback)
		var gap := INF
		for player in on_map.get_tree().get_nodes_in_group("Player"):
			gap = minf(gap, spot.distance_to(player.global_position))
		if gap > best_gap:
			best_gap = gap
			best = spot
	return best

## No walk grid: next to the first spawn point.
static func _fallback_spot(on_map: GameMap) -> Vector2:
	var spawns := on_map.spawn_points()
	return (on_map._map_point(spawns[0]) + Vector2(200, 0)) if not spawns.is_empty() else Vector2.ZERO

func stop() -> void:
	_path = PackedVector2Array()
	body.velocity = Vector2.ZERO

func is_walking() -> bool:
	return not _path.is_empty()

func random_spot() -> Vector2:
	if not area.has_area():
		return map.random_walkable_point(rng, body.position)
	var inside := area.grow(-MapRoom.TILE)
	for attempt in range(30):
		var spot := map.random_walkable_point(rng, body.position)
		if inside.has_point(spot):
			return spot
	return body.position

func wander(delta: float, speed: float) -> void:
	if _path.is_empty():
		var now := Time.get_ticks_msec()
		if now < _rest_until:
			return
		_path = map.find_path(body.position, random_spot())
		_rest_until = now + rng.randi_range(REST_MIN_MSEC, REST_MAX_MSEC)
		return
	_step(delta, speed)

## Until within `keep` of `target`.
func approach(target: Vector2, keep: float, delta: float, speed: float) -> void:
	if body.position.distance_to(target) <= keep:
		stop()
		return
	var now := Time.get_ticks_msec()
	if _path.is_empty() or now >= _repath_at:
		_path = map.find_path(body.position, target)
		_repath_at = now + REPATH_MSEC
	if not _path.is_empty():
		_step(delta, speed)

func flee(danger: Vector2, delta: float, speed: float) -> void:
	if _path.is_empty():
		var best := body.position
		var best_distance := -1.0
		for i in range(6):
			var spot := random_spot()
			var distance := spot.distance_to(danger)
			if distance > best_distance:
				best_distance = distance
				best = spot
		_path = map.find_path(body.position, best)
		if _path.is_empty():
			return
	_step(delta, speed)

func keep_inside() -> void:
	if not area.has_area():
		return
	var inside := area.grow(-40.0)
	if not inside.has_point(body.global_position):
		body.global_position = body.global_position.clamp(inside.position, inside.end)
		_path = PackedVector2Array()

func _step(delta: float, speed: float) -> void:
	var next := _path[0]
	var step := next - body.position
	if step.length() <= speed * delta:
		body.position = next
		_path.remove_at(0)
		if _path.is_empty():
			_rest_until = Time.get_ticks_msec() + rng.randi_range(REST_MIN_MSEC, REST_MAX_MSEC)
		return
	body.velocity = step.normalized() * speed
	body.move_and_slide()
	# Stuck on something not in the walk grid.
	_stuck = _stuck + delta if body.get_real_velocity().length() < speed * 0.2 else 0.0
	if _stuck > STUCK_SECONDS:
		_stuck = 0.0
		_path = PackedVector2Array()
	keep_inside()
