extends Node
class_name DevQuickStart
## Editor only: F5 skips the menus and goes straight into the debug map.
## With several run instances the first one hosts and the rest join.
## Turn it off with the project setting dev/quick_start = false.

const DEV_PORT := 18080
const DEBUG_MAP := "res://src/scenes/debug.tscn"
const LOBBY_SCENE := "res://src/ui/menus/lobby.tscn"
## Wait after the last join before (re)starting.
const SETTLE_SECONDS := 2.5

var _start_timer: Timer
var _started_once := false

static func enabled() -> bool:
	return OS.has_feature("editor") \
		and bool(ProjectSettings.get_setting("dev/quick_start", true)) \
		and not OS.get_cmdline_user_args().has("--menu")

static func launch(tree: SceneTree) -> void:
	var boot := DevQuickStart.new()
	boot.name = "DevQuickStart"
	tree.root.add_child.call_deferred(boot)

func _ready() -> void:
	_start_timer = Timer.new()
	_start_timer.one_shot = true
	_start_timer.timeout.connect(_start_debug_match)
	add_child(_start_timer)
	# first instance hosts, the others find the port taken and join
	# (checked quietly first, a failed ENet host logs an error)
	var peer := ENetMultiplayerPeer.new()
	if _port_free(DEV_PORT) and peer.create_server(DEV_PORT, GameManager.MAX_PLAYERS - 1) == OK:
		_host(peer)
	else:
		_join()

static func _port_free(port: int) -> bool:
	var probe := PacketPeerUDP.new()
	var free := probe.bind(port) == OK
	probe.close()
	return free

func _host(peer: ENetMultiplayerPeer) -> void:
	peer.get_host().compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = peer
	GameManager.local_player_name = "Dev Host"
	print("[dev] hosting the debug match on port %d" % DEV_PORT)
	multiplayer.peer_connected.connect(func(_id: int) -> void:
		if not _started_once or GameManager.is_state(GameManager.GameState.PLAYING):
			_start_timer.start(SETTLE_SECONDS))
	get_tree().change_scene_to_file(LOBBY_SCENE)
	_start_timer.start(SETTLE_SECONDS)

func _join() -> void:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client("127.0.0.1", DEV_PORT) != OK:
		push_error("DevQuickStart: could not join the dev host on port %d" % DEV_PORT)
		get_tree().change_scene_to_file("res://src/ui/menus/main.tscn")
		return
	peer.get_host().compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = peer
	multiplayer.connected_to_server.connect(func() -> void:
		GameManager.local_player_name = "Dev %d" % multiplayer.get_unique_id()
		print("[dev] joined the dev host as %s" % GameManager.local_player_name)
		EventManager.connected_to_host.emit()
		get_tree().change_scene_to_file(LOBBY_SCENE), CONNECT_ONE_SHOT)

## Starts the debug map, or restarts the running match so new players get in.
func _start_debug_match() -> void:
	var lobby := get_tree().get_first_node_in_group("Lobby")
	if lobby == null:
		_start_timer.start(0.5)
		return
	if not _started_once:
		_started_once = true
		GameManager.set_map(DEBUG_MAP)
	elif not GameManager.is_state(GameManager.GameState.PLAYING):
		return
	var map := GameManager.get_map()
	print("[dev] starting %s with %d player(s)" % [map.get_file(), GameManager.get_player_count()])
	lobby._broadcast_settings()
	lobby.start_game.rpc(map, randi())
