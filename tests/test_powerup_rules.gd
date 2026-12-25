extends "res://tests/test_case.gd"

func test_cards_given_to_a_full_hand_stack_up() -> void:
	var hand := PowerupRules.empty_inventory(3)
	hand = PowerupRules.with_slot(hand, 0, &"a", 1)
	check_eq(PowerupRules.slot_for_given_card(hand, &"b", {"a": 4}), 1, "an empty slot first")
	hand = PowerupRules.with_slot(hand, 1, &"b", 3)
	hand = PowerupRules.with_slot(hand, 2, &"c", 2)
	var stacks := {"a": 4, "b": 4, "c": 4}
	check_eq(PowerupRules.slot_for_given_card(hand, &"b", stacks), 1, "full hand: onto the same card")
	check_eq(PowerupRules.slot_for_given_card(hand, &"d", stacks), 0, "a new card: onto the smallest stack")
	stacks = {"a": 1, "b": 3, "c": 2}
	check_eq(PowerupRules.slot_for_given_card(hand, &"d", stacks), -1, "every stack full: lost")

func _def(id: StringName, overrides: Dictionary = {}) -> PowerupDef:
	var def := PowerupDef.new()
	def.id = id
	def.duration = 10.0
	def.max_stack_count = 4
	def.stack_multiplier = 2.0
	def.stack_bonus_per_card = 0.1
	for key in overrides:
		def.set(key, overrides[key])
	return def

func _mods(values: Dictionary) -> CardModifiers:
	var mods := CardModifiers.new()
	for key in values:
		mods.set(key, values[key])
	return mods

func test_stack_scale() -> void:
	var def := _def(&"x")
	check_eq(PowerupRules.stack_scale(def, 1), 1.0)
	check_eq(PowerupRules.stack_scale(def, 2), 2.1)
	check_eq(PowerupRules.stack_scale(def, 4), 2.3)

func test_activation_stacks_are_the_merged_count() -> void:
	var def := _def(&"x")
	check_eq(PowerupRules.activation_stacks(def, 1), 1)
	check_eq(PowerupRules.activation_stacks(def, 3), 3)
	check_eq(PowerupRules.activation_stacks(def, 9), 4, "capped")

func test_reactivation_adds_stacks_and_refreshes() -> void:
	var def := _def(&"x")
	var active := PowerupRules.activate([], def, 1, 0)
	active = PowerupRules.activate(active, def, 1, 5000)
	check_eq(active.size(), 1, "one entry per powerup")
	check_eq(active[0].stacks, 2)
	check_eq(active[0].expires_at, 15000, "duration refreshed")

func test_duration_grows_per_stack() -> void:
	var def := _def(&"x", {"duration": 15.0, "duration_per_stack": 6.0})
	for stacks in range(1, 5):
		var entry: Dictionary = PowerupRules.activate([], def, stacks, 0)[0]
		check_eq(entry.expires_at, [15000, 21000, 27000, 33000][stacks - 1], "%d stacks" % stacks)
	# Re-activating adds a stack: the bar measures against the new, longer length.
	var active := PowerupRules.activate([], def, 1, 0)
	active = PowerupRules.activate(active, def, 1, 10000)
	check_eq(active[0].expires_at, 31000)
	check_eq(PowerupRules.remaining_fraction(active[0], 10000), 1.0, "full right after")
	check_eq(PowerupRules.remaining_fraction(active[0], 20500), 0.5)

func test_per_stack_values_clamp() -> void:
	var values := PackedFloat32Array([1.0, 2.0, 3.0])
	check_eq(PowerupRules.per_stack(values, 0), 1.0)
	check_eq(PowerupRules.per_stack(values, 2), 2.0)
	check_eq(PowerupRules.per_stack(values, 9), 3.0, "past the end: the last value")
	check_eq(PowerupRules.per_stack(PackedFloat32Array(), 2), 0.0)

func test_expiry_by_time_and_uses() -> void:
	var timed := _def(&"timed")
	var limited := _def(&"limited", {"max_uses": 1})
	var active := PowerupRules.activate([], timed, 1, 0)
	active = PowerupRules.activate(active, limited, 1, 0)
	check(PowerupRules.expired_ids(active, 9999).is_empty())
	check_eq(PowerupRules.expired_ids(active, 10000).size(), 2)
	active = PowerupRules.consume_use(active, &"limited")
	check_eq(PowerupRules.expired_ids(active, 0), [&"limited"] as Array[StringName], "used up")

func test_modifiers_sum_and_disappear_without_drift() -> void:
	# Regression: apply/remove with +=/-= used to leave values behind.
	var armor := _def(&"armor", {"modifiers": _mods({"damage_resist": 0.15}), "stack_multiplier": 1.5})
	var dmg := _def(&"dmg", {"modifiers": _mods({"damage_mult": 0.2})})
	var active := PowerupRules.activate([], armor, 2, 0)
	active = PowerupRules.activate(active, dmg, 1, 0)
	# Defs are looked up through the registry, so register these test defs.
	PowerupDefs._by_id[&"armor"] = armor
	PowerupDefs._by_id[&"dmg"] = dmg
	var mods := PowerupRules.modifiers(active)
	check_eq(mods.damage_resist, 0.15 * 1.6)
	check_eq(mods.damage_mult, 0.2)
	check(PowerupRules.modifiers(PowerupRules.without(active, &"armor")).get("damage_resist", 0.0) == 0.0)
	PowerupDefs._by_id.erase(&"armor")
	PowerupDefs._by_id.erase(&"dmg")

func test_dual_and_burst_params_tighten_with_stacks() -> void:
	var dual := _def(&"dual", {"ability": DualWieldAbility.new()}) # 0.15, -15% per stack
	check_eq(PowerupRules.dual_spread(dual, 1), 0.15)
	check_eq(PowerupRules.dual_spread(dual, 3), 0.15 * 0.7)
	var burst := _def(&"burst", {"ability": BurstAbility.new()}) # 12 deg x4, -20% per stack, min 8
	check_eq(PowerupRules.burst_params(burst, 1).spread_degrees, 48.0)
	check_eq(PowerupRules.burst_params(burst, 4).spread_degrees, 48.0 * 0.4)

func test_inventory_merge() -> void:
	var inv := PowerupRules.empty_inventory(4)
	inv = PowerupRules.with_slot(inv, 0, &"x", 3)
	inv = PowerupRules.with_slot(inv, 1, &"x", 2)
	inv = PowerupRules.with_slot(inv, 2, &"y", 1)
	var merged := PowerupRules.merge(inv, 0, 1, 4)
	check_eq(merged[1].count, 4, "target filled to max")
	check_eq(merged[0].count, 1, "remainder stays")
	check_eq(PowerupRules.merge(inv, 0, 2, 4), inv, "different cards do not merge")
	check_eq(PowerupRules.empty_slot(merged), 3)

func test_real_defs_load() -> void:
	check_eq(PowerupDefs.ids().size(), 7, "all seven cards registered")
	for id in PowerupDefs.ids():
		check(not PowerupDefs.get_def(id).get_display_name().is_empty(), "%s has a name" % id)
	check_eq(PowerupDefs.get_def(&"dual_wield").ability_kind(), &"dual_wield")
	check(WeaponDefs.has(&"pistol") and WeaponDefs.has(&"shotgun"), "weapon defs registered")

# --- Card abilities (these use the real defs in src/entities/powerups/defs) ---

func test_shield_grows_with_stacks() -> void:
	var def := PowerupDefs.get_def(&"armor")
	var one := PowerupRules.shield_params(def, 1)
	var two := PowerupRules.shield_params(def, 2)
	check_eq(one.hp, 150.0)
	check(two.hp > one.hp, "more HP with 2 stacks")
	check_eq(two.width, one.width + 16.0, "wider per extra stack")

func test_sixth_sense_lasts_longer_and_walks_faster_with_stacks() -> void:
	var def := PowerupDefs.get_def(&"sixth_sense")
	for stacks in range(1, 5):
		var active := PowerupRules.activate([], def, stacks, 0)
		check_eq(active[0].expires_at, [15000, 21000, 27000, 33000][stacks - 1])
		check_eq(PowerupRules.modifiers(active).move_speed_mult, [0.1, 0.15, 0.2, 0.25][stacks - 1], "%d stacks" % stacks)

func test_sense_ring_bulges_towards_enemies() -> void:
	var a := SixthSenseAbility.new() # radius 48, bulge 70, range 1600
	var angles := PackedFloat32Array()
	for i in range(8):
		angles.append(TAU * i / 8) # 0 = right, 2 = down, 4 = left
	var flat := PowerupRules.sense_radii(angles, Vector2.ZERO, [], a)
	check_eq(flat[0], 48.0, "nobody near: a circle")
	check_eq(PowerupRules.sense_radii(angles, Vector2.ZERO, [Vector2(5000, 0)], a)[0], 48.0, "out of range: no bump")
	var near := PowerupRules.sense_radii(angles, Vector2.ZERO, [Vector2(400, 0)], a)
	var far := PowerupRules.sense_radii(angles, Vector2.ZERO, [Vector2(1200, 0)], a)
	check(near[0] > far[0] and far[0] > 48.0, "bigger the closer")
	check(near[0] > near[2] and near[4] < 48.5, "points at the enemy only")
	var crowd := PowerupRules.sense_radii(angles, Vector2.ZERO, [Vector2(1, 0), Vector2(1, 0), Vector2(1, 0)], a)
	check(crowd[0] <= 48.0 + 70.0 * 1.6 + 0.01, "a crowd's bump is capped")

func test_decoys_fan_out_around_the_aim() -> void:
	check_eq(PowerupRules.decoy_directions(1.0, 1, 20.0), PackedFloat32Array([1.0]), "one decoy: straight ahead")
	var three := PowerupRules.decoy_directions(0.0, 3, 20.0)
	check_eq(three.size(), 3)
	check_eq(three[1], 0.0, "the middle one goes where you aim")
	check_eq(three[0], -three[2], "symmetric")
	check_eq(rad_to_deg(three[2] - three[1]), 20.0, "fan_degrees apart")
	var four := PowerupRules.decoy_directions(0.0, 4, 20.0)
	check_eq(rad_to_deg(four[1]), -10.0, "an even count straddles the aim")

func test_decoy_card() -> void:
	var def := PowerupDefs.get_def(&"decoy")
	check_eq(def.ability_kind(), &"decoy")
	check_eq((def.ability as DecoyAbility).mimic_from_stacks, 3)

func test_rail_damage_from_the_magazine() -> void:
	var def := PowerupDefs.get_def(&"railshot")
	# Full magazines by stacks: the table in the card's design.
	var guns := {
		&"m1903": [62.5, 87.5, 112.5, 137.5],
		&"shotgun": [62.5, 87.5, 112.5, 137.5],
		&"m4": [62.5, 87.5, 112.5, 137.5],
		&"mp5": [56.25, 78.75, 101.25, 123.75],
		&"pistol": [52.0, 72.8, 93.6, 114.4],
	}
	for id in guns:
		var gun := WeaponDefs.get_def(id)
		for stacks in range(1, 5):
			check_eq(PowerupRules.rail_damage(def, stacks, gun.mag_size, gun.damage, gun.pellets), guns[id][stacks - 1], "%s, %d stacks" % [id, stacks])
	var m1903 := WeaponDefs.get_def(&"m1903")
	check_eq(PowerupRules.rail_damage(def, 3, 4, m1903.damage, 1), 4 * 55.0 * 0.45, "one round fired: less damage")
	check_eq(PowerupRules.rail_damage(def, 3, 0, m1903.damage, 1), 0.0, "empty magazine: nothing")
	check(not PowerupRules.rail_breaks_shields(def, 3), "3 stacks: a shield stops it")
	check(PowerupRules.rail_breaks_shields(def, 4), "4 stacks: shields shatter")

func test_railshot_is_one_beam() -> void:
	var def := PowerupDefs.get_def(&"railshot")
	check(not def.consume_use_on_fire, "spent by the beam only, not by ordinary shots")
	for stacks in range(1, 5):
		check_eq(PowerupRules.activate([], def, stacks, 0)[0].uses_left, 1, "%d stacks: still one beam" % stacks)

func test_swap_target_picks_closest_to_the_aim() -> void:
	var from := Vector2.ZERO
	var right := [Vector2(500, 0), Vector2(400, 150), Vector2(-300, 0)] # ahead, 20.6 deg off, behind
	check_eq(PowerupRules.swap_target(from, 0.0, right, 700.0, 15.0), 0, "straight ahead wins")
	check_eq(PowerupRules.swap_target(from, deg_to_rad(20.0), right, 700.0, 15.0), 1, "aim at the second")
	check_eq(PowerupRules.swap_target(from, PI / 2, right, 700.0, 15.0), -1, "nobody in the cone")
	check_eq(PowerupRules.swap_target(from, 0.0, [Vector2(900, 0)], 700.0, 15.0), -1, "out of reach")
	check_eq(PowerupRules.swap_target(from, 0.0, [Vector2(900, 0)], 1000.0, 15.0), 0, "more stacks reach farther")
	check_eq(PowerupRules.swap_target(from, 0.0, [Vector2(300, 100)], 700.0, 15.0), -1, "18 deg off: outside a 15 deg cone")
	check_eq(PowerupRules.swap_target(from, 0.0, [Vector2(300, 100)], 700.0, 20.0), 0, "inside a 20 deg cone")
	check_eq(PowerupRules.swap_target(from, 0.0, [Vector2(600, 2), Vector2(300, 1)], 700.0, 15.0), 1, "a near-tie: the nearer one")

func test_switcheroo_grows_with_stacks() -> void:
	var a := PowerupDefs.get_def(&"switcheroo").ability as SwitcherooAbility
	check_eq(PowerupRules.per_stack(a.reach, 1), 700.0)
	check_eq(PowerupRules.per_stack(a.reach, 4), 1600.0)
	check_eq(PowerupRules.per_stack(a.cone_degrees, 3), 25.0)
	check_eq(a.daze_from_stacks, 3)

func test_emptied_slot_is_cleared() -> void:
	var inv := PowerupRules.empty_inventory(3)
	inv = PowerupRules.with_slot(inv, 0, &"x", 1)
	inv = PowerupRules.with_slot(inv, 1, &"x", 1)
	var merged := PowerupRules.merge(inv, 0, 1, 4)
	check_eq(merged[1].count, 2, "target holds both")
	check_eq(merged[0], {"def": &"", "count": 0}, "emptied slot is a plain empty slot")
