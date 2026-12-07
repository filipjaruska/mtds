extends "res://tests/test_case.gd"
## Which voice a sound takes, which music plays, and that the buses the game
## uses exist (SoundRules, AudioManager).

var _a := AudioStreamWAV.new()
var _b := AudioStreamWAV.new()
var _c := AudioStreamWAV.new()

func _voice(playing: bool, stream: AudioStream, started: int) -> Dictionary:
	return {"playing": playing, "stream": stream, "started": started}

func test_free_voice_first() -> void:
	var voices := [_voice(true, _a, 10), _voice(false, null, 0), _voice(false, null, 0)]
	check_eq(SoundRules.pick_voice(voices, _b), 1)

func test_all_busy_takes_the_oldest() -> void:
	var voices := [_voice(true, _a, 30), _voice(true, _b, 10), _voice(true, _c, 20)]
	check_eq(SoundRules.pick_voice(voices, _a, 4), 1)

func test_too_many_copies_restart_the_oldest_copy() -> void:
	var voices := [_voice(true, _a, 30), _voice(true, _b, 5), _voice(true, _a, 20), _voice(false, null, 0)]
	check_eq(SoundRules.pick_voice(voices, _a, 2), 2, "oldest of the two copies, not the free voice")
	check_eq(SoundRules.pick_voice(voices, _a, 3), 3, "under the limit: the free voice")

func test_audible() -> void:
	check(SoundRules.audible(100.0, 1000.0))
	check(not SoundRules.audible(1500.0, 1000.0))

func test_music_out_of_a_match_is_the_menus() -> void:
	check_eq(SoundRules.music_for(false, [_c], _b, null, _a), _a)

func test_music_in_a_match() -> void:
	check_eq(SoundRules.music_for(true, [], _b, _c, _a), _b, "the map's")
	check_eq(SoundRules.music_for(true, [], null, _c, _a), _c, "no map music: the match default")
	check_eq(SoundRules.music_for(true, [null], null, null, _a), null, "nothing set: silence, not the menu's")

func test_newest_event_music_wins() -> void:
	check_eq(SoundRules.music_for(true, [_a, null], _b, null, null), _a, "an event without music keeps the boss theme")
	check_eq(SoundRules.music_for(true, [_a, _c], _b, null, null), _c)

func test_buses_exist() -> void:
	for bus in ["Master", "Music", "SFX", "UI"]:
		check(AudioServer.get_bus_index(bus) >= 0, "bus " + bus)
	for bus: String in GameSettings.VOLUME_BUSES:
		check(AudioServer.get_bus_index(bus) >= 0, "saved bus " + bus)

func test_options_sliders_name_real_buses() -> void:
	var text := FileAccess.get_file_as_string("res://src/ui/menus/options.tscn")
	var found := RegEx.create_from_string('bus_name = "(\\w+)"').search_all(text)
	check(found.size() >= 4, "a slider per bus")
	for m in found:
		check(GameSettings.VOLUME_BUSES.has(m.get_string(1)), "slider bus " + m.get_string(1))

func test_sound_bank_loads() -> void:
	check(load("res://src/sounds.tres") is SoundBank)
