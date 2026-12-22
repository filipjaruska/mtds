extends Node
class_name MusicConductor
## Plays a map's layered music. All stems loop together; volumes change on the
## next bar line to match what's happening to the local player.

const SILENT_DB := -80.0

## Forces a mood (for testing). Empty = normal behavior.
var forced_mood: StringName = &""

var _music: Soundtrack
var _mixer: StemMixer
var _player: AudioStreamPlayer
var _fade: Tween
var _mood: StringName = &""
var _pending: StringName = &""
var _pending_at := 0.0
# local player state, in msec
var _spawned_msec := 0
var _alive := true
var _combat_msec := -1
var _kills_at_death := 0.0
var _last_kills := 0.0
var _last_dealt := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.bus = &"Music"
	add_child(_player)
	EventManager.player_damaged.connect(_on_player_damaged)
	EventManager.player_died.connect(_on_player_died)
	EventManager.player_respawned.connect(_on_player_respawned)
	set_process(false)

func _exit_tree() -> void:
	_player.stop()
	_player.stream = null


## Starts the music from the top. If it's already playing, just unholds it.
func play(music: Soundtrack, fade: float) -> void:
	if music == _music and _player.playing:
		hold(false, fade)
		return
	_music = music
	_spawned_msec = Time.get_ticks_msec()
	_alive = true
	_combat_msec = -1
	_last_kills = _my_stat("kills")
	_kills_at_death = _last_kills
	_last_dealt = _my_stat("damage_dealt")
	_mood = _wanted_mood()
	_pending = &""
	_mixer = StemMixer.new(music, _mood)
	_player.stream = _mixer.stream
	_player.volume_db = SILENT_DB
	_player.play()
	_fade_to(_full(), fade)
	set_process(true)

func stop(fade: float) -> void:
	if not _player.playing:
		return
	_fade_to(0.0, fade)
	_fade.tween_callback(_stopped)

## Held = silent but still playing in time (while an event plays its own music).
func hold(held: bool, fade: float) -> void:
	if _player.playing:
		_fade_to(0.0 if held else _full(), fade)

func mood() -> StringName:
	return _mood

func music_time() -> float:
	return _mixer.time() if _mixer else 0.0

func is_playing() -> bool:
	return _player.playing


func _process(_delta: float) -> void:
	if not _player.playing or _music == null:
		return
	_watch_stats()
	var now := _mixer.clock(_player)
	var want := forced_mood if forced_mood != &"" else _wanted_mood()
	if want == _mood:
		_pending = &""
	elif want != _pending:
		_pending = want
		_pending_at = MusicRules.next_bar(now, _music.bar_seconds())
	if _pending != &"" and now >= _pending_at:
		_mixer.change_to(_music, _pending, _pending_at)
		_mood = _pending
		_pending = &""
	_mixer.apply(now)

func _fade_to(linear: float, seconds: float) -> void:
	if _fade:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_method(_set_player_volume, db_to_linear(_player.volume_db), linear, maxf(seconds, 0.01))

func _full() -> float:
	return db_to_linear(_music.volume_db) if _music else 1.0

func _set_player_volume(linear: float) -> void:
	_player.volume_db = maxf(linear_to_db(linear), SILENT_DB) if linear > 0.0 else SILENT_DB

func _stopped() -> void:
	_player.stop()
	_player.stream = null
	_music = null
	set_process(false)


# --- Local player state ---------------------------------------------------------

func _wanted_mood() -> StringName:
	var seconds_left := GameManager.get_match_time_remaining() if GameManager.match_end_time_msec > 0 else -1.0
	var in_play_for := (Time.get_ticks_msec() - _spawned_msec) / 1000.0 if _alive else -1.0
	var since_combat := (Time.get_ticks_msec() - _combat_msec) / 1000.0 if _combat_msec >= 0 else INF
	return MusicRules.mood_for(_results_showing(), seconds_left, in_play_for, since_combat,
		int(_last_kills - _kills_at_death), _music)

func _results_showing() -> bool:
	return GameManager.is_state(GameManager.GameState.GAME_OVER) \
		or get_tree().get_first_node_in_group(&"MatchResults") != null

# hits we deal only show up in the match stats
func _watch_stats() -> void:
	var kills := _my_stat("kills")
	var dealt := _my_stat("damage_dealt")
	if kills > _last_kills or dealt > _last_dealt:
		_combat_msec = Time.get_ticks_msec()
	_last_kills = kills
	_last_dealt = dealt

func _my_stat(key: String) -> float:
	var stats: Dictionary = GameManager.match_stats.get(multiplayer.get_unique_id(), {})
	return float(stats.get(key, 0.0))

func _is_local(player: Node) -> bool:
	return player != null and player.is_in_group("Player") and player.is_multiplayer_authority()

func _on_player_damaged(player: Node, _amount: float, _health_left: float) -> void:
	if _is_local(player):
		_combat_msec = Time.get_ticks_msec()

func _on_player_died(player: Node) -> void:
	if _is_local(player):
		_alive = false
		_kills_at_death = _last_kills

func _on_player_respawned(player: Node) -> void:
	if _is_local(player):
		_alive = true
		_spawned_msec = Time.get_ticks_msec()
		_combat_msec = -1
