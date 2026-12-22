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

func test_tailscale_addresses() -> void:
	check(DedicatedServer.is_tailscale("100.109.140.9"))
	check(DedicatedServer.is_tailscale("100.64.0.1"))
	check(not DedicatedServer.is_tailscale("100.128.0.1"), "outside 100.64.0.0/10")
	check(not DedicatedServer.is_tailscale("192.168.1.10"))

func test_a_match_ends_when_its_last_player_leaves() -> void:
	var in_match: Array[int] = [5, 9]
	check(DedicatedServer.anyone_still_playing(in_match, PackedInt32Array([9, 12]), 5), "one left, one still playing")
	check(not DedicatedServer.anyone_still_playing(in_match, PackedInt32Array([12]), 9), "the last one left (12 waits in the lobby)")
	check(not DedicatedServer.anyone_still_playing(in_match, PackedInt32Array([5, 12]), 5), "the one leaving doesn't count, even if still listed")
