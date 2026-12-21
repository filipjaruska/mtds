extends "res://tests/test_case.gd"
## Soundtracks: which mood plays when, how stems move on the bar line, and
## that every map's soundtrack is put together right.

var TOKYO: Soundtrack = _soundtrack_of("res://src/assets/music/tokyo_ruins/tokyo_ruins_music.tscn")

## The soundtrack a music scene (a MapMusic node and its stems) builds.
static func _soundtrack_of(path: String) -> Soundtrack:
	var node: MapMusic = load(path).instantiate()
	var music := node.soundtrack()
	node.free()
	return music
const MAPS := ["res://src/scenes/maps/tokyo_ruins.tscn", "res://src/scenes/maps/catacombs.tscn"]

func _mood(results := false, left := 300.0, in_play := 30.0, since_combat := INF, streak := 0) -> StringName:
	return MusicRules.mood_for(results, left, in_play, since_combat, streak, TOKYO)

func test_the_mood_follows_what_happens() -> void:
	check_eq(_mood(false, 300.0, 1.0), MusicRules.SPAWN, "just spawned")
	check_eq(_mood(false, 300.0, 6.0), MusicRules.SPAWN, "the intro takes its time")
	check_eq(_mood(), MusicRules.NORMAL, "walking around")
	check_eq(_mood(false, 300.0, 30.0, 10.0), MusicRules.FIGHT, "a hit a moment ago")
	check_eq(_mood(false, 300.0, 30.0, 20.0), MusicRules.NORMAL, "the fight is long over")
	check_eq(_mood(false, 300.0, 30.0, 2.0, 3), MusicRules.STREAK, "three kills: a streak")
	check_eq(_mood(false, 300.0, 30.0, INF, 3), MusicRules.STREAK, "the streak lasts out of a fight too")
	check_eq(_mood(false, 300.0, -1.0, 2.0, 3), MusicRules.SPAWN, "dead")
	check_eq(_mood(false, 40.0, -1.0, 2.0), MusicRules.FINAL_MINUTE, "the last minute holds, dead or not")
	check_eq(_mood(true, 0.0, 30.0, 2.0), MusicRules.RESULTS, "the results win")
	check_eq(_mood(false, -1.0), MusicRules.NORMAL, "no clock yet: no last minute")

func test_the_music_builds_up_to_the_last_minute() -> void:
	var build_up := TOKYO.build_up_bars * TOKYO.bar_seconds()
	var final := TOKYO.final_seconds
	check_eq(_mood(false, final + build_up + 1.0), MusicRules.NORMAL, "before the build-up: as usual")
	check_eq(_mood(false, final + build_up - 1.0), MusicRules.FIGHT, "everyone into the fight first")
	check_eq(_mood(false, final + build_up - 1.0, -1.0), MusicRules.FIGHT, "the dead too")
	check_eq(_mood(false, final + 1.0), MusicRules.FIGHT, "the fight right up to it")
	check_eq(_mood(false, final + 1.0, 30.0, INF, 3), MusicRules.FIGHT, "a streak too")
	check_eq(_mood(false, final - 1.0), MusicRules.FINAL_MINUTE, "then the last minute")

func test_changes_wait_for_the_next_bar_line() -> void:
	check_eq(MusicRules.next_bar(0.0, 2.0), 2.0, "from the top: the second bar")
	check_eq(MusicRules.next_bar(3.1, 2.0), 4.0, "mid-bar")
	check_eq(MusicRules.next_bar(3.999, 2.0), 6.0, "a hair before a line: the one after")

func test_stems_move_into_a_mood() -> void:
	var beat := TOKYO.beat_seconds()
	var bar := TOKYO.bar_seconds()
	var spawn := {&"bed": 1.0, &"bed_piano": 1.0, &"theme_voice": 0.0, &"theme_piano": 0.0, &"theme_drums": 0.0, &"drums": 0.0}
	var into_normal := MusicRules.ramps(TOKYO.normal, spawn, 10.0, beat, bar)
	check(not into_normal.has(&"bed"), "the bed stays")
	check_eq(into_normal[&"theme_voice"].start, 10.0, "the voice comes in on the bar line")
	check(is_equal_approx(into_normal[&"theme_voice"].end, 10.0 + bar), "over one bar")
	check(is_equal_approx(into_normal[&"theme_piano"].start, 10.0 + 2.0 * bar), "the piano two bars later")
	check(is_equal_approx(into_normal[&"theme_drums"].start, 10.0 + 4.0 * bar), "the theme drums two after that")

	var normal := {&"bed": 1.0, &"bed_piano": 1.0, &"theme_voice": 1.0, &"theme_piano": 1.0, &"theme_drums": 1.0, &"drums": 0.0}
	var into_fight := MusicRules.ramps(TOKYO.fight, normal, 10.0, beat, bar)
	check_eq(into_fight[&"drums"].end, 10.0, "the drums hit on the bar line")
	check(is_equal_approx(into_fight[&"theme_voice"].end, 10.0 + beat * 0.5), "the theme drops out in an eighth")

	var ending := MusicRules.ramps(TOKYO.results, {&"bed": 1.0, &"drums": 1.0}, 10.0, beat, bar)
	check(is_equal_approx(ending[&"drums"].start, 10.0 + beat * 0.5), "the downbeat hits first")
	check(is_equal_approx(ending[&"drums"].end, 10.0 + beat * 1.5), "then out over a beat")

func test_a_ramp_eases_between_its_ends() -> void:
	var ramp := {"from": 0.0, "to": 1.0, "start": 2.0, "end": 4.0}
	check_eq(MusicRules.volume_at(ramp, 1.0), 0.0, "before")
	check_eq(MusicRules.volume_at(ramp, 3.0), 0.5, "halfway")
	check_eq(MusicRules.volume_at(ramp, 9.0), 1.0, "after")
	check_eq(MusicRules.volume_at({"from": 1.0, "to": 0.0, "start": 2.0, "end": 2.0}, 2.5), 0.0, "no fade: at once")

func test_every_map_soundtrack_fits_together() -> void:
	for path: String in MAPS:
		var map: GameMap = load(path).instantiate()
		var music := map.get_soundtrack()
		for node in map.find_children("*", "MapMusic", true, false):
			check(node.editor_description.is_empty(), "%s: template notes cleared on %s" % [path.get_file(), node.name])
			check(node._get_configuration_warnings().is_empty(), "%s: %s" % [path.get_file(), node._get_configuration_warnings()])
		map.free()
		if path.ends_with("tokyo_ruins.tscn"):
			check(music != null and music.stems.size() == 10, "Tokyo Ruins plays its ten stems")
		if music == null:
			continue
		var name: String = path.get_file()
		var length := -1.0
		for stem in music.stems:
			var stream: AudioStream = music.stems[stem]
			check(stream != null and stream.get("loop") == true, "%s: %s loops" % [name, stem])
			if stream == null:
				continue
			if length < 0.0:
				length = stream.get_length()
			check(absf(stream.get_length() - length) < 0.01, "%s: %s is as long as the others" % [name, stem])
		var bars := length / music.bar_seconds()
		check(absf(bars - roundf(bars)) < 0.01, "%s: the loop is whole bars (%.2f)" % [name, bars])
		for mood_name in [MusicRules.SPAWN, MusicRules.NORMAL, MusicRules.FIGHT, MusicRules.STREAK, MusicRules.FINAL_MINUTE, MusicRules.RESULTS]:
			var mood := music.mood(mood_name)
			check(mood != null, "%s: has a %s mood" % [name, mood_name])
			if mood == null:
				continue
			for stem in mood.stems:
				check(music.stems.has(stem), "%s: %s plays %s, a stem it has" % [name, mood_name, stem])
			for stem in mood.late_stems:
				check(mood.stems.has(stem), "%s: %s's late %s is one it plays" % [name, mood_name, stem])

## The Music node: each stem's sliders make the moods the game plays.
func test_music_node_builds_the_soundtrack() -> void:
	var node := MapMusic.new()
	node.bpm = 140.0
	node.normal_fade_in = 4.0
	var bed := MusicStem.new()
	bed.name = "bed"
	bed.stream = AudioStreamWAV.new()
	bed.spawn = 1.0
	bed.normal = 0.8
	var drums := MusicStem.new()
	drums.name = "drums"
	drums.stream = AudioStreamWAV.new()
	drums.normal = 1.0
	drums.normal_late = 2
	var silent := MusicStem.new()
	silent.name = "empty" # no recording: left out
	silent.normal = 1.0
	for stem in [bed, drums, silent]:
		node.add_child(stem)
	var music := node.soundtrack()
	check_eq(music.stems.keys(), [&"bed", &"drums"], "the stems with a recording")
	check_eq(music.spawn.stems, {&"bed": 1.0}, "spawn: only the bed")
	check_eq(music.normal.stems, {&"bed": 0.8, &"drums": 1.0}, "normal: both, at their volumes")
	check_eq(music.normal.late_stems, {&"drums": 2}, "drums come in 2 bars late")
	check_eq(music.normal.fade_in_beats, 4.0, "the mood's fade")
	check(music.fight.stems.is_empty(), "nothing set for fight")
	check_eq(music.bpm, 140.0, "the tempo")
	node.free()
