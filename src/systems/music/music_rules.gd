extends RefCounted
class_name MusicRules
## Which music mood plays, and how stems fade between moods.

const SPAWN := &"spawn"
const NORMAL := &"normal"
const FIGHT := &"fight"
const STREAK := &"streak"
const FINAL_MINUTE := &"final_minute"
const RESULTS := &"results"

## Priority: results, final minute (and its build-up), dead or just spawned,
## kill streak, fight, normal.
## seconds_left < 0 means no clock; in_play_for < 0 means dead.
static func mood_for(results: bool, seconds_left: float, in_play_for: float, since_combat: float,
		streak: int, music: Soundtrack) -> StringName:
	if results:
		return RESULTS
	if seconds_left >= 0.0:
		var build_up := music.build_up_bars * music.bar_seconds()
		if seconds_left <= music.final_seconds:
			return FINAL_MINUTE
		if seconds_left <= music.final_seconds + build_up:
			return FIGHT
	if in_play_for < 0.0:
		return SPAWN
	if streak >= music.streak_kills:
		return STREAK
	if since_combat <= music.fight_seconds:
		return FIGHT
	if in_play_for < music.spawn_seconds:
		return SPAWN
	return NORMAL

static func next_bar(time: float, bar: float) -> float:
	return (floorf(time / bar + 0.001) + 1.0) * bar

## Stem name -> {from, to, start, end} for each stem that has to change.
static func ramps(mood: MusicMood, now: Dictionary, at: float, beat: float, bar: float) -> Dictionary:
	var out := {}
	for stem: StringName in now:
		var from: float = now[stem]
		var to: float = mood.stems.get(stem, 0.0) if mood else 0.0
		if is_equal_approx(from, to):
			continue
		var start := at
		var length := 0.0
		if to > from:
			start += mood.late_stems.get(stem, 0) * bar
			length = mood.fade_in_beats * beat
		else:
			start += (mood.fade_out_after_beats * beat) if mood else 0.0
			length = (mood.fade_out_beats * beat) if mood else 0.0
		out[stem] = {"from": from, "to": to, "start": start, "end": start + length}
	return out

static func volume_at(ramp: Dictionary, time: float) -> float:
	if time <= ramp.start:
		return ramp.from
	if time >= ramp.end:
		return ramp.to
	return lerpf(ramp.from, ramp.to, (time - ramp.start) / (ramp.end - ramp.start))
