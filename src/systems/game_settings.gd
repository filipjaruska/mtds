extends Node
## GameSettings (autoload): local settings (name, color, volumes, keybinds), saved to settings.cfg.

const SECTION := "game"
const KEYBINDS_SECTION := "keybinds"
const AUDIO_SECTION := "audio"
const DISPLAY_SECTION := "display"
const JOIN_SECTION := "join"

## Buses with a volume slider in Options. Defaults are in default_bus_layout.tres.
const VOLUME_BUSES: Array[String] = ["Master", "Music", "SFX", "UI"]

## Actions shown in Options > Keybinds (keyboard/mouse).
const REBINDABLE_ACTIONS: Array[String] = [
	"ui_up",
	"ui_down",
	"ui_left",
	"ui_right",
	"shoot",
	"reload",
	"switch_weapon",
	"dash",
	"interact",
	"ui_crouch",
	"ui_drop_weapon",
	"powerup_slot_1",
	"powerup_slot_2",
	"powerup_slot_3",
	"powerup_slot_4",
	"powerup_details",
	"powerup_shuffle",
	"scoreboard",
]

const MOVEMENT_ACTIONS: Array[String] = ["ui_up", "ui_down", "ui_left", "ui_right"]

var skip_splash: bool = false
## The tutorial auto-plays only on first launch.
var tutorial_seen: bool = false
var player_color: Color = Color.WHITE
var player_name: String = "Player"
## Windowed size; zero = the project's default.
var window_size := Vector2i.ZERO
var fullscreen := false
## The last server joined, for the Play screen. Empty = none yet.
var last_address := ""
var last_port := 0
## Servers joined before, newest first ("address:port"), listed on the Play screen.
var servers: Array[String] = []
const MAX_SERVERS := 10

## Name or color changed.
signal profile_changed
var _settings_path: String = ""
var _default_keybinds: Dictionary = {}
var _save_queued := false


func _ready() -> void:
	_settings_path = _resolve_settings_path()
	_store_default_keybinds()
	load_settings()
	_apply_window()


func _resolve_settings_path() -> String:
	return SaveDir.file("settings.cfg")


func _store_default_keybinds() -> void:
	_default_keybinds.clear()
	for action: String in REBINDABLE_ACTIONS:
		if not InputMap.has_action(action):
			continue
		var events: Array = []
		for event: InputEvent in InputMap.action_get_events(action):
			events.append(event.duplicate())
		_default_keybinds[action] = events


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(_settings_path) != OK:
		save_settings()
		return

	skip_splash = bool(config.get_value(SECTION, "skip_splash", false))
	tutorial_seen = bool(config.get_value(SECTION, "tutorial_seen", false))
	var saved_color: Variant = config.get_value(SECTION, "player_color", Color.WHITE)
	if saved_color is Color:
		player_color = saved_color
	player_color.a = 1.0
	player_name = clean_name(str(config.get_value(SECTION, "player_name", "Player")))
	var saved_size: Variant = config.get_value(DISPLAY_SECTION, "window_size", Vector2i.ZERO)
	window_size = saved_size if saved_size is Vector2i else Vector2i.ZERO
	fullscreen = bool(config.get_value(DISPLAY_SECTION, "fullscreen", false))
	last_address = str(config.get_value(JOIN_SECTION, "address", ""))
	last_port = int(config.get_value(JOIN_SECTION, "port", 0))
	servers.clear()
	for entry in config.get_value(JOIN_SECTION, "servers", PackedStringArray()):
		servers.append(str(entry))
	_load_keybinds(config)
	_load_volumes(config)


func save_settings() -> void:
	var config := ConfigFile.new()
	config.load(_settings_path)
	config.set_value(SECTION, "skip_splash", skip_splash)
	config.set_value(SECTION, "tutorial_seen", tutorial_seen)
	config.set_value(SECTION, "player_color", player_color)
	config.set_value(SECTION, "player_name", player_name)
	config.set_value(DISPLAY_SECTION, "window_size", window_size)
	config.set_value(DISPLAY_SECTION, "fullscreen", fullscreen)
	config.set_value(JOIN_SECTION, "address", last_address)
	config.set_value(JOIN_SECTION, "port", last_port)
	config.set_value(JOIN_SECTION, "servers", PackedStringArray(servers))
	_save_keybinds(config)
	for bus_name: String in VOLUME_BUSES:
		if AudioServer.get_bus_index(bus_name) >= 0:
			config.set_value(AUDIO_SECTION, bus_name, get_bus_volume(bus_name))
	config.save(_settings_path)


func get_bus_volume(bus_name: String) -> float:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0 or AudioServer.is_bus_mute(index):
		return 0.0
	return clampf(db_to_linear(AudioServer.get_bus_volume_db(index)), 0.0, 1.0)

## Saves a moment later, since sliders fire constantly.
func set_bus_volume(bus_name: String, linear: float) -> void:
	_apply_bus_volume(bus_name, linear)
	if not _save_queued:
		_save_queued = true
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			_save_queued = false
			save_settings())

func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	linear = clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(index, linear <= 0.0)
	if linear > 0.0:
		AudioServer.set_bus_volume_db(index, linear_to_db(linear))

func _load_volumes(config: ConfigFile) -> void:
	for bus_name: String in VOLUME_BUSES:
		if config.has_section_key(AUDIO_SECTION, bus_name):
			_apply_bus_volume(bus_name, float(config.get_value(AUDIO_SECTION, bus_name)))


func mark_tutorial_seen() -> void:
	if not tutorial_seen:
		tutorial_seen = true
		save_settings()


func set_skip_splash(enabled: bool) -> void:
	skip_splash = enabled
	save_settings()


## Sizes that don't fit the screen are kept for a bigger one.
func set_window_size(size: Vector2i) -> void:
	window_size = size
	_apply_window()
	save_settings()

func set_fullscreen(enabled: bool) -> void:
	fullscreen = enabled
	_apply_window()
	save_settings()

func _apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var screen := DisplayServer.screen_get_usable_rect()
	if window_size == Vector2i.ZERO or window_size.x > screen.size.x or window_size.y > screen.size.y:
		return
	DisplayServer.window_set_size(window_size)
	DisplayServer.window_set_position(screen.position + (screen.size - window_size) / 2)

func remember_server(address: String, port: int) -> void:
	last_address = address
	last_port = port
	var entry := "%s:%d" % [address, port]
	servers.erase(entry)
	servers.push_front(entry)
	servers.resize(mini(servers.size(), MAX_SERVERS))
	save_settings()

func forget_server(entry: String) -> void:
	servers.erase(entry)
	save_settings()


func set_player_color(color: Color) -> void:
	player_color = color
	player_color.a = 1.0
	save_settings()
	profile_changed.emit()

func set_player_name(value: String) -> void:
	var cleaned := clean_name(value)
	if cleaned == player_name:
		return
	player_name = cleaned
	save_settings()
	profile_changed.emit()

## Trimmed, max 20 characters, "Player" when empty.
static func clean_name(value: String) -> String:
	return PlayerNames.clean(value)


func _save_keybinds(config: ConfigFile) -> void:
	for action: String in REBINDABLE_ACTIONS:
		if not InputMap.has_action(action):
			continue
		var serialized: Array = []
		for event: InputEvent in InputMap.action_get_events(action):
			var data := serialize_event(event)
			if not data.is_empty():
				serialized.append(data)
		config.set_value(KEYBINDS_SECTION, action, serialized)


func _load_keybinds(config: ConfigFile) -> void:
	if not config.has_section(KEYBINDS_SECTION):
		return

	for action: String in REBINDABLE_ACTIONS:
		if not InputMap.has_action(action):
			continue
		if not config.has_section_key(KEYBINDS_SECTION, action):
			continue

		var serialized: Variant = config.get_value(KEYBINDS_SECTION, action, [])
		if typeof(serialized) != TYPE_ARRAY:
			continue

		InputMap.action_erase_events(action)
		for item: Variant in serialized:
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var event := deserialize_event(item)
			if event and not _is_joypad_event(event):
				InputMap.action_add_event(action, event)
		# Gamepad bindings always come from the project defaults.
		for event: InputEvent in _default_keybinds.get(action, []):
			if _is_joypad_event(event):
				InputMap.action_add_event(action, event.duplicate())


func _is_joypad_event(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


func reset_keybinds_to_defaults() -> void:
	for action: String in REBINDABLE_ACTIONS:
		if not InputMap.has_action(action):
			continue
		InputMap.action_erase_events(action)
		var defaults: Array = _default_keybinds.get(action, [])
		for event: InputEvent in defaults:
			InputMap.action_add_event(action, event.duplicate())
	save_settings()


func rebind_action(action: String, new_event: InputEvent) -> void:
	if not InputMap.has_action(action):
		return
	if new_event == null:
		return

	_remove_event_from_other_actions(action, new_event)

	var kept: Array[InputEvent] = []
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			kept.append(event)
		elif action in MOVEMENT_ACTIONS and event is InputEventKey and _is_arrow_key(event):
			kept.append(event)

	InputMap.action_erase_events(action)
	for event: InputEvent in kept:
		InputMap.action_add_event(action, event)
	InputMap.action_add_event(action, new_event.duplicate())
	save_settings()


func _remove_event_from_other_actions(except_action: String, new_event: InputEvent) -> void:
	for action: String in REBINDABLE_ACTIONS:
		if action == except_action or not InputMap.has_action(action):
			continue
		var remaining: Array[InputEvent] = []
		var removed := false
		for event: InputEvent in InputMap.action_get_events(action):
			if _events_match(event, new_event):
				removed = true
				continue
			remaining.append(event)
		if removed:
			InputMap.action_erase_events(action)
			for event: InputEvent in remaining:
				InputMap.action_add_event(action, event)


func get_action_binding_text(action: String) -> String:
	if not InputMap.has_action(action):
		return "—"

	var parts: PackedStringArray = []
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			continue
		if action in MOVEMENT_ACTIONS and event is InputEventKey and _is_arrow_key(event):
			continue
		var label := _event_display_name(event)
		if not label.is_empty() and label not in parts:
			parts.append(label)

	if parts.is_empty():
		return "—"
	return " / ".join(parts)


func serialize_event(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		return {
			"type": "key",
			"keycode": int(key_event.keycode),
			"physical_keycode": int(key_event.physical_keycode),
			"device": int(key_event.device),
		}
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		return {
			"type": "mouse",
			"button_index": int(mouse_event.button_index),
			"device": int(mouse_event.device),
		}
	if event is InputEventJoypadButton:
		var joy_event := event as InputEventJoypadButton
		return {
			"type": "joy_button",
			"button_index": int(joy_event.button_index),
			"device": int(joy_event.device),
		}
	return {}


func deserialize_event(data: Dictionary) -> InputEvent:
	match String(data.get("type", "")):
		"key":
			var key_event := InputEventKey.new()
			key_event.keycode = data.get("keycode", 0) as Key
			key_event.physical_keycode = data.get("physical_keycode", 0) as Key
			key_event.device = int(data.get("device", -1))
			return key_event
		"mouse":
			var mouse_event := InputEventMouseButton.new()
			mouse_event.button_index = data.get("button_index", 0) as MouseButton
			mouse_event.device = int(data.get("device", -1))
			return mouse_event
		"joy_button":
			var joy_event := InputEventJoypadButton.new()
			joy_event.button_index = data.get("button_index", 0) as JoyButton
			joy_event.device = int(data.get("device", -1))
			return joy_event
	return null


func _event_display_name(event: InputEvent) -> String:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		var code: Key = key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
		return OS.get_keycode_string(code)
	if event is InputEventMouseButton:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				return "Left Mouse Button"
			MOUSE_BUTTON_RIGHT:
				return "Right Mouse Button"
			MOUSE_BUTTON_MIDDLE:
				return "Middle Mouse Button"
			MOUSE_BUTTON_XBUTTON1:
				return "Mouse Button 4"
			MOUSE_BUTTON_XBUTTON2:
				return "Mouse Button 5"
			_:
				return event.as_text()
	return event.as_text()


func _is_arrow_key(event: InputEventKey) -> bool:
	var code: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	return code in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]


func _events_match(a: InputEvent, b: InputEvent) -> bool:
	if a is InputEventKey and b is InputEventKey:
		var a_key := a as InputEventKey
		var b_key := b as InputEventKey
		var a_code: Key = a_key.physical_keycode if a_key.physical_keycode != KEY_NONE else a_key.keycode
		var b_code: Key = b_key.physical_keycode if b_key.physical_keycode != KEY_NONE else b_key.keycode
		return a_code != KEY_NONE and a_code == b_code
	if a is InputEventMouseButton and b is InputEventMouseButton:
		return (a as InputEventMouseButton).button_index == (b as InputEventMouseButton).button_index
	if a is InputEventJoypadButton and b is InputEventJoypadButton:
		return (a as InputEventJoypadButton).button_index == (b as InputEventJoypadButton).button_index
	return false
