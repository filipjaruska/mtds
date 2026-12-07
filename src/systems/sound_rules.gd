extends RefCounted
class_name SoundRules
## Which audio voice a sound gets and which music plays.

## Max copies of one sound playing at once.
const SAME_SOUND_LIMIT := 4

## Picks a free voice, or reuses the oldest one. Too many copies of the same
## sound restart the oldest copy instead.
static func pick_voice(voices: Array, stream: AudioStream, same_limit: int = SAME_SOUND_LIMIT) -> int:
	var same_count := 0
	var oldest_same := -1
	var free := -1
	var oldest := -1
	for i in range(voices.size()):
		var voice: Dictionary = voices[i]
		if not voice.playing:
			if free < 0:
				free = i
			continue
		if oldest < 0 or voice.started < voices[oldest].started:
			oldest = i
		if voice.stream == stream:
			same_count += 1
			if oldest_same < 0 or voice.started < voices[oldest_same].started:
				oldest_same = i
	if same_count >= same_limit:
		return oldest_same
	return free if free >= 0 else oldest

static func audible(distance: float, max_distance: float) -> bool:
	return distance <= max_distance

## The newest event's own music, else the map's, else the default.
## Out of a match: the menu music.
static func music_for(in_match: bool, event_music: Array, map_music: AudioStream,
		match_music: AudioStream, menu_music: AudioStream) -> AudioStream:
	if not in_match:
		return menu_music
	for i in range(event_music.size() - 1, -1, -1):
		if event_music[i] != null:
			return event_music[i]
	return map_music if map_music != null else match_music
