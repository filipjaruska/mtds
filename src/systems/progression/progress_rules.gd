extends RefCounted
class_name ProgressRules
## Level and XP math, color unlocks and profile stats.

## Event feats that give XP.
const BOSS := &"boss"
const TABLE := &"table"
const MAID := &"maid"

static func xp_to_next(spec: ProgressionSpec, level: int) -> int:
	return maxi(spec.first_level_xp + spec.level_step_xp * (level - 1), 1)

## Returns {level, into, needed}.
static func level_of(spec: ProgressionSpec, xp: int) -> Dictionary:
	var level := 1
	var left := maxi(xp, 0)
	while left >= xp_to_next(spec, level):
		left -= xp_to_next(spec, level)
		level += 1
	return {"level": level, "into": left, "needed": xp_to_next(spec, level)}

## XP for a match as [{what, xp}].
static func match_parts(spec: ProgressionSpec, minutes: float, kills: int, won: bool, feats: Dictionary) -> Array[Dictionary]:
	var parts: Array[Dictionary] = []
	_add(parts, "Played", spec.match_xp)
	_add(parts, "Time", int(round(maxf(minutes, 0.0) * spec.minute_xp)))
	_add(parts, "Kills", maxi(kills, 0) * spec.kill_xp)
	_add(parts, "Win", spec.win_xp if won else 0)
	_add(parts, "Boss", int(feats.get(BOSS, 0)) * spec.boss_xp)
	_add(parts, "Table", int(feats.get(TABLE, 0)) * spec.table_xp)
	_add(parts, "Maid", int(feats.get(MAID, 0)) * spec.maid_xp)
	return parts

static func _add(parts: Array[Dictionary], what: String, xp: int) -> void:
	if xp > 0:
		parts.append({"what": what, "xp": xp})

static func total(parts: Array) -> int:
	var sum := 0
	for part in parts:
		sum += int(part.xp)
	return sum

static func unlocked_between(spec: ProgressionSpec, from_level: int, to_level: int) -> Array[ColorUnlock]:
	var out: Array[ColorUnlock] = []
	for entry in spec.colors:
		if entry and entry.level > from_level and entry.level <= to_level:
			out.append(entry)
	return out

## The color itself if unlocked, otherwise the closest free color.
static func allowed_color(spec: ProgressionSpec, color: Color, level: int) -> Color:
	var best := Color.WHITE
	var best_distance := INF
	for entry in spec.colors:
		if entry == null:
			continue
		if entry.level <= level and _same(entry.color, color):
			return entry.color
		if entry.level <= 1:
			var distance := Vector3(entry.color.r - color.r, entry.color.g - color.g, entry.color.b - color.b).length()
			if distance < best_distance:
				best_distance = distance
				best = entry.color
	return best

static func _same(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.004 and absf(a.g - b.g) < 0.004 and absf(a.b - b.b) < 0.004

# --- Profile stats ------------------------------------------------------------

static func add_match(totals: Dictionary, entry: Dictionary) -> Dictionary:
	var out := totals.duplicate()
	var kills := int(entry.get("kills", 0))
	out.matches = int(out.get("matches", 0)) + 1
	out.wins = int(out.get("wins", 0)) + (1 if entry.get("outcome", "") == "win" or entry.get("result", "") == "Victory" else 0)
	out.kills = int(out.get("kills", 0)) + kills
	out.deaths = int(out.get("deaths", 0)) + int(entry.get("deaths", 0))
	out.damage = int(out.get("damage", 0)) + int(entry.get("damage", 0))
	out.seconds = int(out.get("seconds", 0)) + int(entry.get("seconds", 0))
	out.best_kills = maxi(int(out.get("best_kills", 0)), kills)
	return out

static func kd(kills: int, deaths: int) -> String:
	return "%.2f" % (float(kills) / float(maxi(deaths, 1)))

static func share(part: int, whole: int) -> String:
	return "–" if whole <= 0 else "%d%%" % roundi(100.0 * part / whole)

## "45s", "12m", "3h 05m"
static func duration(seconds: int) -> String:
	if seconds < 60:
		return "%ds" % maxi(seconds, 0)
	var minutes := floori(seconds / 60.0)
	if minutes < 60:
		return "%dm" % minutes
	return "%dh %02dm" % [floori(minutes / 60.0), minutes % 60]
