@tool
extends RefCounted
class_name StemMixer
## The stems of one soundtrack playing together: the music clock and each
## stem's volume ramp. Used by MusicConductor in a match and MapMusic's editor preview.

const SILENT_DB := -80.0

var stream: AudioStreamSynchronized
var names: Array[StringName] = []
var _ramps := {}
var _loop_seconds := 0.0
var _loops := 0
var _last_position := 0.0

## Builds the synced stream, starting at `mood_name`'s volumes.
func _init(music: Soundtrack, mood_name: StringName) -> void:
	stream = AudioStreamSynchronized.new()
	stream.stream_count = music.stems.size()
	var i := 0
	for stem: StringName in music.stems:
		names.append(stem)
		stream.set_sync_stream(i, music.stems[stem])
		i += 1
	var first: AudioStream = music.stems.values()[0] if not music.stems.is_empty() else null
	_loop_seconds = first.get_length() if first else 0.0
	hold_mood(music, mood_name, 0.0)
	apply(0.0)

## Seconds of music played, counting loops.
func time() -> float:
	return _loops * _loop_seconds + _last_position

## Reads the player so the clock stays on beat.
func clock(player: AudioStreamPlayer) -> float:
	var position := player.get_playback_position() + AudioServer.get_time_since_last_mix()
	if _loop_seconds > 0.0 and position < _last_position - _loop_seconds * 0.5:
		_loops += 1
	_last_position = position
	return time()

## Jumps straight to `mood_name`'s volumes from `at`, no fades.
func hold_mood(music: Soundtrack, mood_name: StringName, at: float) -> void:
	var mood := music.mood(mood_name)
	for stem in names:
		var volume: float = mood.stems.get(stem, 0.0) if mood else 0.0
		_ramps[stem] = {"from": volume, "to": volume, "start": at, "end": at}

## Fades over to `mood_name` from `at` (a bar line).
func change_to(music: Soundtrack, mood_name: StringName, at: float) -> void:
	var now := {}
	for stem in names:
		now[stem] = MusicRules.volume_at(_ramps[stem], at)
	var changes := MusicRules.ramps(music.mood(mood_name), now, at, music.beat_seconds(), music.bar_seconds())
	for stem in names:
		_ramps[stem] = changes.get(stem, {"from": now[stem], "to": now[stem], "start": at, "end": at})

func apply(at: float) -> void:
	for i in range(names.size()):
		var volume := MusicRules.volume_at(_ramps[names[i]], at)
		stream.set_sync_stream_volume(i, maxf(linear_to_db(volume), SILENT_DB) if volume > 0.0 else SILENT_DB)
