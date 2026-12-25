extends "res://tests/test_case.gd"
## LayoutPlanner: where rooms go and the corridors between them.

const N := 0
const E := 1
const S := 2
const W := 3

## A box-shaped room with 3-tile doorways in the middle of the given sides.
func _room(id: String, origin: Vector2i, size: Vector2i, facings: Array, extra: Dictionary = {}) -> Dictionary:
	var cells := {}
	for x in range(size.x):
		for y in range(size.y):
			cells[origin + Vector2i(x, y)] = true
	var doors: Array = []
	for facing in facings:
		var door: Array[Vector2i] = []
		var along := size.x if facing == N or facing == S else size.y
		@warning_ignore("integer_division")
		var start := (along - 3) / 2
		for i in range(3):
			match facing:
				N:
					door.append(origin + Vector2i(start + i, 0))
				S:
					door.append(origin + Vector2i(start + i, size.y - 1))
				E:
					door.append(origin + Vector2i(size.x - 1, start + i))
				W:
					door.append(origin + Vector2i(0, start + i))
		doors.append({"cells": door, "facing": facing})
	@warning_ignore("integer_division")
	var room := {"id": id, "cells": cells, "anchor": origin + size / 2, "group": &"", "gated": false, "doors": doors}
	room.merge(extra, true)
	return room

func _input(rooms: Array, links: Array = [], spots: Dictionary = {}) -> Dictionary:
	return {"rooms": rooms, "links": links, "spots": spots, "settings": {"width": 3, "turn_cost": 3.0, "padding": 10, "max_detour": 1.6}}

func _link(a: String, b: String, chance := 1.0, width := 0) -> Dictionary:
	return {"a": a, "b": b, "chance": chance, "width": width}

## Rooms reachable from `start` walking over room tiles and corridor floor.
func _reachable(input: Dictionary, plan: Dictionary, start: String) -> Dictionary:
	var owner := {}
	for room in input.rooms:
		for cell in room.cells:
			owner[cell + plan.offsets[room.id]] = room.id
	var walkable: Dictionary = plan.floor.duplicate()
	for cell in owner:
		walkable[cell] = true
	var first: Vector2i = owner.keys().filter(func(c): return owner[c] == start)[0]
	var seen := {first: true}
	var todo: Array = [first]
	var rooms := {}
	while not todo.is_empty():
		var cell: Vector2i = todo.pop_back()
		if owner.has(cell):
			rooms[owner[cell]] = true
		for step in LayoutPlanner.STEPS:
			var next: Vector2i = cell + step
			if walkable.has(next) and not seen.has(next):
				seen[next] = true
				todo.append(next)
	return rooms

func test_straight_corridor_between_facing_doorways() -> void:
	var input := _input([_room("a", Vector2i(0, 0), Vector2i(9, 9), [E, S]), _room("b", Vector2i(15, 0), Vector2i(9, 9), [W])], [_link("a", "b")])
	var plan := LayoutPlanner.plan(input, 1)
	check(plan.ok, str(plan.problems))
	check_eq(plan.floor.size(), 3 * 6, "a 3-wide corridor across the 6-tile gap")
	check(plan.floor.has(Vector2i(9, 4)) and plan.floor.has(Vector2i(14, 4)), "straight across")
	check_eq(plan.doors[LayoutPlanner.door_key("a", 0)].state, LayoutPlanner.OPEN)
	check_eq(plan.doors[LayoutPlanner.door_key("b", 0)].open, [0, 1, 2], "the whole doorway is open")
	check(not plan.doors.has(LayoutPlanner.door_key("a", 1)), "the unused doorway is walled up")

func test_corridor_goes_around_a_room() -> void:
	var rooms := [
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E]),
		_room("block", Vector2i(14, -4), Vector2i(8, 17), [N]),
		_room("c", Vector2i(28, 0), Vector2i(9, 9), [W]),
	]
	var input := _input(rooms, [_link("a", "c"), _link("block", "c")])
	var plan := LayoutPlanner.plan(input, 2)
	check(plan.ok, str(plan.problems))
	for room in rooms:
		for cell in room.cells:
			check(not plan.floor.has(cell) and not plan.walls.has(cell), "corridors never cut into %s" % room.id)
	check(_reachable(input, plan, "a").has("c"), "a reaches c")

func test_unlinked_rooms_are_connected_anyway() -> void:
	var input := _input([
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E, S]),
		_room("b", Vector2i(20, 0), Vector2i(9, 9), [W, S]),
		_room("c", Vector2i(10, 20), Vector2i(9, 9), [N, E, W]),
	], [_link("a", "b", 0.0)])
	for seed_value in range(5):
		var plan := LayoutPlanner.plan(input, seed_value)
		check(plan.ok, "seed %d: %s" % [seed_value, plan.problems])
		check_eq(_reachable(input, plan, "a").size(), 3, "seed %d: every room reachable" % seed_value)
		check(plan.links.all(func(l): return l[2]), "the 0%% link never comes; the corridors are added ones")

func test_link_chance() -> void:
	var input := _input([_room("a", Vector2i(0, 0), Vector2i(9, 9), [E, S]), _room("b", Vector2i(15, 0), Vector2i(9, 9), [W, S])],
		[_link("a", "b"), _link("a", "b", 0.5)])
	var doubled := 0
	for seed_value in range(40):
		var plan := LayoutPlanner.plan(input, seed_value)
		if plan.links.size() == 2:
			doubled += 1
	check(doubled > 5 and doubled < 35, "the 50%% link came %d times in 40" % doubled)

func test_swap_group_trades_places() -> void:
	var rooms := [
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E, W, N], {"group": &"g"}),
		_room("b", Vector2i(30, 0), Vector2i(9, 9), [W, E, N], {"group": &"g"}),
		_room("hub", Vector2i(15, 0), Vector2i(9, 9), [E, W, S]),
	]
	var input := _input(rooms, [_link("a", "hub"), _link("b", "hub")], {&"g": [Vector2i(19, 25)]})
	var moved := {}
	for seed_value in range(30):
		var plan := LayoutPlanner.plan(input, seed_value)
		check(plan.ok, "seed %d: %s" % [seed_value, plan.problems])
		check_eq(plan.offsets["hub"], Vector2i.ZERO, "rooms outside the group stay")
		moved[plan.offsets["a"]] = true
		check(plan.offsets["a"] != plan.offsets["b"] + Vector2i(30, 0) or plan.offsets["a"] == plan.offsets["b"], "two rooms never share a place")
	check_eq(moved.size(), 3, "a lands on each of the three places")
	check_eq(var_to_str(LayoutPlanner.plan(input, 7)), var_to_str(LayoutPlanner.plan(input, 7)), "same seed, same layout")

func test_semi_permanent_room_gets_a_gate() -> void:
	var input := _input([
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E]),
		_room("table", Vector2i(15, 0), Vector2i(9, 9), [W, S], {"gated": true}),
		_room("c", Vector2i(15, 15), Vector2i(9, 9), [N, W]),
	], [_link("a", "c")])
	var plan := LayoutPlanner.plan(input, 3)
	check(plan.ok, str(plan.problems))
	var states: Array = [plan.doors.get(LayoutPlanner.door_key("table", 0), {}).get("state"), plan.doors.get(LayoutPlanner.door_key("table", 1), {}).get("state")]
	check(states.has(LayoutPlanner.GATE), "a gate into the closed room: %s" % [states])
	check(not states.has(LayoutPlanner.OPEN), "never an open way in")

func test_a_closed_room_is_no_way_through() -> void:
	# a and c only share the closed room: they still get a corridor of their own.
	var input := _input([
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E, S]),
		_room("table", Vector2i(15, 0), Vector2i(9, 9), [W, E], {"gated": true}),
		_room("c", Vector2i(30, 0), Vector2i(9, 9), [W, S]),
	], [_link("a", "table"), _link("table", "c")])
	for seed_value in range(5):
		var plan := LayoutPlanner.plan(input, seed_value)
		check(plan.ok, str(plan.problems))
		check(plan.links.any(func(l): return [l[0], l[1]] == ["a", "c"] or [l[0], l[1]] == ["c", "a"]), "seed %d: a way round the closed room: %s" % [seed_value, plan.links])

func test_overlapping_rooms_are_a_problem() -> void:
	var plan := LayoutPlanner.plan(_input([_room("a", Vector2i(0, 0), Vector2i(9, 9), [E]), _room("b", Vector2i(5, 5), Vector2i(9, 9), [W])]), 1)
	check(not plan.ok)
	check(str(plan.problems).contains("overlap"), str(plan.problems))

func test_long_way_round_is_dropped_for_closer_rooms() -> void:
	# a's only doorway faces away from c: the a-c corridor would loop round a
	# long way. The link is dropped and a gets a short corridor to b instead.
	var rooms := [
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [W]),
		_room("b", Vector2i(-14, 0), Vector2i(9, 9), [E, S]),
		_room("c", Vector2i(30, 0), Vector2i(9, 9), [W, S]),
	]
	var input := _input(rooms, [_link("a", "c")])
	input.settings.max_detour = 1.0
	var plan := LayoutPlanner.plan(input, 1)
	check(plan.ok, str(plan.problems))
	check(not plan.links.any(func(l): return l[0] == "a" and l[1] == "c" and not l[2]), "the long a-c corridor is not carved")
	check(plan.links.any(func(l): return "a" in [l[0], l[1]] and "b" in [l[0], l[1]]), "a joins its neighbour b: %s" % [plan.links])
	check_eq(_reachable(input, plan, "a").size(), 3, "every room still reachable")
	input.settings.max_detour = 5.0
	var relaxed := LayoutPlanner.plan(input, 1)
	check(relaxed.links.any(func(l): return l[0] == "a" and l[1] == "c" and not l[2]), "with a high Max Detour the link stays")

func test_link_width_and_wide_doorways() -> void:
	var wide := _room("b", Vector2i(15, 0), Vector2i(9, 9), [W])
	# A 5-tile doorway on b; the corridor is only 3 wide.
	wide.doors[0].cells = [Vector2i(15, 2), Vector2i(15, 3), Vector2i(15, 4), Vector2i(15, 5), Vector2i(15, 6)]
	var input := _input([_room("a", Vector2i(0, 0), Vector2i(9, 9), [E]), wide], [_link("a", "b")])
	var plan := LayoutPlanner.plan(input, 1)
	check_eq(plan.doors[LayoutPlanner.door_key("b", 0)].open, [1, 2, 3], "the middle 3 tiles stay open, the rest is walled up")
	var five := LayoutPlanner.plan(_input([_room("a", Vector2i(0, 0), Vector2i(9, 9), [E]), _room("b", Vector2i(15, 0), Vector2i(9, 9), [W])], [_link("a", "b", 1.0, 5)]), 1)
	check_eq(five.floor.size(), 5 * 6, "a 5-wide corridor across the 6-tile gap")

## Every peer must plan the same layout: swap groups go in alphabetical order,
## never in StringName order (Godot orders those by memory address).
func test_swap_groups_in_alphabetical_order() -> void:
	var names: Array = [StringName("zz_side_%d" % Time.get_ticks_usec()), StringName("aa_corner_%d" % Time.get_ticks_usec()), &"mm_table"]
	var sorted := LayoutPlanner.sorted_names(names)
	check(String(sorted[0]).begins_with("aa_") and String(sorted[1]) == "mm_table" and String(sorted[2]).begins_with("zz_"), "alphabetical: %s" % [sorted])


# --- Map-wide tools ------------------------------------------------------------------

## Three rooms in a row, b in the middle.
func _row() -> Array:
	return [
		_room("a", Vector2i(-20, 0), Vector2i(9, 9), [E, N, S]),
		_room("b", Vector2i(0, 0), Vector2i(9, 9), [W, E, N, S]),
		_room("c", Vector2i(20, 0), Vector2i(9, 9), [W, N, S]),
	]

func test_spread_moves_rooms_apart_or_together() -> void:
	var input := _input(_row(), [_link("a", "b"), _link("b", "c")])
	input.settings.spread_min = 1.5
	input.settings.spread_max = 1.5
	var plan := LayoutPlanner.plan(input, 1)
	check(plan.ok, str(plan.problems))
	check_eq(plan.spread, 1.5, "spread as asked")
	check_eq(plan.offsets.a, Vector2i(-10, 0), "a moves out: 20 tiles from the middle become 30")
	check_eq(plan.offsets.c, Vector2i(10, 0), "and c the other way")
	check_eq(plan.offsets.b, Vector2i.ZERO, "the middle room stays")
	input.settings.spread_min = 0.5
	input.settings.spread_max = 0.5
	var pulled := LayoutPlanner.plan(input, 1)
	check(pulled.ok, "pulled together but never into each other: %s" % [pulled.problems])
	check(pulled.offsets.a.x > 0 and pulled.offsets.c.x < 0, "a and c come closer (%s, %s)" % [pulled.offsets.a, pulled.offsets.c])
	var squeezed := _input(_row(), [_link("a", "b"), _link("b", "c")])
	squeezed.settings.spread_min = 0.1
	squeezed.settings.spread_max = 0.1
	squeezed.settings.min_gap = 4
	var tight := LayoutPlanner.plan(squeezed, 1)
	check(tight.ok, str(tight.problems))
	check_eq(_gap(squeezed.rooms, tight.offsets), 4, "squeezed harder than fits: each stops 4 tiles from the next")
	squeezed.settings.min_gap = 8
	check_eq(_gap(squeezed.rooms, LayoutPlanner.plan(squeezed, 1).offsets), 8, "or as far as the map asks")

## The fewest empty tiles between any two rooms (as offset).
func _gap(rooms: Array, offsets: Dictionary) -> int:
	var best := 1 << 20
	for i in range(rooms.size()):
		for j in range(i + 1, rooms.size()):
			for a in rooms[i].cells:
				for b in rooms[j].cells:
					var d: Vector2i = (b + offsets[rooms[j].id]) - (a + offsets[rooms[i].id])
					best = mini(best, maxi(absi(d.x), absi(d.y)) - 1)
	return best

func test_max_corridor_length() -> void:
	# a-c is linked; their corridor would be about 30 tiles, a-b and b-c 10.
	var input := _input(_row(), [_link("a", "c")])
	input.settings.max_detour = 5.0
	var free := LayoutPlanner.plan(input, 1)
	check(free.links.any(func(l): return l[0] == "a" and l[1] == "c"), "no limit: the long a-c corridor")
	check(free.longest >= 25, "longest %d" % free.longest)
	input.settings.max_length = 15
	var capped := LayoutPlanner.plan(input, 1)
	check(capped.ok, str(capped.problems))
	check(not capped.links.any(func(l): return "a" in [l[0], l[1]] and "c" in [l[0], l[1]]), "capped: no a-c corridor: %s" % [capped.links])
	check(capped.longest <= 15, "nothing longer than 15 (%d)" % capped.longest)
	check_eq(_reachable(input, capped, "a").size(), 3, "every room still reachable")
	check_eq(capped.too_long, 0, "none had to be longer")

func test_extra_corridors_add_loops() -> void:
	var rooms := [
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E, S]),
		_room("b", Vector2i(15, 0), Vector2i(9, 9), [W, S]),
		_room("c", Vector2i(0, 15), Vector2i(9, 9), [N, E]),
		_room("d", Vector2i(15, 15), Vector2i(9, 9), [N, W]),
	]
	var input := _input(rooms, [_link("a", "b"), _link("b", "d"), _link("d", "c")])
	var plain := LayoutPlanner.plan(input, 3)
	check_eq(plain.links.size(), 3, "just the links")
	input.settings.extra_min = 1
	input.settings.extra_max = 1
	var looped := LayoutPlanner.plan(input, 3)
	check(looped.ok, str(looped.problems))
	check_eq(looped.links.size(), 4, "one extra corridor: %s" % [looped.links])
	var added: Array = looped.links.filter(func(l): return l[2])
	check(added.size() == 1 and not plain.links.any(func(l): return l[0] in added[0] and l[1] in added[0]), "between rooms not joined before: %s" % [looped.links])

func test_optional_rooms() -> void:
	var rooms := _row()
	rooms[2].chance = 0.0
	var input := _input(rooms, [_link("a", "b"), _link("b", "c")])
	var plan := LayoutPlanner.plan(input, 1)
	check(plan.ok, "a link to a left-out room is no problem: %s" % [plan.problems])
	check_eq(plan.skipped, ["c"], "chance 0: always left out")
	check(not plan.links.any(func(l): return "c" in [l[0], l[1]]), "no corridor to it")
	check(not plan.doors.keys().any(func(k): return k.begins_with("c:")), "nor doorways")
	var seen := 0
	rooms[2].chance = 0.5
	for seed_value in range(1, 101):
		if not LayoutPlanner.plan(_input(rooms, [_link("a", "b"), _link("b", "c")]), seed_value).skipped.has("c"):
			seen += 1
	check(seen > 30 and seen < 70, "chance 0.5: there in about half (%d of 100)" % seen)

func test_shuffle_off_keeps_painted_places() -> void:
	var rooms := [
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E], {"group": &"g"}),
		_room("b", Vector2i(20, 0), Vector2i(9, 9), [W], {"group": &"g"}),
	]
	var input := _input(rooms, [_link("a", "b")])
	input.settings.shuffle = false
	for seed_value in range(1, 11):
		var plan := LayoutPlanner.plan(input, seed_value)
		check(plan.offsets.a == Vector2i.ZERO and plan.offsets.b == Vector2i.ZERO, "seed %d: stays put" % seed_value)

## A room never trades into a place where all its doorways face off the map.
func test_shuffle_keeps_doorways_facing_in() -> void:
	var rooms := [
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E], {"group": &"g"}),
		_room("b", Vector2i(30, 0), Vector2i(9, 9), [W, E], {"group": &"g"}),
		_room("hub", Vector2i(15, 0), Vector2i(9, 9), [E, W]),
	]
	var input := _input(rooms, [_link("a", "hub"), _link("b", "hub")])
	for seed_value in range(20):
		var plan := LayoutPlanner.plan(input, seed_value)
		check_eq(plan.offsets["a"], Vector2i.ZERO, "seed %d: a (one doorway, east) never goes to the east end" % seed_value)

## Links join places: rooms that trade places take over the links drawn there.
func test_links_follow_the_places() -> void:
	var rooms := [
		_room("a", Vector2i(0, 0), Vector2i(9, 9), [E, W, N, S], {"group": &"g"}),
		_room("b", Vector2i(40, 0), Vector2i(9, 9), [E, W, N, S], {"group": &"g"}),
		_room("hub", Vector2i(14, 0), Vector2i(9, 9), [E, W]),
	]
	var input := _input(rooms, [_link("a", "hub")]) # only the west place is linked to the hub
	input.settings.max_detour = 1.0
	for seed_value in range(20):
		var plan := LayoutPlanner.plan(input, seed_value)
		var west: String = "a" if plan.offsets["a"] == Vector2i.ZERO else "b"
		check(plan.links.any(func(l): return not l[2] and west in [l[0], l[1]] and "hub" in [l[0], l[1]]),
			"seed %d: the drawn corridor joins the hub to the room in the west place (%s): %s" % [seed_value, west, plan.links])
