@tool
extends Node
class_name MapMusic
## A map's layered music. Add a MusicStem child per .ogg and set its volume per mood.
## Use Play preview to listen in the editor; changing Preview Mood switches on
## the next bar, like in a match.

const MOODS: Array[StringName] = [MusicRules.SPAWN, MusicRules.NORMAL, MusicRules.FIGHT,
	MusicRules.STREAK, MusicRules.FINAL_MINUTE, MusicRules.RESULTS]
const SILENT_DB := -80.0

@export_group("Preview (editor)")
@export_enum("spawn", "normal", "fight", "streak", "final_minute", "results") var preview_mood: String = "normal":
	set(value):
		preview_mood = value
		if _player and _player.playing:
			_pending = StringName(value)
			_pending_at = MusicRules.next_bar(_clock(), _music.bar_seconds())
@export_tool_button("Play preview", "Play") var play_preview := start_preview
@export_tool_button("Stop preview", "Stop") var stop_preview_button := stop_preview
@export_group("")

@export var bpm: float = 120.0:
	set(value):
		bpm = value
		_changed()
@export_range(1, 16) var beats_per_bar: int = 4:
	set(value):
		beats_per_bar = value
		_changed()
## Overall volume at 100% music volume.
@export_range(-40.0, 6.0, 0.5, "suffix:dB") var volume_db: float = -8.0:
	set(value):
		volume_db = value
		if _player:
			_player.volume_db = volume_db

@export_group("When")
## How long the spawn mood plays after spawning.
@export_range(0.0, 30.0, 0.1, "suffix:s") var spawn_seconds: float = 6.8
## How long fight music keeps going after the last hit.
@export_range(0.0, 60.0, 0.5, "suffix:s") var fight_seconds: float = 12.0
## Kills without dying for streak music.
@export_range(1, 20) var streak_kills: int = 3
## When final-minute music starts, before the end.
@export_range(0.0, 600.0, 5.0, "suffix:s") var final_seconds: float = 60.0
## Bars of fight music leading into the final minute.
@export_range(0, 64) var build_up_bars: int = 8

@export_group("Fades (beats)")
## In: fade-in length. Out: fade-out length. Out After: delay before fading out.
@export_subgroup("Spawn")
@export_range(0.0, 16.0, 0.25) var spawn_fade_in: float = 0.0
@export_range(0.0, 16.0, 0.25) var spawn_fade_out: float = 0.5
@export_range(0.0, 16.0, 0.25) var spawn_fade_out_after: float = 0.0
@export_subgroup("Normal")
@export_range(0.0, 16.0, 0.25) var normal_fade_in: float = 0.0
@export_range(0.0, 16.0, 0.25) var normal_fade_out: float = 0.5
@export_range(0.0, 16.0, 0.25) var normal_fade_out_after: float = 0.0
@export_subgroup("Fight")
@export_range(0.0, 16.0, 0.25) var fight_fade_in: float = 0.0
@export_range(0.0, 16.0, 0.25) var fight_fade_out: float = 0.5
@export_range(0.0, 16.0, 0.25) var fight_fade_out_after: float = 0.0
@export_subgroup("Streak")
@export_range(0.0, 16.0, 0.25) var streak_fade_in: float = 0.0
@export_range(0.0, 16.0, 0.25) var streak_fade_out: float = 0.5
@export_range(0.0, 16.0, 0.25) var streak_fade_out_after: float = 0.0
@export_subgroup("Final minute")
@export_range(0.0, 16.0, 0.25) var final_minute_fade_in: float = 0.0
@export_range(0.0, 16.0, 0.25) var final_minute_fade_out: float = 0.5
@export_range(0.0, 16.0, 0.25) var final_minute_fade_out_after: float = 0.0
@export_subgroup("Results")
@export_range(0.0, 16.0, 0.25) var results_fade_in: float = 0.0
@export_range(0.0, 16.0, 0.25) var results_fade_out: float = 0.5
@export_range(0.0, 16.0, 0.25) var results_fade_out_after: float = 0.0

# editor preview
var _player: AudioStreamPlayer
var _stream: AudioStreamSynchronized
var _music: Soundtrack
var _names: Array[StringName] = []
var _ramps := {}
var _mood: StringName = &""
var _pending: StringName = &""
var _pending_at := 0.0
var _loop_seconds := 0.0
var _loops := 0
var _last_position := 0.0

func stems() -> Array[MusicStem]:
	var out: Array[MusicStem] = []
	for child in get_children():
		if child is MusicStem:
			out.append(child)
	return out

## Builds the soundtrack data the game plays.
func soundtrack() -> Soundtrack:
	var music := Soundtrack.new()
	music.bpm = bpm
	music.beats_per_bar = beats_per_bar
	music.volume_db = volume_db
	music.spawn_seconds = spawn_seconds
	music.fight_seconds = fight_seconds
	music.streak_kills = streak_kills
	music.final_seconds = final_seconds
	music.build_up_bars = build_up_bars
	var playing := stems().filter(func(s: MusicStem) -> bool: return s.stream != null)
	for stem: MusicStem in playing:
		music.stems[StringName(stem.name)] = _looping(stem.stream)
	for mood_name in MOODS:
		var mood := MusicMood.new()
		for stem: MusicStem in playing:
			if stem.level(mood_name) > 0.0:
				mood.stems[StringName(stem.name)] = stem.level(mood_name)
				if stem.late(mood_name) > 0:
					mood.late_stems[StringName(stem.name)] = stem.late(mood_name)
		mood.fade_in_beats = get("%s_fade_in" % mood_name)
		mood.fade_out_beats = get("%s_fade_out" % mood_name)
		mood.fade_out_after_beats = get("%s_fade_out_after" % mood_name)
		music.set(String(mood_name), mood)
	return music

static func _looping(stream: AudioStream) -> AudioStream:
	if stream.get("loop") == false:
		stream = stream.duplicate()
		stream.set("loop", true)
	return stream

# --- Preview ------------------------------------------------------------------------

func start_preview() -> void:
	stop_preview()
	_music = soundtrack()
	if _music.stems.is_empty():
		push_warning("%s: no stems with a recording to play." % name)
		return
	_player = AudioStreamPlayer.new()
	if AudioServer.get_bus_index(&"Music") >= 0:
		_player.bus = &"Music"
	add_child(_player) # no owner, so it isn't saved
	_stream = AudioStreamSynchronized.new()
	_stream.stream_count = _music.stems.size()
	_names.clear()
	var i := 0
	for stem: StringName in _music.stems:
		_names.append(stem)
		_stream.set_sync_stream(i, _music.stems[stem])
		i += 1
	_loop_seconds = _music.stems.values()[0].get_length()
	_loops = 0
	_last_position = 0.0
	_mood = StringName(preview_mood)
	_pending = &""
	_ramps.clear()
	var mood := _music.mood(_mood)
	for stem in _names:
		var volume: float = mood.stems.get(stem, 0.0)
		_ramps[stem] = {"from": volume, "to": volume, "start": 0.0, "end": 0.0}
	_player.stream = _stream
	_player.volume_db = volume_db
	_apply(0.0)
	_player.play()
	set_process(true)

func stop_preview() -> void:
	set_process(false)
	if _player:
		_player.stop()
		remove_child(_player)
		_player.queue_free()
	_player = null
	_stream = null

## Updates the preview after a stem changes.
func stem_changed(new_recording: bool = false) -> void:
	if _player == null or not _player.playing:
		return
	if new_recording or stems().filter(func(s): return s.stream != null).size() != _names.size():
		start_preview()
		return
	_music = soundtrack()
	var now := _clock()
	var mood := _music.mood(_mood)
	for stem in _names:
		var volume: float = mood.stems.get(stem, 0.0)
		_ramps[stem] = {"from": volume, "to": volume, "start": now, "end": now}

func _changed() -> void:
	if _player and _player.playing:
		_music = soundtrack()

func _ready() -> void:
	set_process(false)
	if Engine.is_editor_hint():
		child_entered_tree.connect(func(_n: Node) -> void: stem_changed.call_deferred(true))
		child_exiting_tree.connect(func(n: Node) -> void:
			if n is MusicStem:
				stem_changed.call_deferred(true))

func _exit_tree() -> void:
	stop_preview()

func _process(_delta: float) -> void:
	if _player == null or not _player.playing:
		return
	var now := _clock()
	if _pending != &"" and now >= _pending_at:
		_music = soundtrack()
		var volumes := {}
		for stem in _names:
			volumes[stem] = MusicRules.volume_at(_ramps[stem], _pending_at)
		var changes := MusicRules.ramps(_music.mood(_pending), volumes, _pending_at, _music.beat_seconds(), _music.bar_seconds())
		for stem in _names:
			_ramps[stem] = changes.get(stem, {"from": volumes[stem], "to": volumes[stem], "start": _pending_at, "end": _pending_at})
		_mood = _pending
		_pending = &""
	_apply(now)

func _clock() -> float:
	var position := _player.get_playback_position() + AudioServer.get_time_since_last_mix()
	if _loop_seconds > 0.0 and position < _last_position - _loop_seconds * 0.5:
		_loops += 1
	_last_position = position
	return _loops * _loop_seconds + _last_position

func _apply(time: float) -> void:
	for i in range(_names.size()):
		var volume := MusicRules.volume_at(_ramps[_names[i]], time)
		_stream.set_sync_stream_volume(i, maxf(linear_to_db(volume), SILENT_DB) if volume > 0.0 else SILENT_DB)

func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	var playing := stems().filter(func(s: MusicStem) -> bool: return s.stream != null)
	if playing.is_empty():
		warnings.append("Add a MusicStem child per recording and drag the .ogg into its Stream.")
		return warnings
	var length: float = playing[0].stream.get_length()
	for stem: MusicStem in playing:
		if absf(stem.stream.get_length() - length) > 0.01:
			warnings.append("%s is %.2f s long, %s %.2f s: every stem must be as long as the others." % [stem.name, stem.stream.get_length(), playing[0].name, length])
	var bars := length / (60.0 / maxf(bpm, 1.0) * beats_per_bar)
	if absf(bars - roundf(bars)) > 0.01:
		warnings.append("The loop is %.2f bars at %d BPM: check BPM and Beats Per Bar (it should be whole bars)." % [bars, roundi(bpm)])
	for mood_name in MOODS:
		if not playing.any(func(s: MusicStem) -> bool: return s.level(mood_name) > 0.0):
			warnings.append("Nothing plays in %s: give some stem a volume there." % mood_name)
	return warnings

func _validate_property(property: Dictionary) -> void:
	InspectorTidy.hide_builtin(property)
