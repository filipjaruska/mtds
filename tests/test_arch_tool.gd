extends "res://tests/test_case.gd"
## git tool (tools/arch): it reads the code the way it really connects.

const Index := preload("res://tools/arch/arch_index.gd")

var idx

func _index():
	if idx == null:
		idx = Index.new()
		idx.build()
	return idx

func _steps(spec: String) -> Array:
	var found: Array = _index().find(spec)
	check_eq(found.size(), 1, spec + " found once")
	return found[0].steps if not found.is_empty() else []

func test_a_flow_through_an_rpc() -> void:
	var lock = _index().find("RoomGameEvent._lock")[0]
	var gate := _steps("RoomGameEvent._lock").filter(func(s): return s.name == "set_gate_open")
	check(not gate.is_empty() and gate[0].kind == "rpc", "the doors shut over the network")
	var targets: Array = _index().targets(lock, gate[0])
	check(targets.size() == 1 and targets[0].key() == "GameMap.set_gate_open", "and it is GameMap's: %s" % [targets.map(func(t): return t.key())])
	check_eq(targets[0].rpc, "authority", "only the host may send it")

func test_signals_and_listeners() -> void:
	var handlers: Array = _index().handlers_of("health_changed", "EventManager")
	check(handlers.any(func(h): return h.ends_with("._on_health_updated")), "the player UI listens to health_changed: %s" % [handlers])

func test_a_call_through_a_chain() -> void:
	var pick := _steps("RoamingNpcEvent.request_pick").filter(func(s): return s.name == "grant_card")
	check(not pick.is_empty(), "Shady Fella gives the card")
	if not pick.is_empty():
		var targets: Array = _index().targets(_index().find("RoamingNpcEvent.request_pick")[0], pick[0])
		check(targets.size() == 1 and targets[0].key() == "PowerupManager.grant_card", "through player.get_node(...): %s" % [targets.map(func(t): return t.key())])

func test_engine_calls_are_not_the_games() -> void:
	var f = _index().find("RoomGameEvent.players_inside")[0]
	for step in f.steps:
		for t in _index().targets(f, step):
			check(t.key() != "CardView.is_empty", "an array's is_empty is not CardView's")

func test_scene_connections() -> void:
	check(_index().scene_links.any(func(l): return l.scene == "lobby.tscn" and l.handler.ends_with("._on_start_pressed")), "the lobby's Start button")
