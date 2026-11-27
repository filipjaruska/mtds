extends RefCounted
class_name BossRules
## Boss rules: when he leaves his lair and who he shoots.

## BOUND: awake but held in his lair. ROAMING: hunting. DEAD: dropped his loot.
enum State { BOUND, ROAMING, DEAD }

## free_at < 0: never leaves the lair.
static func next_state(state: State, hp: float, now: int, free_at: int) -> State:
	if state == State.DEAD or hp <= 0.0:
		return State.DEAD
	if state == State.BOUND and free_at >= 0 and now >= free_at:
		return State.ROAMING
	return state

## Nearest visible candidate within `sight`, or 0.
## candidates: [{id: int, position: Vector2, visible: bool}]
static func pick_target(from: Vector2, candidates: Array, sight: float) -> int:
	var best := 0
	var best_distance := sight
	for candidate in candidates:
		if not candidate.visible:
			continue
		var distance: float = from.distance_to(candidate.position)
		if distance <= best_distance:
			best_distance = distance
			best = candidate.id
	return best

## Walks closer until `keep` away, then stands and shoots.
static func should_close_in(from: Vector2, target: Vector2, keep: float) -> bool:
	return from.distance_to(target) > keep
