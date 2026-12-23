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

func test_servers_joined_are_listed_newest_first() -> void:
	var file := OS.get_user_data_dir().path_join("test_settings_servers.cfg")
	DirAccess.remove_absolute(file)
	var first := _settings(file)
	first.remember_server("194.87.28.176", 8081)
	first.remember_server("my.server", 9000)
	first.remember_server("194.87.28.176", 8081) # joined again: back on top, not twice
	for i in range(20):
		first.remember_server("10.0.0.%d" % i, 8080)
	first.forget_server("10.0.0.19:8080")
	first.free()
	var second := _settings(file)
	check_eq(second.servers.size(), second.MAX_SERVERS - 1, "at most %d, one forgotten" % second.MAX_SERVERS)
	check_eq(second.servers[0], "10.0.0.18:8080", "newest first")
	check(second.servers.count("194.87.28.176:8081") <= 1, "never twice")
	second.free()
	DirAccess.remove_absolute(file)

func test_a_pasted_address_splits_off_its_port() -> void:
	var browser := preload("res://src/ui/game_browser.gd")
	check_eq(browser.split_address(" 194.87.28.176:8081 "), {"address": "194.87.28.176", "port": 8081}, "ip:port")
	check_eq(browser.split_address("my.server:9000"), {"address": "my.server", "port": 9000}, "name:port")
	check_eq(browser.split_address("[::1]:8080"), {"address": "::1", "port": 8080}, "[ipv6]:port")
	check_eq(browser.split_address("194.87.28.176"), {}, "no port")
	check_eq(browser.split_address("fe80::1"), {}, "a bare IPv6 address isn't split")
	check_eq(browser.split_address("host:99999"), {}, "not a port")
	check_eq(browser.split_address("host:"), {}, "empty port")

func test_saved_servers_come_after_the_local_one() -> void:
	var browser := preload("res://src/ui/game_browser.gd")
	var entries: Array = browser.list_entries(browser.GAMES, ["194.87.28.176:8081", "localhost:8080", "[bad"])
	check_eq(entries.size(), 2, "the local server isn't listed twice, junk is skipped")
	check(not entries[0].saved and entries[1].saved, "local first")
	check_eq(entries[1].port, 8081)
	check_eq(entries[1].address, "194.87.28.176")
