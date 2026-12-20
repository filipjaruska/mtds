extends RefCounted
class_name PlayerProgress
## This player's progress: XP (and so their level) and their recent matches.
## Saved on this machine only, in its own file next to the settings
## (progress.cfg), so it can move to an account later without touching them.
## Runs started with a script (the tests, playtests) start from nothing and
## never write the real file, unless `path` is set.
## The numbers: ProgressionSpec (progression.tres); the math: ProgressRules.

const SPEC: ProgressionSpec = preload("res://src/systems/progression/progression.tres")
const FILE_NAME := "progress.cfg"
const SECTION := "progress"

## Empty = the normal save folder.
static var path := ""
static var xp := 0
## Newest first: {result, mode, kills, deaths, date, xp}.
static var history: Array = []

static var _loaded := false
static var _match_started_msec := 0
static var _feats: Dictionary = {}

static func level() -> int:
	load_progress()
	return ProgressRules.level_of(SPEC, xp).level

static func standing() -> Dictionary:
	load_progress()
	return ProgressRules.level_of(SPEC, xp)

static func load_progress() -> void:
	if _loaded:
		return
	_loaded = true
	var file := _file()
	var config := ConfigFile.new()
	if file == "" or config.load(file) != OK:
		return
	xp = maxi(int(config.get_value(SECTION, "xp", 0)), 0)
	var saved: Variant = config.get_value(SECTION, "history", [])
	history = saved if saved is Array else []

static func save() -> void:
	var file := _file()
	if file == "":
		return
	var config := ConfigFile.new()
	config.set_value(SECTION, "xp", xp)
	config.set_value(SECTION, "history", history)
	config.save(file)

## Forgets everything loaded (for tests).
static func reset() -> void:
	xp = 0
	history = []
	_loaded = false
	_feats.clear()
	_match_started_msec = 0

static func _file() -> String:
	if path != "":
		return path
	if Engine.get_main_loop() and Engine.get_main_loop().get_script() != null:
		return "" # test run
	if OS.has_environment("APPDATA"):
		var app_name: String = ProjectSettings.get_setting("application/config/name", "Multiplayer Top-down Shooter")
		var dir := OS.get_environment("APPDATA").path_join(app_name)
		DirAccess.make_dir_recursive_absolute(dir)
		return dir.path_join(FILE_NAME)
	return "user://" + FILE_NAME

# --- A match ---------------------------------------------------------------------

static func match_started() -> void:
	_match_started_msec = Time.get_ticks_msec()
	_feats.clear()

## Remembers an event feat for this match's XP.
static func note_feat(kind: StringName) -> void:
	_feats[kind] = int(_feats.get(kind, 0)) + 1

## Adds the match's XP and saves. Returns what the results screen shows,
## or {} if this player wasn't in the match.
static func finish_match(results: Array, my_id: int, team_mode: bool) -> Dictionary:
	load_progress()
	var mine := {}
	for row in results:
		if int(row.get("id", 0)) == my_id:
			mine = row
	if mine.is_empty() or _match_started_msec == 0:
		return {}
	var head := ResultsFormat.headline(results, team_mode, my_id)
	var minutes := (Time.get_ticks_msec() - _match_started_msec) / 60000.0
	var parts := ProgressRules.match_parts(SPEC, minutes, int(mine.get("kills", 0)), head.outcome == "win", _feats)
	var before := xp
	xp += ProgressRules.total(parts)
	history.push_front({
		"result": head.title,
		"mode": "Team deathmatch" if team_mode else "Deathmatch",
		"kills": int(mine.get("kills", 0)),
		"deaths": int(mine.get("deaths", 0)),
		"date": Time.get_date_string_from_system(),
		"xp": xp - before,
	})
	history = history.slice(0, SPEC.history_size)
	_match_started_msec = 0
	_feats.clear()
	save()
	var from_level: int = ProgressRules.level_of(SPEC, before).level
	return {"before": before, "after": xp, "parts": parts,
		"unlocked": ProgressRules.unlocked_between(SPEC, from_level, ProgressRules.level_of(SPEC, xp).level)}
