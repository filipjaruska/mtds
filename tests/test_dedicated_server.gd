extends "res://tests/test_case.gd"
## The dedicated server's command line and map names.

func test_defaults() -> void:
	var options := DedicatedServer.parse_args(PackedStringArray(["--server"]))
	check_eq(options.port, 8080)
	check_eq(options.mode, "deathmatch")
	check_eq(options.min_players, 2)
	check(options.autostart, "starts matches on its own")

func test_options() -> void:
	var options := DedicatedServer.parse_args(PackedStringArray(["--server", "--port=9000", "--map=tokyo_ruins", "--mode=teams", "--min-players=4", "--no-autostart"]))
	check_eq(options.port, 9000)
	check_eq(options.map, "tokyo_ruins")
	check_eq(options.mode, "teams")
	check_eq(options.min_players, 4)
	check(not options.autostart, "autostart off")
	check_eq(DedicatedServer.parse_args(PackedStringArray(["--min-players=0"])).min_players, 1, "at least one player")

func test_map_names() -> void:
	check_eq(DedicatedServer.map_path("catacombs"), "res://src/scenes/maps/catacombs.tscn")
	check_eq(DedicatedServer.map_path("tokyo_ruins.tscn"), "res://src/scenes/maps/tokyo_ruins.tscn")
	check_eq(DedicatedServer.map_path("res://tests/maps/test_arena.tscn"), "res://tests/maps/test_arena.tscn")
	check_eq(DedicatedServer.map_path("nowhere"), "", "unknown map")
