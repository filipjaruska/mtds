extends RefCounted
class_name PlayerNames
## Cleans up player names. The host runs every name through this.

const MAX_LENGTH := 20
const FALLBACK := "Player"

## Strips control characters and extra spaces and caps the length.
static func clean(name: String) -> String:
	var cleaned := ChatRules.sanitize(name).strip_edges().left(MAX_LENGTH).strip_edges()
	return cleaned if not cleaned.is_empty() else FALLBACK

## Adds a number if the name is taken ("Alex" -> "Alex 2").
static func unique(name: String, taken: Array) -> String:
	var base := clean(name)
	var lowered := taken.map(func(n): return str(n).to_lower())
	if not lowered.has(base.to_lower()):
		return base
	for number in range(2, 100):
		var suffix := " %d" % number
		var candidate := base.left(MAX_LENGTH - suffix.length()).strip_edges() + suffix
		if not lowered.has(candidate.to_lower()):
			return candidate
	return base
