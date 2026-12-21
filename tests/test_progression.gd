extends "res://tests/test_case.gd"
## Progression: levels from XP, what a match earns, which colors a level
## allows, and saving it apart from the settings.

func _spec() -> ProgressionSpec:
	var spec := ProgressionSpec.new()
	spec.first_level_xp = 100
	spec.level_step_xp = 50
	spec.match_xp = 100
	spec.minute_xp = 10
	spec.kill_xp = 5
	spec.win_xp = 50
	spec.boss_xp = 70
	var list: Array[ColorUnlock] = []
	for e in [["White", Color.WHITE, 1], ["Red", Color(0.9, 0.2, 0.2), 1], ["Gold", Color(0.85, 0.65, 0.13), 3]]:
		var c := ColorUnlock.new()
		c.name = e[0]; c.color = e[1]; c.level = e[2]
		list.append(c)
	spec.colors = list
	return spec

func test_levels_take_more_xp_each() -> void:
	var spec := _spec()
	check_eq(ProgressRules.level_of(spec, 0), {"level": 1, "into": 0, "needed": 100}, "a new player")
	check_eq(ProgressRules.level_of(spec, 99).level, 1, "just short")
	check_eq(ProgressRules.level_of(spec, 100), {"level": 2, "into": 0, "needed": 150}, "level 2 at 100")
	check_eq(ProgressRules.level_of(spec, 260), {"level": 3, "into": 10, "needed": 200}, "level 3 after 100 + 150")

func test_a_match_pays_for_playing_most() -> void:
	var spec := _spec()
	var lost := ProgressRules.match_parts(spec, 5.0, 0, false, {})
	check_eq(ProgressRules.total(lost), 150, "a lost match with no kills: played + 5 minutes")
	var won := ProgressRules.match_parts(spec, 5.0, 4, true, {ProgressRules.BOSS: 1})
	check_eq(ProgressRules.total(won), 150 + 20 + 50 + 70, "kills, the win and the boss on top")
	check(won.all(func(p): return p.xp > 0), "nothing worth 0 is listed")

func test_colors_need_their_level() -> void:
	var spec := _spec()
	var gold := Color(0.85, 0.65, 0.13)
	check_eq(ProgressRules.allowed_color(spec, gold, 3), gold, "gold at level 3")
	check_eq(ProgressRules.allowed_color(spec, gold, 2), Color(0.9, 0.2, 0.2), "locked: the closest starting color")
	check_eq(ProgressRules.allowed_color(spec, Color(0.95, 0.95, 1.0), 1), Color.WHITE, "an old wheel color: the closest one")
	check_eq(ProgressRules.unlocked_between(spec, 1, 3).map(func(c): return c.name), ["Gold"], "reaching level 3 unlocks gold")
	check(ProgressRules.unlocked_between(spec, 3, 4).is_empty(), "nothing new at level 4")

func test_a_finished_match_is_saved_apart_from_the_settings() -> void:
	var file := OS.get_user_data_dir().path_join("test_progress.cfg")
	DirAccess.remove_absolute(file)
	PlayerProgress.reset()
	PlayerProgress.path = file
	check_eq(PlayerProgress.finish_match([{"id": 7, "kills": 1}], 7, false), {}, "no match started: nothing")
	PlayerProgress.match_started()
	PlayerProgress.note_feat(ProgressRules.MAID)
	var earned := PlayerProgress.finish_match([{"id": 7, "name": "Me", "kills": 2, "deaths": 1, "damage_dealt": 50.0}], 7, false)
	check(earned.after > earned.before, "XP earned: %s" % [earned])
	check(earned.parts.any(func(p): return p.what == "Maid"), "the maid counted")
	check(earned.parts.any(func(p): return p.what == "Win"), "top of the board: a win")
	check_eq(PlayerProgress.finish_match([{"id": 8}], 7, false), {}, "not in the results (joined late): nothing")
	var saved: int = PlayerProgress.xp
	PlayerProgress.reset()
	PlayerProgress.path = file
	PlayerProgress.load_progress()
	check_eq(PlayerProgress.xp, saved, "loaded back")
	check_eq(PlayerProgress.history.size(), 1, "one match in the history")
	check_eq(PlayerProgress.history[0].kills, 2, "with its kills")
	check_eq(PlayerProgress.totals.matches, 1, "counted in the totals")
	check_eq(PlayerProgress.totals.wins, 1, "as a win")
	check_eq(PlayerProgress.totals.damage, 50, "with its damage")
	DirAccess.remove_absolute(file)
	PlayerProgress.reset()
	PlayerProgress.path = ""

func test_the_game_palette() -> void:
	var spec: ProgressionSpec = PlayerProgress.SPEC
	var starting := spec.colors.filter(func(c): return c.level <= 1)
	check(starting.size() >= 4, "a few colors from the start (%d)" % starting.size())
	check(spec.colors.any(func(c): return c.name == "Gold" and c.level > 1), "gold is earned")
	var seen := {}
	for c in spec.colors:
		check(not seen.has(c.color.to_html()), "%s is its own color" % c.name)
		seen[c.color.to_html()] = true

func test_lifetime_stats() -> void:
	var totals := ProgressRules.add_match({}, {"outcome": "win", "kills": 5, "deaths": 2, "damage": 300, "seconds": 300})
	totals = ProgressRules.add_match(totals, {"outcome": "loss", "kills": 8, "deaths": 4, "damage": 500, "seconds": 290})
	check_eq(totals, {"matches": 2, "wins": 1, "kills": 13, "deaths": 6, "damage": 800, "seconds": 590, "best_kills": 8}, "two matches")
	check_eq(ProgressRules.add_match({}, {"result": "Victory"}).wins, 1, "an old save's win (no outcome kept)")
	check_eq(ProgressRules.kd(13, 6), "2.17", "K/D")
	check_eq(ProgressRules.kd(4, 0), "4.00", "no deaths: kills")
	check_eq(ProgressRules.share(1, 3), "33%", "win rate")
	check_eq(ProgressRules.share(0, 0), "–", "no matches yet")
	check_eq(ProgressRules.duration(45), "45s", "seconds")
	check_eq(ProgressRules.duration(590), "9m", "minutes")
	check_eq(ProgressRules.duration(3 * 3600 + 5 * 60), "3h 05m", "hours")

func test_files_move_from_the_old_folder() -> void:
	var base := OS.get_user_data_dir().path_join("test_save_dir")
	var old := base.path_join("old")
	var new := base.path_join("new")
	DirAccess.make_dir_recursive_absolute(old)
	DirAccess.make_dir_recursive_absolute(new)
	for f in ["settings.cfg", "progress.cfg"]:
		var file := FileAccess.open(old.path_join(f), FileAccess.WRITE)
		file.store_string("old " + f)
		file.close()
	var kept := FileAccess.open(new.path_join("settings.cfg"), FileAccess.WRITE)
	kept.store_string("new settings")
	kept.close()
	SaveDir.move_old_files(old, new)
	check_eq(FileAccess.get_file_as_string(new.path_join("progress.cfg")), "old progress.cfg", "progress comes along")
	check_eq(FileAccess.get_file_as_string(new.path_join("settings.cfg")), "new settings", "a file already there is kept")
	check(FileAccess.file_exists(old.path_join("progress.cfg")), "the old one stays as a backup")
	for dir in [old, new]:
		for f in ["settings.cfg", "progress.cfg"]:
			DirAccess.remove_absolute(dir.path_join(f))
		DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute(base)
