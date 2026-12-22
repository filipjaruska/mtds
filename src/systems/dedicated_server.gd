extends Node
class_name DedicatedServer
## Headless server with no player of its own, controlled from its console.
##   godot --headless --path . -- --server --port=8080 --map=catacombs --mode=teams
## Options: --port=N, --map=NAME, --mode=deathmatch|teams, --min-players=N, --no-autostart
## With autostart, a match starts once enough players are in and all are ready.
## A match ends when the last player in it leaves.
## Type "help" in the console for the commands.

const LOBBY_SCENE := "res://src/ui/menus/lobby.tscn"
const MAPS_DIR := "res://src/scenes/maps/"
const DEFAULT_PORT := 8080
const COUNTDOWN_SECONDS := 5.0
## Headless Godot sleeps 6.9 ms between frames; players' updates are passed
## on once a frame, so a short sleep gets them to the others sooner.
const FRAME_SLEEP_USEC := 1000

var port := DEFAULT_PORT
var autostart := true
var min_players := 2

var _countdown_until := 0
var _input_thread: Thread
var _quitting := false

static func requested() -> bool:
	var args := OS.get_cmdline_user_args()
	return args.has("--server") or args.has("--dedicated")

static func launch(tree: SceneTree) -> void:
	var server := DedicatedServer.new()
	server.name = "DedicatedServer"
	tree.root.add_child.call_deferred(server)

static func parse_args(args: PackedStringArray) -> Dictionary:
	var out := {"port": DEFAULT_PORT, "map": "", "mode": "deathmatch", "min_players": 2, "autostart": true}
	for arg in args:
		if arg.begins_with("--port="):
			out.port = clampi(arg.trim_prefix("--port=").to_int(), 1, 65535)
		elif arg.begins_with("--map="):
			out.map = arg.trim_prefix("--map=")
		elif arg.begins_with("--mode="):
			out.mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--min-players="):
			out.min_players = maxi(arg.trim_prefix("--min-players=").to_int(), 1)
		elif arg == "--no-autostart":
			out.autostart = false
	return out

## "catacombs", "catacombs.tscn" or a res:// path -> the map's path, or "".
static func map_path(name: String) -> String:
	if name.begins_with("res://"):
		return name if ResourceLoader.exists(name) else ""
	var file := name if name.ends_with(".tscn") else name + ".tscn"
	return MAPS_DIR + file if ResourceLoader.exists(MAPS_DIR + file) else ""

func _ready() -> void:
	OS.low_processor_usage_mode_sleep_usec = FRAME_SLEEP_USEC
	var options := parse_args(OS.get_cmdline_user_args())
	port = options.port
	autostart = options.autostart
	min_players = options.min_players
	GameManager.dedicated_server = true
	GameManager.local_player_name = "Server"
	var maps := _maps()
	if maps.is_empty():
		_log("no maps in %s; quitting" % MAPS_DIR)
		get_tree().quit(1)
		return
	if not _listen(port):
		_log("could not listen on port %d (in use?); quitting" % port)
		get_tree().quit(1)
		return
	var first_map := map_path(options.map) if options.map != "" else maps[0]
	if first_map == "":
		_log("no map called %s; using %s" % [options.map, maps[0].get_file()])
		first_map = maps[0]
	GameManager.set_map(first_map)
	_set_mode(options.mode)
	multiplayer.peer_connected.connect(func(id: int) -> void: _log("player %d connected" % id))
	multiplayer.peer_disconnected.connect(_on_peer_left)
	get_tree().change_scene_to_file(LOBBY_SCENE)
	_log("listening on port %d, map %s, %s; type help for commands" % [port, GameManager.get_map().get_file().get_basename(), GameManager.get_game_type()])
	_log("players join at: " + ", ".join(addresses()))
	_input_thread = Thread.new()
	_input_thread.start(_read_console)

func _on_peer_left(id: int) -> void:
	_log("player %d left" % id)
	var lobby := _lobby()
	if not _in_match() or lobby == null or not is_instance_valid(lobby._active_map):
		return
	var in_match: Array[int] = []
	for child in lobby._active_map.get_children():
		if child.is_in_group("Player"):
			in_match.append(str(child.name).to_int())
	if not anyone_still_playing(in_match, multiplayer.get_peers(), id):
		_log("everyone left the match: ending it")
		GameManager.finish_match_now()

## `in_match`: ids with a player in the match; `left`: who just disconnected.
static func anyone_still_playing(in_match: Array[int], connected: PackedInt32Array, left: int) -> bool:
	for id in in_match:
		if id != left and connected.has(id):
			return true
	return false

## Addresses players can join at (IPv4, Tailscale marked).
static func addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for address in IP.get_local_addresses():
		if address.begins_with("127.") or address == "::1" or address.begins_with("fe80") or address.begins_with("169.254."):
			continue
		if ":" in address:
			continue # skip IPv6
		out.append(address + (" (Tailscale)" if is_tailscale(address) else ""))
	return out

## Tailscale uses 100.64.0.0/10.
static func is_tailscale(address: String) -> bool:
	var parts := address.split(".")
	return parts.size() == 4 and parts[0] == "100" and parts[1].to_int() >= 64 and parts[1].to_int() <= 127

## Opens the new port before closing the old one, so a failure keeps the server where it was.
func _listen(on_port: int) -> bool:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(on_port, GameManager.MAX_PLAYERS) != OK:
		return false
	peer.get_host().compress(ENetConnection.COMPRESS_RANGE_CODER)
	var old := multiplayer.multiplayer_peer
	if old is ENetMultiplayerPeer:
		old.close()
	multiplayer.multiplayer_peer = peer
	return true

func _maps() -> Array[String]:
	var out: Array[String] = []
	for file in ResourceLoader.list_directory(MAPS_DIR):
		if file.ends_with(".tscn"):
			out.append(MAPS_DIR + file)
	out.sort()
	return out

func _lobby() -> Node:
	return get_tree().get_first_node_in_group("Lobby")

func _in_match() -> bool:
	return GameManager.is_state(GameManager.GameState.PLAYING)

func _in_lobby() -> bool:
	return not _in_match() and not GameManager.is_state(GameManager.GameState.GAME_OVER)

# --- Autostart -------------------------------------------------------------------------

func _process(_delta: float) -> void:
	var lobby := _lobby()
	if lobby == null or not _in_lobby():
		_countdown_until = 0
		return
	if not autostart:
		_countdown_until = 0
		lobby.set_server_note("Dedicated server: the match starts when the server starts it.")
		return
	var ready := _everyone_ready()
	if not ready:
		if _countdown_until > 0:
			_log("countdown cancelled")
		_countdown_until = 0
		lobby.set_server_note("Dedicated server: the match starts when everyone is ready (at least %d)." % min_players)
		return
	var now := Time.get_ticks_msec()
	if _countdown_until == 0:
		_countdown_until = now + int(COUNTDOWN_SECONDS * 1000.0)
		_log("everyone is ready: starting in %d s" % int(COUNTDOWN_SECONDS))
		lobby.set_server_note("Everyone is ready: the match starts in a few seconds.")
	elif now >= _countdown_until:
		_countdown_until = 0
		start_match()

func _everyone_ready() -> bool:
	var lobby := _lobby()
	var players := GameManager.get_player_count()
	if lobby == null or players < min_players:
		return false
	for id in GameManager.players:
		if not lobby.player_ready_states.get(id, false):
			return false
	return true

# --- Commands ---------------------------------------------------------------------------

func start_match() -> void:
	var lobby := _lobby()
	if _in_match():
		_log("a match is already running")
	elif lobby == null:
		_log("the lobby is not up yet")
	elif GameManager.get_player_count() == 0:
		_log("nobody is connected")
	else:
		_log("starting %s (%s) with %d player(s)" % [GameManager.get_map().get_file().get_basename(), GameManager.get_game_type(), GameManager.get_player_count()])
		lobby._on_start_pressed()

func end_match() -> void:
	if not _in_match():
		_log("no match is running")
		return
	_log("ending the match")
	GameManager.finish_match_now()

func start_event() -> void:
	var director: EventDirector = null
	for node in get_tree().root.get_children():
		if node is GameMap and _in_match():
			director = node.get_node_or_null("Events") as EventDirector
	if director == null:
		_log("no match is running")
		return
	var started := director.start_next()
	_log("event: %s" % started if started != "" else "no event can start now")

## Returns false for unknown commands.
func run_command(line: String) -> bool:
	var parts := line.strip_edges().split(" ", false, 1)
	if parts.is_empty():
		return true
	var command := parts[0].to_lower()
	var arg := parts[1].strip_edges() if parts.size() > 1 else ""
	match command:
		"help":
			_log("commands: status, players, map NAME, mode deathmatch|teams, port N, start, end, event, kick ID, autostart on|off, minplayers N, quit")
			_log("maps: " + ", ".join(_maps().map(func(p): return p.get_file().get_basename())))
		"status":
			_log("port %d, %s, map %s, mode %s, %d player(s), autostart %s (min %d)" % [port,
				"in a match" if _in_match() else "in the lobby", GameManager.get_map().get_file().get_basename(),
				GameManager.get_game_type(), GameManager.get_player_count(), "on" if autostart else "off", min_players])
		"players":
			if GameManager.players.is_empty():
				_log("nobody is connected")
			var lobby := _lobby()
			for id in GameManager.players:
				var data: Dictionary = GameManager.players[id]
				var ready: bool = lobby.player_ready_states.get(id, false) if lobby else false
				_log("  %d  %s  team %d%s" % [id, data.get("name", "?"), GameManager.get_team(id), "  ready" if ready else ""])
		"map":
			var path := map_path(arg)
			if path == "":
				_log("no map called '%s'; maps: %s" % [arg, ", ".join(_maps().map(func(p): return p.get_file().get_basename()))])
			elif _in_match():
				_log("the map changes for the next match (end this one first)")
				GameManager.set_map(path)
				_broadcast()
			else:
				GameManager.set_map(path)
				_broadcast()
				_log("map: %s" % arg)
		"mode":
			if _in_match():
				_log("the mode can only change in the lobby")
			elif _set_mode(arg):
				_broadcast()
				_log("mode: %s" % GameManager.get_game_type())
			else:
				_log("modes: deathmatch, teams")
		"port":
			if _in_match():
				_log("the port can only change in the lobby")
			elif not arg.is_valid_int():
				_log("usage: port N")
			elif arg.to_int() == port:
				_log("already on port %d" % port)
			else:
				_log("moving to port %s: everyone connected is dropped" % arg)
				if _listen(arg.to_int()):
					port = arg.to_int()
					for id in GameManager.players.keys():
						GameManager.remove_player(id)
					get_tree().change_scene_to_file(LOBBY_SCENE)
				else:
					_log("could not listen on port %s; staying on %d" % [arg, port])
		"start":
			start_match()
		"end":
			end_match()
		"event":
			start_event()
		"kick":
			if not arg.is_valid_int() or not GameManager.players.has(arg.to_int()):
				_log("usage: kick ID (see players)")
			else:
				(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(arg.to_int())
				_log("kicked %s" % arg)
		"autostart":
			autostart = arg.to_lower() in ["on", "true", "1", "yes"]
			_log("autostart %s" % ("on" if autostart else "off"))
		"minplayers":
			min_players = maxi(arg.to_int(), 1)
			_log("min players %d" % min_players)
		"quit", "exit", "stop":
			_log("shutting down")
			_quitting = true
			get_tree().quit()
		_:
			_log("unknown command '%s' (help lists them)" % command)
			return false
	return true

func _set_mode(mode: String) -> bool:
	match mode.to_lower():
		"deathmatch", "dm", "ffa":
			GameManager.set_game_type(GameManager.GAME_TYPE_DEATHMATCH)
		"teams", "team", "tdm":
			GameManager.set_game_type(GameManager.GAME_TYPE_TEAMS)
		_:
			return false
	return true

func _broadcast() -> void:
	var lobby := _lobby()
	if lobby:
		lobby._broadcast_settings()
		lobby._sync_settings_ui()

func _log(text: String) -> void:
	print("[server] " + text)

# --- The console ---------------------------------------------------------------------------

func _read_console() -> void:
	while not _quitting:
		var line := OS.read_string_from_stdin(1024)
		if line.is_empty():
			OS.delay_msec(200) # no console or end of input
			continue
		for part in line.split("\n", false):
			run_command.call_deferred(part)

func _exit_tree() -> void:
	_quitting = true
	# give the console thread a moment to stop; don't wait on one blocked on input
	if _input_thread == null or not _input_thread.is_started():
		return
	var deadline := Time.get_ticks_msec() + 500
	while _input_thread.is_alive() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(20)
	if not _input_thread.is_alive():
		_input_thread.wait_to_finish()
