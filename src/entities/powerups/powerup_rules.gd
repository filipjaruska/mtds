extends RefCounted
class_name PowerupRules
## Pure card logic. Time comes in as `now` (msec).
##
## Active powerup entry: {def: StringName, stacks: int, expires_at: int,
##   duration_msec: int, uses_left: int}
##   uses_left -1 = no limit.
## Inventory: Array of {def, count}; empty slot = def &"". Merged slots play all
## their cards at once as stacks.

# --- Stacking -----------------------------------------------------------------

## 1.0 at one stack.
static func stack_scale(def: PowerupDef, stacks: int) -> float:
	if stacks <= 1:
		return 1.0
	return def.stack_multiplier + (stacks - 1) * def.stack_bonus_per_card

static func max_uses(def: PowerupDef, stacks: int) -> int:
	if def.max_uses <= 0:
		return -1
	return def.max_uses + maxi(stacks - 1, 0) * def.uses_per_stack

static func duration_msec(def: PowerupDef, stacks: int) -> int:
	return int((def.duration + maxi(stacks - 1, 0) * def.duration_per_stack) * 1000.0)

## Index 0 = one stack; past the end the last value holds.
static func per_stack(values: PackedFloat32Array, stacks: int) -> float:
	if values.is_empty():
		return 0.0
	return values[clampi(stacks, 1, values.size()) - 1]

static func activation_stacks(def: PowerupDef, inventory_count: int) -> int:
	return clampi(inventory_count, 1, def.max_stack_count)

# --- Active powerups ----------------------------------------------------------

static func new_entry(def: PowerupDef, stacks: int, now: int) -> Dictionary:
	var clamped := clampi(stacks, 1, def.max_stack_count)
	var length := duration_msec(def, clamped)
	return {
		"def": def.id,
		"stacks": clamped,
		"expires_at": now + length,
		"duration_msec": length,
		"uses_left": max_uses(def, clamped),
	}

static func find(active: Array, def_id: StringName) -> Dictionary:
	for entry in active:
		if entry.def == def_id:
			return entry
	return {}

## Re-activating refreshes it and adds stacks (capped).
static func activate(active: Array, def: PowerupDef, stacks: int, now: int) -> Array:
	var next := without(active, def.id)
	var existing := find(active, def.id)
	var total := stacks
	if not existing.is_empty():
		total = existing.stacks + stacks
	next.append(new_entry(def, total, now))
	return next

static func without(active: Array, def_id: StringName) -> Array:
	return active.filter(func(entry): return entry.def != def_id)

static func expired_ids(active: Array, now: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in active:
		if now >= entry.expires_at or entry.uses_left == 0:
			out.append(entry.def)
	return out

## Entries at 0 uses show up in expired_ids().
static func consume_use(active: Array, def_id: StringName) -> Array:
	var next: Array = []
	for entry in active:
		if entry.def == def_id and entry.uses_left > 0:
			var updated: Dictionary = entry.duplicate()
			updated.uses_left -= 1
			next.append(updated)
		else:
			next.append(entry)
	return next

static func remaining_fraction(entry: Dictionary, now: int) -> float:
	var length := int(entry.get("duration_msec", 0))
	if length <= 0:
		return 0.0
	return clampf((entry.expires_at - now) / float(length), 0.0, 1.0)

static func modifiers(active: Array) -> Dictionary:
	var out := {}
	for entry in active:
		var def := PowerupDefs.get_def(entry.def)
		if def == null:
			continue
		var scale := stack_scale(def, entry.stacks)
		var values := def.modifier_values()
		for key in values:
			out[key] = out.get(key, 0.0) + float(values[key]) * scale
	return out

static func entry_with_ability(active: Array, ability: StringName) -> Dictionary:
	for entry in active:
		var def := PowerupDefs.get_def(entry.def)
		if def and def.ability_kind() == ability:
			return entry
	return {}

static func dual_spread(def: PowerupDef, stacks: int) -> float:
	var a := def.ability as DualWieldAbility
	var reduction := a.spread_reduction_per_stack * maxi(stacks - 1, 0)
	return a.spread * maxf(1.0 - reduction, 0.0)

## {spread_degrees, shots_per_second}
static func burst_params(def: PowerupDef, stacks: int) -> Dictionary:
	var a := def.ability as BurstAbility
	var base := a.spread_degrees * a.spread_multiplier
	var reduction := a.spread_reduction_per_stack * maxi(stacks - 1, 0)
	return {
		"spread_degrees": maxf(base * (1.0 - reduction), a.min_spread_degrees),
		"shots_per_second": a.shots_per_second,
	}

# --- Card abilities -------------------------------------------------------------

## Riot Shield: {hp, width, distance}.
static func shield_params(def: PowerupDef, stacks: int) -> Dictionary:
	var a := def.ability as RiotShieldAbility
	return {
		"hp": a.hp * stack_scale(def, stacks),
		"width": a.width + a.width_per_stack * maxi(stacks - 1, 0),
		"distance": a.distance,
	}

static func rail_damage(def: PowerupDef, stacks: int, rounds_left: int, shot_damage: float, pellets: int) -> float:
	var a := def.ability as RailshotAbility
	var mag := minf(maxi(rounds_left, 0) * shot_damage * maxi(pellets, 1), a.mag_damage_cap)
	return mag * per_stack(a.conversion, stacks)

static func rail_breaks_shields(def: PowerupDef, stacks: int) -> bool:
	return stacks >= (def.ability as RailshotAbility).breaks_shields_from_stacks

## Sixth Sense: ring radius at each angle. Closer targets make bigger bumps.
static func sense_radii(angles: PackedFloat32Array, from: Vector2, targets: Array, a: SixthSenseAbility) -> PackedFloat32Array:
	var bumps: Array[Vector2] = [] # (direction angle, height)
	for target: Vector2 in targets:
		var closeness := 1.0 - from.distance_to(target) / maxf(a.sense_range, 1.0)
		if closeness > 0.0:
			bumps.append(Vector2((target - from).angle(), a.bulge * closeness))
	var width := deg_to_rad(maxf(a.bulge_width_degrees, 1.0))
	var out := PackedFloat32Array()
	out.resize(angles.size())
	for i in range(angles.size()):
		var extra := 0.0
		for bump in bumps:
			var off := angle_difference(angles[i], bump.x)
			extra += bump.y * exp(-(off * off) / (2.0 * width * width))
		out[i] = a.base_radius + minf(extra, a.bulge * a.max_bulge_factor)
	return out

## Decoy run directions, fanned around `aim`.
static func decoy_directions(aim: float, count: int, fan_degrees: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in range(maxi(count, 0)):
		out.append(aim + deg_to_rad(fan_degrees) * (i - (count - 1) * 0.5))
	return out

## Switcheroo: index of the candidate closest to the aim within reach and cone,
## nearer one on a near-tie. -1 = nobody.
static func swap_target(from: Vector2, aim: float, candidates: Array, reach: float, cone_degrees: float) -> int:
	const TIE := 0.02 # radians, about a degree
	var best := -1
	var best_angle := INF
	var best_distance := INF
	for i in range(candidates.size()):
		var to: Vector2 = candidates[i] - from
		var distance := to.length()
		if distance > reach or distance < 1.0:
			continue
		var off := absf(angle_difference(aim, to.angle()))
		if off > deg_to_rad(cone_degrees):
			continue
		if off < best_angle - TIE or (off < best_angle + TIE and distance < best_distance):
			best = i
			best_angle = minf(off, best_angle)
			best_distance = distance
	return best

# --- Inventory ----------------------------------------------------------------

static func empty_inventory(slots: int) -> Array:
	var out: Array = []
	for i in range(slots):
		out.append({"def": &"", "count": 0})
	return out

static func empty_slot(inventory: Array) -> int:
	for i in range(inventory.size()):
		if inventory[i].def == &"":
			return i
	return -1

static func with_slot(inventory: Array, index: int, def_id: StringName, count: int) -> Array:
	var next := inventory.duplicate(true)
	next[index] = {"def": def_id, "count": 0 if def_id == &"" else count}
	return next

## Slot for a card given by an event: an empty slot, else the same card, else
## the smallest stack with room (it becomes that card). -1 = lost.
static func slot_for_given_card(inventory: Array, def_id: StringName, max_stacks: Dictionary) -> int:
	var empty := empty_slot(inventory)
	if empty >= 0:
		return empty
	var best := -1
	for i in range(inventory.size()):
		var slot: Dictionary = inventory[i]
		if slot.count >= int(max_stacks.get(slot.def, 1)):
			continue
		if slot.def == def_id:
			return i
		if best < 0 or slot.count < inventory[best].count:
			best = i
	return best

static func merge(inventory: Array, source: int, target: int, max_stack: int) -> Array:
	var from: Dictionary = inventory[source]
	var to: Dictionary = inventory[target]
	if source == target or from.def == &"" or from.def != to.def or to.count >= max_stack:
		return inventory
	var moved := mini(from.count, max_stack - to.count)
	var next := with_slot(inventory, target, to.def, to.count + moved)
	var left: int = from.count - moved
	return with_slot(next, source, from.def if left > 0 else &"", left)
