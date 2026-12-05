extends "res://tests/test_case.gd"

func test_reel_timing() -> void:
	check_eq(FishingRules.reel(900, 1000, 0.9), FishingRules.Reel.EARLY, "before the bite")
	check_eq(FishingRules.reel(1000, 1000, 0.9), FishingRules.Reel.HOOKED, "at the bite")
	check_eq(FishingRules.reel(2050, 1000, 0.9), FishingRules.Reel.HOOKED, "late, within the lag")
	check_eq(FishingRules.reel(2200, 1000, 0.9), FishingRules.Reel.AWAY, "too late")

func test_about_half_the_catches_are_cards() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var cards := 0
	for i in 2000:
		if FishingRules.catch_card(rng, 0.5):
			cards += 1
	check(cards > 900 and cards < 1100, "cards: %d of 2000" % cards)
	check(not FishingRules.catch_card(rng, 0.0), "never at 0")
