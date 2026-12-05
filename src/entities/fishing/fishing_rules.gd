extends RefCounted
class_name FishingRules
## Fishing timing and catches.

enum Reel { EARLY, HOOKED, AWAY }

## Network leeway for the reel.
const LAG_SECONDS := 0.2

static func reel(now_msec: int, bite_msec: int, window: float) -> Reel:
	if now_msec < bite_msec:
		return Reel.EARLY
	if now_msec <= bite_msec + int((window + LAG_SECONDS) * 1000.0):
		return Reel.HOOKED
	return Reel.AWAY

static func catch_card(rng: RandomNumberGenerator, card_chance: float) -> bool:
	return rng.randf() < card_chance
