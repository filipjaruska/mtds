extends "res://tests/test_case.gd"
## Player names: cleaned, short, and told apart.

func test_clean() -> void:
	check_eq(PlayerNames.clean("  Alex  "), "Alex")
	check_eq(PlayerNames.clean(""), "Player", "empty: Player")
	check_eq(PlayerNames.clean("   "), "Player", "only spaces: Player")
	check_eq(PlayerNames.clean("A\tl\ne\u0007x"), "A l ex", "control characters go, spaces stay single")
	check_eq(PlayerNames.clean("x".repeat(100)).length(), PlayerNames.MAX_LENGTH, "at most 20 characters")

func test_unique() -> void:
	check_eq(PlayerNames.unique("Alex", ["Sam"]), "Alex")
	check_eq(PlayerNames.unique("Alex", ["alex"]), "Alex 2", "taken (any case): a number")
	check_eq(PlayerNames.unique("Alex", ["Alex", "Alex 2"]), "Alex 3")
	check(PlayerNames.unique("x".repeat(20), ["x".repeat(20)]).length() <= PlayerNames.MAX_LENGTH, "still short")
