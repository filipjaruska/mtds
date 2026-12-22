extends "res://tests/test_case.gd"
## Settings: what a first launch writes, and what comes back on the next one.

const SETTINGS := preload("res://src/systems/game_settings.gd")

func _settings(file: String) -> Node:
	var settings: Node = SETTINGS.new()
	settings._settings_path = file
	settings.load_settings()
	return settings

func test_a_first_launch_shows_the_splash_and_the_tutorial() -> void:
	var file := OS.get_user_data_dir().path_join("test_settings_fresh.cfg")
	DirAccess.remove_absolute(file)
	var first := _settings(file)
	check(not first.skip_splash, "the splash plays")
	check(not first.tutorial_seen, "the tutorial plays")
	check(FileAccess.file_exists(file), "the defaults are saved")
	first.free()
	var second := _settings(file)
	check(not second.skip_splash, "and the next launch still plays the splash")
	second.free()
	DirAccess.remove_absolute(file)

func test_window_and_last_server_are_kept() -> void:
	var file := OS.get_user_data_dir().path_join("test_settings_kept.cfg")
	DirAccess.remove_absolute(file)
	var first := _settings(file)
	check_eq(first.last_address, "", "no server joined yet")
	first.window_size = Vector2i(1920, 1080)
	first.fullscreen = true
	first.last_address = "my.server"
	first.last_port = 9000
	first.save_settings()
	first.free()
	var second := _settings(file)
	check_eq(second.window_size, Vector2i(1920, 1080), "the window size")
	check(second.fullscreen, "fullscreen")
	check_eq(second.last_address, "my.server", "the last server")
	check_eq(second.last_port, 9000, "and its port")
	second.free()
	DirAccess.remove_absolute(file)
