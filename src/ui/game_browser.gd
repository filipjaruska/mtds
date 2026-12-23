extends Control
## Play screen: host, or join by address. The list holds the local server and
## every server joined before (GameSettings.servers): click fills the address,
## double-click joins, Delete forgets a saved one.

const GAMES := [
	{"name": "Local Server", "address": "localhost", "port": 8080},
]

@export var default_port: int = 8080
## ENet's own timeout is about 30 s.
@export var connection_timeout: float = 5.0

var peer: ENetMultiplayerPeer
var _connection_timer: Timer
## What was typed, saved once the connection works.
var _joining_address := ""
var _joining_port := 0
var _address_before := ""

@onready var _name_shown: Label = %NameShown
@onready var address_input: LineEdit = %AddressInput
@onready var port_input: LineEdit = %PortInput
@onready var join_button: Button = %JoinButton
@onready var host_button: Button = %HostButton
@onready var game_list: ItemList = %GameList
@onready var refresh_button: Button = %RefreshButton
@onready var status_label: Label = %StatusLabel
@onready var nav_bar: MenuNavBar = $MenuNavBar

func _ready() -> void:
	_connection_timer = Timer.new()
	_connection_timer.one_shot = true
	_connection_timer.timeout.connect(_on_connection_timeout)
	add_child(_connection_timer)

	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)

	join_button.pressed.connect(_join_game)
	host_button.pressed.connect(_host_game)
	refresh_button.pressed.connect(_populate_game_list)
	game_list.item_selected.connect(_on_game_selected)
	game_list.item_activated.connect(_on_game_activated)
	game_list.gui_input.connect(_on_game_list_input)
	address_input.text_changed.connect(_on_address_changed)

	_name_shown.text = GameSettings.player_name
	if GameSettings.last_address != "":
		address_input.text = GameSettings.last_address
		port_input.text = str(GameSettings.last_port)
	_address_before = address_input.text
	_show_status("")
	_populate_game_list()

func _join_game() -> void:
	_split_typed_address()
	var address := address_input.text.strip_edges()
	_joining_address = address
	if address.to_lower() == "localhost":
		address = "127.0.0.1"
	if address.is_empty():
		_show_status("Enter the host's address first.", true)
		return
	# Resolve names first so a bad name gets a clear message.
	if not address.is_valid_ip_address():
		var found := IP.resolve_hostname(address, IP.TYPE_ANY)
		if found.is_empty():
			_show_status("Couldn't find '%s'. Check the name, or use the host's IP address (on Tailscale its 100.x.y.z one)." % address, true)
			return
		address = found
	var port := _port()
	_joining_port = port
	peer = ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		_fail("Couldn't start connecting to %s:%d (%s)." % [address, port, error_string(error)])
		return
	peer.get_host().compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.set_multiplayer_peer(peer)
	_set_ui_enabled(false)
	_show_status("Connecting to %s:%d..." % [address, port])
	_connection_timer.start(connection_timeout)

func _host_game() -> void:
	var player_name := GameSettings.player_name
	var port := _port()
	peer = ENetMultiplayerPeer.new()
	# ENet counts clients only, the host is the extra player.
	var error := peer.create_server(port, GameManager.MAX_PLAYERS - 1)
	if error != OK:
		var reason := "the port is probably in use" if error == ERR_CANT_CREATE else error_string(error)
		_show_status("Couldn't host on port %d: %s." % [port, reason], true)
		return
	if peer.get_host():
		peer.get_host().compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.set_multiplayer_peer(peer)
	GameManager.local_player_name = player_name
	get_tree().change_scene_to_file("res://src/ui/menus/lobby.tscn")

func _on_connected_to_server() -> void:
	_connection_timer.stop()
	GameSettings.remember_server(_joining_address, _joining_port)
	EventManager.connected_to_host.emit()
	GameManager.local_player_name = GameSettings.player_name
	get_tree().change_scene_to_file("res://src/ui/menus/lobby.tscn")

func _on_connection_failed() -> void:
	_connection_timer.stop()
	_fail("Couldn't reach the host. Check the address and port, and that the game is hosted.")

func _on_connection_timeout() -> void:
	_fail("No answer from the host after %d s." % int(connection_timeout))

func _fail(message: String) -> void:
	multiplayer.multiplayer_peer = null
	EventManager.connection_failed.emit()
	_set_ui_enabled(true)
	_show_status(message, true)

func _show_status(message: String, is_error: bool = false) -> void:
	status_label.text = message
	status_label.visible = message != ""
	status_label.add_theme_color_override("font_color", UiPalette.BAD.lightened(0.25) if is_error else UiPalette.TEXT_DIM)

func _port() -> int:
	var text := port_input.text.strip_edges()
	return text.to_int() if text.is_valid_int() else default_port

func _set_ui_enabled(enabled: bool) -> void:
	address_input.editable = enabled
	port_input.editable = enabled
	join_button.disabled = not enabled
	host_button.disabled = not enabled
	refresh_button.disabled = not enabled
	nav_bar.set_navigation_enabled(enabled)
	game_list.set_deferred("disabled", not enabled)

func _populate_game_list() -> void:
	game_list.clear()
	for game in list_entries(GAMES, GameSettings.servers):
		var index := game_list.add_item(game.label)
		game_list.set_item_metadata(index, game)
		if game.saved:
			game_list.set_item_tooltip(index, "Del: forget")

func _on_game_selected(index: int) -> void:
	var game: Dictionary = game_list.get_item_metadata(index)
	address_input.text = game.address
	port_input.text = str(game.port)
	_address_before = address_input.text

func _on_game_activated(index: int) -> void:
	_on_game_selected(index)
	_join_game()

func _on_game_list_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and event.keycode == KEY_DELETE):
		return
	for index in game_list.get_selected_items():
		var game: Dictionary = game_list.get_item_metadata(index)
		if game.saved:
			GameSettings.forget_server(game.entry)
	_populate_game_list()

## A pasted "address:port" goes into both fields. Typing waits for Join, so
## the port isn't split off halfway.
func _on_address_changed(text: String) -> void:
	# Ctrl+V (even over a longer selection), or several characters at once (the right-click menu).
	var pasted := Input.is_action_pressed(&"ui_paste") or text.length() - _address_before.length() > 1
	_address_before = text
	if pasted:
		_split_typed_address()

func _split_typed_address() -> void:
	var parts := split_address(address_input.text)
	if parts.is_empty():
		return
	address_input.text = parts.address
	address_input.caret_column = address_input.text.length()
	port_input.text = str(parts.port)
	_address_before = address_input.text

## "host:port" or "[ipv6]:port" -> {address, port}; {} when there's no port in it.
static func split_address(text: String) -> Dictionary:
	var trimmed := text.strip_edges()
	var host := ""
	var port_text := ""
	if trimmed.begins_with("["):
		var close := trimmed.find("]")
		if close < 0 or not trimmed.substr(close + 1).begins_with(":"):
			return {}
		host = trimmed.substr(1, close - 1)
		port_text = trimmed.substr(close + 2)
	elif trimmed.count(":") == 1:
		host = trimmed.get_slice(":", 0)
		port_text = trimmed.get_slice(":", 1)
	else:
		return {} # no port, or a bare IPv6 address
	if host.is_empty() or not port_text.is_valid_int() or port_text.to_int() < 1 or port_text.to_int() > 65535:
		return {}
	return {"address": host, "port": port_text.to_int()}

## The fixed games, then saved servers ("address:port", newest first) that aren't one of them.
static func list_entries(games: Array, saved: Array) -> Array:
	var out: Array = []
	for game in games:
		out.append({"label": "%s - %s:%d" % [game.name, game.address, game.port], "address": game.address,
			"port": game.port, "saved": false, "entry": "%s:%d" % [game.address, game.port]})
	for entry: String in saved:
		var cut := entry.rfind(":")
		if cut <= 0 or out.any(func(g): return g.entry == entry):
			continue
		out.append({"label": entry, "address": entry.substr(0, cut), "port": entry.substr(cut + 1).to_int(),
			"saved": true, "entry": entry})
	return out
