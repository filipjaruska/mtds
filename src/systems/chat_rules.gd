extends RefCounted
class_name ChatRules
## Chat helpers: text cleanup, spam limit, typing timing, message queue.

const RULES: GameRules = preload("res://src/game_rules.tres")

static var MAX_LENGTH: int = RULES.chat_max_length
static var RATE_COUNT: int = RULES.chat_rate_count
static var RATE_WINDOW_MSEC: int = int(RULES.chat_rate_window_seconds * 1000.0)
static var CHARS_PER_SECOND: float = RULES.chat_chars_per_second
static var HOLD_BASE: float = RULES.chat_hold_seconds
static var HOLD_PER_CHAR: float = RULES.chat_hold_per_char
static var FADE_SECONDS: float = RULES.chat_fade_seconds
static var MAX_QUEUED: int = RULES.chat_max_queued

## One line of printable text, trimmed to MAX_LENGTH.
static func sanitize(text: String) -> String:
	var out := ""
	var last_space := true
	for i in range(text.length()):
		var code := text.unicode_at(i)
		var is_space := code == 32 or code == 9 or code == 10 or code == 13
		if is_space:
			if not last_space:
				out += " "
			last_space = true
			continue
		if code < 32 or code == 127:
			continue
		out += char(code)
		last_space = false
	return out.strip_edges().left(MAX_LENGTH).strip_edges()

## Spam limit. Returns {allowed, recent}.
static func rate_ok(recent: Array, now: int) -> Dictionary:
	var kept: Array = recent.filter(func(t): return now - int(t) < RATE_WINDOW_MSEC)
	if kept.size() >= RATE_COUNT:
		return {"allowed": false, "recent": kept}
	kept.append(now)
	return {"allowed": true, "recent": kept}

static func reveal_seconds(text: String) -> float:
	return text.length() / CHARS_PER_SECOND

static func hold_seconds(text: String) -> float:
	return HOLD_BASE + HOLD_PER_CHAR * text.length()

## Queues a message, dropping the oldest when full.
static func enqueue(queue: Array, text: String) -> Array:
	var next := queue.duplicate()
	next.append(text)
	while next.size() > MAX_QUEUED:
		next.pop_front()
	return next

## Which side of the clock each player's icon goes. Teams: Red left, Blue right.
static func bar_sides(players: Dictionary, team_mode: bool) -> Dictionary:
	var ids := players.keys()
	ids.sort()
	var left: Array[int] = []
	var right: Array[int] = []
	for i in range(ids.size()):
		var id: int = ids[i]
		var goes_left := TeamRules.team_of(players, id) == 0 if team_mode else i % 2 == 0
		if goes_left:
			left.append(id)
		else:
			right.append(id)
	return {"left": left, "right": right}
