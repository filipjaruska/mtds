extends Node2D
class_name EventDirector
## Runs a map's events. The host picks when each starts and spawns it on every peer.
## Big events take the big-event slots, small ones follow their own timing but
## wait while a big event is going.
## Debug builds: F9 on the host starts the next event.

var specs: Array[EventSpec] = []
var active: Array[GameEvent] = []
## The next event, shown under the clock. -1 = none.
var next_index := -1
var next_is_alternative := false
var next_at_msec := 0
var next_wait := 0.0

# Host only.
var _next_start: Array[float] = [] # match seconds
var _runs: Array[int] = []
var _use_alt: Array[bool] = []
var _count := 0
var _rng := RandomNumberGenerator.new()
var _announced := [-1, -1.0, false]
const RULES: GameRules = preload("res://src/game_rules.tres")

func _ready() -> void:
	if not multiplayer.is_server():
		return
	_rng.randomize()
	var big: Array[int] = []
	for i in range(specs.size()):
		if specs[i].size == EventSpec.Size.BIG:
			big.append(i)
	var big_at := EventSchedule.big_starts(big.size(), RULES.big_event_marks,
		GameManager.get_match_duration(), RULES.big_event_jitter_seconds, _rng)
	for spec in specs:
		_next_start.append(_rng.randf_range(spec.first_after_min, maxf(spec.first_after_min, spec.first_after_max)))
		_runs.append(0)
		_use_alt.append(EventSchedule.pick_alternative(spec, _rng))
	for k in range(big.size()):
		_next_start[big[k]] = big_at[k]
	if OS.is_debug_build() and not specs.is_empty():
		var plan: Array = []
		for i in range(specs.size()):
			var at := _next_start[i]
			@warning_ignore("integer_division")
			plan.append("%s %s" % [_spec_for(i, _use_alt[i]).display_name, "not this match" if at == INF else "%d:%02d" % [int(at) / 60, int(at) % 60]])
		print("[events] %s" % ", ".join(plan))

func _elapsed() -> float:
	return GameManager.get_match_duration() - GameManager.match_time_remaining

func _process(_delta: float) -> void:
	if not multiplayer.is_server() or specs.is_empty():
		return
	if not GameManager.is_state(GameManager.GameState.PLAYING) or GameManager.tutorial_mode:
		return
	var now := _elapsed()
	var held := active.any(func(e): return is_instance_valid(e) and e.holds_small_events())
	for i in range(specs.size()):
		if held and specs[i].size == EventSpec.Size.SMALL:
			continue
		if now >= _next_start[i] and _can_run(i):
			if _rng.randf() < specs[i].chance:
				start_now(i, _use_alt[i])
			_next_start[i] = now + _wait(specs[i])
			_use_alt[i] = EventSchedule.pick_alternative(specs[i], _rng)
	_announce_next(now)

func _can_run(index: int) -> bool:
	var spec := specs[index]
	if _runs_out(index):
		return false
	return active.filter(func(e): return e.spec == spec or (spec.alternative and e.spec == spec.alternative)).size() < spec.max_active

func _spec_for(index: int, alternative: bool) -> EventSpec:
	var spec := specs[index]
	return spec.alternative if alternative and spec.alternative else spec

func next_spec() -> EventSpec:
	if next_index < 0 or next_index >= specs.size():
		return null
	return _spec_for(next_index, next_is_alternative)

func _runs_out(index: int) -> bool:
	var spec := specs[index]
	var most := 1 if spec.size == EventSpec.Size.BIG else spec.max_runs
	return most > 0 and _runs[index] >= most

func _wait(spec: EventSpec) -> float:
	if spec.size == EventSpec.Size.BIG:
		return INF
	return _rng.randf_range(spec.every_min, maxf(spec.every_min, spec.every_max))

## Host: tells everyone what's next whenever it changes.
func _announce_next(now: float) -> void:
	var best := -1
	var best_at := INF
	for i in range(specs.size()):
		if _runs_out(i):
			continue
		if _next_start[i] < best_at:
			best_at = _next_start[i]
			best = i
	var seconds := maxf(best_at - now, 0.0) if best >= 0 else 0.0
	var alt := best >= 0 and _use_alt[best]
	if best != _announced[0] or alt != _announced[2] or absf((now + seconds) - _announced[1]) > 0.5:
		_announced = [best, now + seconds, alt]
		_sync_next.rpc(best, seconds, alt)

@rpc("authority", "call_local", "reliable")
func _sync_next(index: int, seconds: float, alternative: bool) -> void:
	next_index = index
	next_is_alternative = alternative
	next_wait = seconds
	next_at_msec = Time.get_ticks_msec() + int(seconds * 1000.0)

## Host: starts an event right away.
func start_now(index: int, alternative: bool = false) -> void:
	if not multiplayer.is_server() or index < 0 or index >= specs.size():
		return
	_count += 1
	_runs[index] += 1
	_start.rpc(index, _count, alternative)

@rpc("authority", "call_local", "reliable")
func _start(index: int, number: int, alternative: bool) -> void:
	if index < 0 or index >= specs.size():
		return
	var spec := _spec_for(index, alternative)
	if spec.scene == null:
		return
	var event: GameEvent = spec.scene.instantiate()
	event.name = "Event_%d" % number
	event.spec = spec
	event.map = get_parent() as GameMap
	active.append(event)
	add_child(event)
	EventManager.game_event_started.emit(event)

func end_event(event: GameEvent) -> void:
	if multiplayer.is_server() and is_instance_valid(event):
		_end.rpc(event.name)

@rpc("authority", "call_local", "reliable")
func _end(event_name: String) -> void:
	var event := get_node_or_null(event_name) as GameEvent
	if event == null:
		return
	active.erase(event)
	EventManager.game_event_ended.emit(event)
	event.queue_free()

## Host: starts the next event now (F9, the server's "event" command).
## Returns its name, or "" when none can start.
func start_next() -> String:
	if not multiplayer.is_server() or specs.is_empty():
		return ""
	var index := next_index if next_index >= 0 else 0
	if not _can_run(index):
		return ""
	var spec := _spec_for(index, _use_alt[index])
	start_now(index, _use_alt[index])
	_use_alt[index] = EventSchedule.pick_alternative(specs[index], _rng)
	return spec.display_name

func _unhandled_input(event: InputEvent) -> void:
	if OS.is_debug_build() and multiplayer.is_server() and event is InputEventKey \
			and event.pressed and not event.echo and event.keycode == KEY_F9:
		start_next()
