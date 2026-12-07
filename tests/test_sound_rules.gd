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

## A sound that would play: a WAV with length, or a randomizer whose takes all are.
func _playable(stream: AudioStream) -> bool:
	if stream is AudioStreamRandomizer:
		if stream.streams_count == 0:
			return false
		for i in range(stream.streams_count):
			if stream.get_stream(i) == null or not _playable(stream.get_stream(i)):
				return false
		return true
	return stream.get_length() > 0.0

func test_sound_bank_slots_play() -> void:
	var bank: SoundBank = load("res://src/sounds.tres")
	for prop in bank.get_property_list():
		var value = bank.get(prop.name)
		if value is AudioStream:
			check(_playable(value), "sounds.tres " + prop.name)

func test_every_weapon_sounds_when_fired() -> void:
	for path in DirAccess.get_files_at("res://src/entities/weapons/defs/"):
		if not path.ends_with(".tres"):
			continue
		var def: WeaponDef = load("res://src/entities/weapons/defs/" + path)
		check(def.fire_sound != null and _playable(def.fire_sound), def.id + " fire_sound")
		for slot in ["reload_sound", "equip_sound"]:
			if def.get(slot) != null:
				check(_playable(def.get(slot)), def.id + " " + slot)

## Sounds set on scene roots (events, fishing, maps) load and have length.
func test_scene_sounds_play() -> void:
	var scenes := ["res://src/entities/events/tutankhamun/tutankhamun.tscn", "res://src/entities/events/weeb/weeb.tscn",
		"res://src/entities/events/shady_fella/shady_fella.tscn", "res://src/entities/events/blackjack/blackjack_event.tscn",
		"res://src/entities/events/pachinko/pachinko_event.tscn", "res://src/entities/fishing/fishing_spot.tscn",
		"res://src/entities/fishing/leak.tscn", "res://src/scenes/maps/catacombs.tscn", "res://src/scenes/maps/tokyo_ruins.tscn"]
	for path in scenes:
		var state := (load(path) as PackedScene).get_state()
		var found := 0
		for i in range(state.get_node_property_count(0)):
			var value = state.get_node_property_value(0, i)
			var name := state.get_node_property_name(0, i)
			var streams: Array = value if value is Array else [value]
			for stream in streams:
				if stream is AudioStream:
					found += 1
					check(_playable(stream), "%s %s" % [path.get_file(), name])
		check(found > 0, path.get_file() + " has sounds")

func test_ambience_loops() -> void:
	for path in ["res://src/assets/sounds/world/ambient_wind.wav", "res://src/assets/sounds/world/water_dripping.wav"]:
		var wav: AudioStreamWAV = load(path)
		check(wav.loop_mode != AudioStreamWAV.LOOP_DISABLED, path.get_file() + " loops")
