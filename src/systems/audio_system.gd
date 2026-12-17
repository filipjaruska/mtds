extends Node
## Plays every sound in the game. Anything may call it:
##   AudioManager.play_at(stream, position)  in the world: fades and pans with
##                                            distance from the camera (SFX bus)
##   AudioManager.play_flat(stream)           the same everywhere: what happens to
##                                            you (SFX bus)
##   AudioManager.play_ui(stream)             menus (UI bus)
## Music follows what is on by itself (SoundRules.music_for): the menu's out of
## a match, the map's in one, and an event's own while it runs (a boss theme).
## A map's Soundtrack (stems in layers) wins over its Music: MusicConductor
## plays it, and an event's own music only holds it, silent and in time.
## Being handed the starting weapon and cards makes no sound: pickups in a
## match's first QUIET_START seconds are silent. Everything else (shots, hits,
## dashes) sounds from the first frame.
##
## Which sound plays when is data: res://src/sounds.tres, each WeaponDef's
## Sounds, Music on maps and events. This script listens to EventManager for
## deaths, pickups, cards and the like; weapons and impacts call it directly.
## An empty slot plays nothing; a dedicated server plays nothing at all.
## Sounds from players hidden by fog of war are heard too.

const BANK: SoundBank = preload("res://src/sounds.tres")

const WORLD_VOICES := 32
const FLAT_VOICES := 8
## How far from the camera sounds carry.
const FAR := 2200.0 # gunshots
const NEAR := 1100.0 # impacts, deaths, reloads
const MUSIC_FADE := 1.5
const SILENT_DB := -60.0
const COUNTDOWN_SECONDS := 10
## Pickups this soon after a map loads are the starting loadout, so they stay silent.
const QUIET_START := 2.0

var _world: Array[AudioStreamPlayer2D] = []
var _world_started: Array[int] = []
var _flat: Array[AudioStreamPlayer] = []
var _flat_started: Array[int] = []
## Two players so tracks can crossfade.
var _music: Array[AudioStreamPlayer] = []
var _music_on := 0
var _music_tween: Tween
var _conductor: MusicConductor
var _map: GameMap
var _events: Array[GameEvent] = []
var _last_tick := -1
var _quiet_until_msec := 0
## SoundEffect -> plain AudioStreamRandomizer copy. The audio thread holding a
## scripted resource crashed the game on exit.
var _plain := {}
## So only real respawns chime, not the first spawn.
var _died := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in range(WORLD_VOICES):
		var voice := AudioStreamPlayer2D.new()
		voice.bus = &"SFX"
		add_child(voice)
		_world.append(voice)
		_world_started.append(0)
	for i in range(FLAT_VOICES):
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_flat.append(voice)
		_flat_started.append(0)
	for i in range(2):
		var player := AudioStreamPlayer.new()
		player.bus = &"Music"
		player.volume_db = SILENT_DB
		player.finished.connect(_on_music_finished.bind(player))
		add_child(player)
		_music.append(player)
	_conductor = MusicConductor.new()
	_conductor.name = "Soundtrack"
	add_child(_conductor)

	get_tree().node_added.connect(_on_node_added)
	get_tree().scene_changed.connect(_refresh_music)
	EventManager.player_damaged.connect(_on_player_damaged)
	EventManager.player_died.connect(_on_player_died)
	EventManager.player_respawned.connect(_on_player_respawned)
	EventManager.weapon_picked_up.connect(_on_weapon_picked_up)
	EventManager.powerup_collected.connect(_on_powerup_collected)
	EventManager.powerup_used.connect(_on_powerup_used)
	EventManager.game_event_started.connect(_on_game_event_started)
	EventManager.game_event_ended.connect(_on_game_event_ended)
	EventManager.game_state_changed.connect(_on_game_state_changed)
	ChatManager.message_received.connect(_on_chat_message)
	_refresh_music.call_deferred()


## Release every stream on exit, or the audio server holds them.
func _exit_tree() -> void:
	for child in get_children():
		if child is AudioStreamPlayer or child is AudioStreamPlayer2D:
			child.stop()
			child.stream = null
	_plain.clear()


func _process(_delta: float) -> void:
	if not GameManager.is_state(GameManager.GameState.PLAYING):
		_last_tick = -1
		return
	var second := ceili(GameManager.get_match_time_remaining())
	if second != _last_tick and second >= 1 and second <= COUNTDOWN_SECONDS:
		play_flat(BANK.countdown_tick)
	_last_tick = second


# --- Playing ------------------------------------------------------------------

## Not played at all past max_distance from the camera.
func play_at(stream: AudioStream, at: Vector2, max_distance: float = NEAR, volume_db: float = 0.0) -> void:
	if stream == null or _silent():
		return
	var camera := get_viewport().get_camera_2d()
	if camera and not SoundRules.audible(camera.get_screen_center_position().distance_to(at), max_distance):
		return
	var volume := volume_db + _volume_of(stream)
	stream = _playable(stream)
	var i := _pick(_world, _world_started, stream)
	var voice := _world[i]
	voice.stream = stream
	voice.global_position = at
	voice.max_distance = max_distance
	voice.volume_db = volume
	voice.play()
	_world_started[i] = Time.get_ticks_msec()

func play_flat(stream: AudioStream, bus: StringName = &"SFX", volume_db: float = 0.0) -> void:
	if stream == null or _silent():
		return
	var volume := volume_db + _volume_of(stream)
	stream = _playable(stream)
	var i := _pick(_flat, _flat_started, stream)
	var voice := _flat[i]
	voice.stream = stream
	voice.bus = bus
	voice.volume_db = volume
	voice.play()
	_flat_started[i] = Time.get_ticks_msec()

func play_ui(stream: AudioStream) -> void:
	play_flat(stream, &"UI")

## Crossfades to `stream`. null fades out.
func play_music(stream: AudioStream, fade: float = MUSIC_FADE) -> void:
	var current := _music[_music_on]
	if current.stream == stream and (current.playing or stream == null):
		return
	if _silent():
		return
	if _music_tween:
		_music_tween.kill()
	_music_on = 1 - _music_on
	var incoming := _music[_music_on]
	var outgoing := _music[1 - _music_on]
	incoming.stop()
	incoming.stream = stream
	_music_tween = create_tween().set_parallel()
	if outgoing.playing:
		_music_tween.tween_method(_set_music_volume.bind(outgoing), db_to_linear(outgoing.volume_db), 0.0, fade)
	if stream:
		incoming.volume_db = SILENT_DB
		incoming.play()
		_music_tween.tween_method(_set_music_volume.bind(incoming), 0.0, 1.0, fade)
	_music_tween.chain().tween_callback(outgoing.stop)

func current_music() -> AudioStream:
	return _music[_music_on].stream

func _silent() -> bool:
	return GameManager.dedicated_server

func _quiet() -> bool:
	return Time.get_ticks_msec() < _quiet_until_msec

func _volume_of(stream: AudioStream) -> float:
	return stream.volume_db if stream is SoundEffect else 0.0

func _playable(stream: AudioStream) -> AudioStream:
	if not stream is SoundEffect:
		return stream
	if not _plain.has(stream):
		var plain := AudioStreamRandomizer.new()
		plain.playback_mode = stream.playback_mode
		plain.random_pitch = stream.random_pitch
		plain.random_volume_offset_db = stream.random_volume_offset_db
		for i in range(stream.streams_count):
			plain.add_stream(-1, stream.get_stream(i), stream.get_stream_probability_weight(i))
		_plain[stream] = plain
	return _plain[stream]

func _pick(voices: Array, started: Array[int], stream: AudioStream) -> int:
	var states: Array = []
	for i in range(voices.size()):
		states.append({"playing": voices[i].playing, "stream": voices[i].stream, "started": started[i]})
	return SoundRules.pick_voice(states, stream)

func _set_music_volume(linear: float, player: AudioStreamPlayer) -> void:
	player.volume_db = maxf(linear_to_db(linear), SILENT_DB)

## Restarts music that isn't set to loop.
func _on_music_finished(player: AudioStreamPlayer) -> void:
	if player == _music[_music_on] and player.stream:
		player.play()


# --- Music ----------------------------------------------------------------------

func _refresh_music() -> void:
	var in_match := is_instance_valid(_map) and _map.is_inside_tree()
	var event_music: Array = []
	for event in _events:
		if is_instance_valid(event):
			event_music.append(event.music)
	var stream := SoundRules.music_for(in_match, event_music, _map.music if in_match else null,
		BANK.match_music, BANK.menu_music)
	var soundtrack: Soundtrack = _map.soundtrack if in_match else null
	if soundtrack == null or _silent():
		_conductor.stop(MUSIC_FADE)
		play_music(stream)
		return
	var event_on := event_music.any(func(music: AudioStream) -> bool: return music != null)
	if event_on:
		_conductor.hold(true, MUSIC_FADE)
	else:
		_conductor.play(soundtrack, MUSIC_FADE)
	play_music(stream if event_on else null)

func soundtrack_conductor() -> MusicConductor:
	return _conductor

func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		_add_button_sounds(node)
	elif node is GameMap:
		_map = node
		_events.clear()
		_died = false
		_quiet_until_msec = Time.get_ticks_msec() + int(QUIET_START * 1000.0)
		node.tree_exited.connect(_on_map_left.bind(node), CONNECT_ONE_SHOT)
		_refresh_music()

func _on_map_left(map: GameMap) -> void:
	if map == _map:
		_map = null
		_events.clear()
		_refresh_music()

func _on_game_event_started(event: Node) -> void:
	play_flat(BANK.event_started)
	if event is GameEvent:
		_events.append(event)
		_refresh_music()

func _on_game_event_ended(event: Node) -> void:
	_events.erase(event)
	_refresh_music()


# --- Menus ----------------------------------------------------------------------

## Adds click and hover sounds to every button automatically.
func _add_button_sounds(button: BaseButton) -> void:
	if button.has_meta(&"ui_sounds"):
		return
	button.set_meta(&"ui_sounds", true)
	button.pressed.connect(_on_button_pressed)
	button.mouse_entered.connect(_on_button_hovered.bind(button))

func _on_button_pressed() -> void:
	play_ui(BANK.ui_click)

func _on_button_hovered(button: BaseButton) -> void:
	if not button.disabled:
		play_ui(BANK.ui_hover)


# --- Game events ----------------------------------------------------------------

func _is_local(player: Node) -> bool:
	return player != null and player.is_in_group("Player") and player.is_multiplayer_authority()

func _on_player_damaged(player: Node, _amount: float, _health_left: float) -> void:
	if _is_local(player):
		play_flat(BANK.player_hurt)

func _on_player_died(player: Node) -> void:
	if _is_local(player):
		_died = true
	if player is Node2D:
		play_at(BANK.player_death, player.global_position)

func _on_player_respawned(player: Node) -> void:
	if _is_local(player) and _died:
		play_flat(BANK.player_respawn)

func _on_weapon_picked_up(player: Node, _weapon: WeaponDef) -> void:
	if _is_local(player) and not _quiet():
		play_flat(BANK.weapon_pickup)

func _on_powerup_collected(player: Node, _card: PowerupDef, _slot: int) -> void:
	if _is_local(player) and not _quiet():
		play_flat(BANK.card_pickup)

func _on_powerup_used(player: Node, _card: PowerupDef, _slot: int) -> void:
	if _is_local(player):
		play_flat(BANK.card_use)

func _on_chat_message(peer_id: int, _text: String) -> void:
	if peer_id != multiplayer.get_unique_id():
		play_ui(BANK.chat_message)

func _on_game_state_changed(old_state: int, new_state: int) -> void:
	if old_state == GameManager.GameState.PLAYING and new_state == GameManager.GameState.GAME_OVER:
		play_flat(BANK.match_over)
