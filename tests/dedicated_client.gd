extends SceneTree
## Client side of the dedicated server test (tests/run.sh server). The server
## gets "end", "status" and "quit" piped into its console.
##   godot --headless --path . -s res://tests/dedicated_client.gd -- --port=N

var _failures: Array[String] = []
var _started := false
var _port := 18760
## --address=HOST: IP or host name.
var _address := "127.0.0.1"
## --late: join while the match is running (and wait for the next one).
var _late := false
var _errors := ErrorLog.new()

## Collects engine errors, to catch the match's network traffic reaching
## a late joiner who has no map ("Node not found").
class ErrorLog extends Logger:
	var _lock := Mutex.new()
	var _missing: Array[String] = []

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String,
			_editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var text := rationale if rationale != "" else code
		if text.contains("Node not found"):
			_lock.lock()
			_missing.append(text)
			_lock.unlock()

	func missing_nodes() -> Array[String]:
		_lock.lock()
		var out := _missing.duplicate()
		_lock.unlock()
		return out

func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--port="):
				_port = arg.trim_prefix("--port=").to_int()
			elif arg.begins_with("--address="):
				_address = arg.trim_prefix("--address=")
			elif arg == "--late":
				_late = true
		OS.add_logger(_errors)
		_run()
	return false

func check(condition: bool, message: String) -> void:
	print(("ok    " if condition else "FAIL  ") + message)
	if not condition:
		_failures.append(message)

func wait_until(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	return false

func _run() -> void:
	var gm = root.get_node("GameManager")
	var connected := false
	var deadline := Time.get_ticks_msec() + 20000
	while not connected and Time.get_ticks_msec() < deadline:
		var peer := ENetMultiplayerPeer.new()
		peer.create_client(_address, _port)
		peer.get_host().compress(ENetConnection.COMPRESS_RANGE_CODER) # as the game browser does
		root.multiplayer.multiplayer_peer = peer
		connected = await wait_until(func(): return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, 3.0)
		if not connected:
			peer.close()
	check(connected, "connected to the dedicated server")
	if not connected:
		_finish()
		return
	gm.local_player_name = "Late" if _late else "Client"
	change_scene_to_file("res://src/ui/menus/lobby.tscn")
	if _late:
		await _run_late(gm)
		return
	var me := root.multiplayer.get_unique_id()
	check(await wait_until(func(): return gm.players.has(me), 10.0), "registered in the server's lobby")
	check(not gm.players.has(1), "the server has no player of its own")
	var lobby = await _lobby()
	check(lobby != null and await wait_until(func(): return lobby._server_note.contains("everyone is ready"), 5.0), "the server says how the match starts: %s" % (lobby._server_note if lobby else ""))
	if lobby:
		lobby._on_ready_pressed()
	var map_ready := func(): return root.get_node_or_null("TestArena") != null and root.get_node("TestArena").has_node(str(me))
	check(await wait_until(map_ready, 15.0), "the match started on its own, with my player")
	var map = root.get_node_or_null("TestArena")
	if map:
		check(not map.has_node("1"), "no player for the server in the match")
	# The server's console says "end": results, then back to the lobby.
	check(await wait_until(func(): return lobby and (is_instance_valid(lobby._match_results_overlay) or root.get_node_or_null("TestArena") == null), 30.0), "the server ended the match: results")
	# The results stay until I press Continue: nobody else (the server) moves me.
	await create_timer(1.0).timeout
	check(lobby and is_instance_valid(lobby._match_results_overlay), "the results wait for me")
	if lobby and is_instance_valid(lobby._match_results_overlay):
		lobby._match_results_overlay.continue_button.pressed.emit()
	check(await wait_until(func(): return root.get_node_or_null("TestArena") == null, 5.0), "back in the lobby after Continue")
	# The server's console says "quit".
	check(await wait_until(func(): return current_scene != null and current_scene.scene_file_path.ends_with("main.tscn"), 30.0), "the server quit: back to the main menu")
	_finish()

## Late join: waits in the lobby for the next match.
func _run_late(gm) -> void:
	var me := root.multiplayer.get_unique_id()
	check(await wait_until(func(): return gm.players.has(me), 10.0), "late: registered in the lobby")
	var lobby = await _lobby()
	check(lobby != null and await wait_until(func(): return lobby._running_label.visible and lobby._running_label.text.contains("in progress"), 5.0),
		"late: told a match is in progress: %s" % (lobby._running_label.text if lobby else ""))
	check(root.get_node_or_null("TestArena") == null, "late: not dropped into the running match")
	# Meanwhile the server's console starts an event in the match.
	check(await wait_until(func(): return not lobby._running_label.visible, 40.0), "late: the line goes when everyone is back in the lobby")
	var missing := _errors.missing_nodes()
	check(missing.is_empty(), "late: none of the match's traffic reached me (%d 'Node not found', first: %s)"
		% [missing.size(), missing[0] if not missing.is_empty() else "-"])
	check(await wait_until(func(): return current_scene != null and current_scene.scene_file_path.ends_with("main.tscn"), 30.0), "late: the server quit: back to the main menu")
	_finish()

func _lobby() -> Node:
	await wait_until(func(): return get_first_node_in_group("Lobby") != null, 5.0)
	return get_first_node_in_group("Lobby")

func _finish() -> void:
	print("CLIENT: %d failures" % _failures.size())
	await create_timer(0.3).timeout
	quit(1 if not _failures.is_empty() else 0)
