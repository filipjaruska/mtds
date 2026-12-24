extends RefCounted
class_name HitConfirms
## A bullet drawn hitting a player shows the hit (blood, sound) only when the
## host says it landed, so a hit you see is damage dealt: a dodge, or the
## host seeing the shot a little differently, shows no blood. Every peer keeps
## one (CombatServer.confirms). Keys: key(shooter, shot, pellet).

## A bullet that reached a player waits this long (s) for the host's word; no word = a miss.
const WAIT := 0.6
## The host's word for a bullet still on its way is kept this long (s).
const KEEP := 2.0

var _flying := {} # key -> until: drawn on its way to a player
var _landed := {} # key -> {at, dir, until}: reached the player, waiting for the word
var _said := {} # key -> {hit, until}: the word came before the bullet arrived

static func key(shooter_id: int, shot: int, pellet: int) -> String:
	return "%d:%d:%d" % [shooter_id, shot, pellet]

## A bullet drawn hitting a player is on its way.
func expect(bullet: String, now: float) -> void:
	_flying[bullet] = now + KEEP

## It reached the player. Returns the host's word (true = hit) if it came already, null to wait.
func arrived(bullet: String, at: Vector2, dir: Vector2, now: float) -> Variant:
	_flying.erase(bullet)
	if _said.has(bullet):
		var hit: bool = _said[bullet].hit
		_said.erase(bullet)
		return hit
	_landed[bullet] = {"at": at, "dir": dir, "until": now + WAIT}
	return null

## The host's word. Returns where to show a hit now ({at, dir}), or {} for nothing.
## `at`: where the host saw it land, for a hit this peer drew differently (or not at all).
func confirm(bullet: String, hit: bool, at: Vector2, now: float) -> Dictionary:
	if _landed.has(bullet):
		var waiting: Dictionary = _landed[bullet]
		_landed.erase(bullet)
		return {"at": waiting.at, "dir": waiting.dir} if hit else {}
	if _flying.has(bullet):
		_said[bullet] = {"hit": hit, "until": now + KEEP}
		return {}
	return {"at": at, "dir": Vector2.ZERO} if hit else {}

## Forgets what's past its time (a landed bullet with no word stays a miss).
func expire(now: float) -> void:
	for table: Dictionary in [_flying, _said, _landed]:
		for bullet in table.keys():
			var until: float = table[bullet] if table[bullet] is float else table[bullet].until
			if now > until:
				table.erase(bullet)

func waiting_count() -> int:
	return _flying.size() + _landed.size() + _said.size()
