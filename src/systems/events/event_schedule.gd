extends RefCounted
class_name EventSchedule
## When a match's events happen.
## Big events (bosses, room games) start around fixed points of the match
## (GameRules.big_event_marks) in random order. Small events use their own timing.

## Should this turn use the spec's alternative event?
static func pick_alternative(spec: EventSpec, rng: RandomNumberGenerator) -> bool:
	return spec.alternative != null and spec.alternative.scene != null and rng.randf() < spec.alternative_chance

## Start times for `count` big events. One that gets no slot gets INF and is skipped.
static func big_starts(count: int, marks: Array, duration: float, jitter: float, rng: RandomNumberGenerator) -> Array[float]:
	var order: Array = range(marks.size())
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	var picked: Array = range(count)
	for i in range(picked.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = picked[i]
		picked[i] = picked[j]
		picked[j] = tmp
	var out: Array[float] = []
	out.resize(count)
	out.fill(INF)
	for k in range(mini(count, order.size())):
		var at := float(marks[order[k]]) * duration + rng.randf_range(-jitter, jitter)
		out[picked[k]] = clampf(at, 0.0, duration)
	return out
