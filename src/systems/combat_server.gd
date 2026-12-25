extends Node
class_name CombatServer
## Host-authoritative shooting. Every map has one, named "Combat".
## The shooter draws its tracers right away and asks the host; the host checks
## the shot against its own copy of the shooter, raycasts and applies damage.
## Lag compensation: the others are checked where the shooter saw them (Rewind).
## Raycasts run in _physics_process (physics space is only safe there).

const RULES: GameRules = preload("res://src/game_rules.tres")
const HITBOX_LAYER := 2 # physics layer 2 "hitboxes"
const WALL_LAYER := 4 # physics layer 3 "walls" (map TileSets use this)
const SHIELD_LAYER := RiotShield.SHIELD_LAYER # physics layer 4 "shields"
const NPC_LAYER := 16 # physics layer 5 "npcs"
const WATER_LAYER := 32 # physics layer 6 "water": blocks walking, not shots
const SIGHT_LAYER := 64 # physics layer 7 "sight": blocks only fog of war
## Group for things that can be hit: they need take_hit(amount, shooter_id) and is_hittable().
const SHOOTABLE := &"shootable"
## How far a shot may start from where the host sees the shooter.
const MAX_ORIGIN_DISTANCE := 150.0
## Anti-spam limit. Dual-wielded bursts reach 36/s, keep it above that.
const MAX_SHOTS_PER_SECOND := 50
## A slow frame can fire several burst shots in one request.
const MAX_SHOTS_PER_REQUEST := 4
## Must match the hitbox in player.tscn.
const HITBOX_RADIUS := 26.0
## Clients get this many px of leeway dodging slowed shots (the host sees them late).
const REMOTE_DODGE_GRACE := 8.0
## Steps a shot on its way takes each physics tick.
const FLIGHT_STEPS := 3
## One-cut weapons against NPCs and targets.
const ONE_CUT_DAMAGE := 1000000.0

var _pending: Array[Dictionary] = []
## While a shot is checked: the others where its shooter saw them.
var _rewind: Rewind
var _recent_shots: Dictionary = {} # peer id -> Array of msec timestamps
var _swings: Dictionary = {} # peer id -> [{t, dual}]
var _rails: Dictionary = {} # peer id -> expires_at of the Railshot already fired
const RAIL_SCENE := preload("res://src/entities/weapons/fx/rail.tscn")
## Every peer: the host's word on a bullet drawn hitting a player.
signal hit_told(shooter_id: int, landed: bool)

## Every peer: bullets drawn hitting a player wait here for the host's word.
var confirms := HitConfirms.new()
## This peer's trigger pulls, numbered for HitConfirms keys.
var _shots_fired := 0
var _npc_shots := 0 # host

## Called on the shooting player's machine for every trigger pull.
func fire(shooter: Node2D, origin: Vector2, rotations: PackedFloat32Array, def_id: StringName, max_range: float) -> void:
	var seen := NetClock.render_time()
	var fired := NetClock.now()
	var from := shooter.global_position
	_shots_fired += 1
	_pending.append({"kind": &"predict", "shooter": shooter, "origin": origin, "rotations": rotations, "range": max_range, "def": def_id,
		"seen": seen, "shot": _shots_fired})
	if multiplayer.is_server():
		_queue_resolve(multiplayer.get_unique_id(), origin, rotations, def_id, seen, fired, from, _shots_fired)
	else:
		request_fire.rpc_id(1, origin, rotations, def_id, seen, fired, from, _shots_fired)

## `seen`: the match time the shooter drew the others at; `fired`: when it
## pulled the trigger (below zero: now); `from`: where it stood (shots are
## traced from there, see cast_piercing); `shot`: its number (HitConfirms).
@rpc("any_peer", "reliable")
func request_fire(origin: Vector2, rotations: PackedFloat32Array, def_id: StringName, seen: float = -1.0, fired: float = -1.0,
		from: Vector2 = Vector2.INF, shot: int = -1) -> void:
	if multiplayer.is_server():
		_queue_resolve(multiplayer.get_remote_sender_id(), origin, rotations, def_id, seen, fired, from, shot)

func _queue_resolve(shooter_id: int, origin: Vector2, rotations: PackedFloat32Array, def_id: StringName, seen: float, fired: float,
		from: Vector2 = Vector2.INF, shot: int = -1) -> void:
	_pending.append({"kind": &"resolve", "shooter_id": shooter_id, "origin": origin, "rotations": rotations, "def": def_id,
		"seen": seen, "fired": fired, "from": from, "shot": shot, "due": _due(shooter_id)})

## Where the shooter stood: as it says, unless that's far from where the host
## sees it (the host's view trails a moving shooter by its ping).
static func shooter_spot(said: Vector2, host_view: Vector2, max_distance: float) -> Vector2:
	return said if said.is_finite() and said.distance_to(host_view) <= max_distance else host_view

## The host's own shots wait as long as the others' take to arrive (NetClock.host_lag).
func _due(shooter_id: int) -> float:
	return NetClock.now() + (NetClock.host_lag() if shooter_id == multiplayer.get_unique_id() else 0.0)

## Alive, or died after pulling the trigger (the shot was on its way): trades count.
static func fired_in_time(alive: bool, died_at: float, fired: float, now: float) -> bool:
	if alive:
		return true
	return fired >= 0.0 and fired <= died_at and now - died_at <= Rewind.MAX_BACK

## Shooter's machine. The card entry is read now because the spent card is
## gone from the active list before the next physics step.
func fire_rail(shooter: Node2D, origin: Vector2, rotation: float, def_id: StringName, rounds: int) -> void:
	var entry := _rail_entry(shooter)
	if entry.is_empty():
		return
	var seen := NetClock.render_time()
	var fired := NetClock.now()
	_pending.append({"kind": &"rail_predict", "shooter": shooter, "origin": origin, "rotation": rotation, "entry": entry, "seen": seen})
	if multiplayer.is_server():
		_queue_rail(multiplayer.get_unique_id(), origin, rotation, def_id, rounds, seen, fired)
	else:
		request_rail.rpc_id(1, origin, rotation, def_id, rounds, seen, fired)

@rpc("any_peer", "reliable")
func request_rail(origin: Vector2, rotation: float, def_id: StringName, rounds: int, seen: float = -1.0, fired: float = -1.0) -> void:
	if multiplayer.is_server():
		_queue_rail(multiplayer.get_remote_sender_id(), origin, rotation, def_id, rounds, seen, fired)

func _queue_rail(shooter_id: int, origin: Vector2, rotation: float, def_id: StringName, rounds: int, seen: float, fired: float) -> void:
	var shooter := _find_player(shooter_id)
	var entry := _rail_entry(shooter) if shooter else {}
	if entry.is_empty():
		return # no Railshot active in the host's view
	_pending.append({"kind": &"rail", "shooter_id": shooter_id, "origin": origin, "rotation": rotation, "def": def_id, "rounds": rounds,
		"entry": entry, "seen": seen, "fired": fired, "due": _due(shooter_id)})

## Host: shots in flight, slowed by hazes.
## {start, dir, speed, shooter, travelled, elapsed, events: [{reach, fire, due, track, at_due}]}
var _flights: Array = []

func _physics_process(delta: float) -> void:
	# Finer than a tick (a bullet covers 50 px in one), so shots slow down in a
	# haze and arrive when the drawn ones do.
	for i in range(FLIGHT_STEPS):
		_step_flights(delta / FLIGHT_STEPS)
	var batch := _pending
	_pending = []
	var now := NetClock.now()
	for item in batch:
		if item.get("due", 0.0) > now:
			_pending.append(item) # the host's own, waiting (see _due)
			continue
		var shooter = item.shooter if item.has("shooter") else _find_player(item.shooter_id)
		if not is_instance_valid(shooter):
			continue
		# Everyone else where this shooter saw them; predictions use this peer's own view.
		_rewind = Rewind.to(get_tree(), Rewind.time_for(item.seen, NetClock.now()), shooter)
		match item.kind:
			&"predict":
				_predict(item)
			&"rail_predict":
				_predict_rail(item)
			&"rail":
				_resolve_rail(item)
			_:
				_resolve(item)
		_rewind.undo()
		_rewind = null

func _predict(item: Dictionary) -> void:
	var shooter: Node2D = item.shooter
	if not is_instance_valid(shooter):
		return
	var space := shooter.get_world_2d().direct_space_state
	var exclude := _exclude_for(shooter)
	var holder: WeaponHolder = shooter.get_weapon_holder()
	if WeaponDefs.has(item.def) and WeaponDefs.get_def(item.def).melee:
		return # a blade has no bullet; the swing is drawn by its WeaponView
	var pierce: int = holder.stats_for(item.def).pierce if holder and WeaponDefs.has(item.def) else 0
	var speed: float = WeaponDefs.get_def(item.def).bullet_speed if WeaponDefs.has(item.def) else BulletFx.DEFAULT_SPEED
	var look: PackedScene = WeaponDefs.get_def(item.def).bullet_scene if WeaponDefs.has(item.def) else null
	for i in range(item.rotations.size()):
		var hit := cast_piercing(space, item.origin, item.rotations[i], item.range, exclude, pierce, shooter.global_position)
		BulletFx.spawn(get_parent(), item.origin, hit.end, hit.impact, speed, look, confirms,
			HitConfirms.key(multiplayer.get_unique_id(), item.shot, i))

func _resolve(item: Dictionary) -> void:
	var shooter_id: int = item.shooter_id
	var shooter := _find_player(shooter_id)
	if shooter == null:
		return
	var holder: WeaponHolder = shooter.get_weapon_holder()
	var health: HealthComponent = shooter.get_health_component()
	var def := WeaponDefs.get_def(item.def)
	if holder == null or health == null or def == null or health.pocketed \
			or not fired_in_time(health.in_play(), health.died_at, item.fired, NetClock.now()):
		return
	if PeaceZone.covers(shooter):
		return # no fighting here (the owner's game stops the trigger too)
	var shot_count := ceili(item.rotations.size() / float(def.pellets))
	if not holder.has_weapon(def.id) or item.rotations.is_empty() or shot_count > MAX_SHOTS_PER_REQUEST:
		return
	if not _within_budget(shooter_id, shot_count, Time.get_ticks_msec()):
		return

	var origin: Vector2 = item.origin
	if origin.distance_to(shooter.global_position) > MAX_ORIGIN_DISTANCE:
		origin = shooter.global_position
	var from := shooter_spot(item.get("from", Vector2.INF), shooter.global_position, MAX_ORIGIN_DISTANCE)
	if def.health_cost > 0.0:
		if health.current_health <= def.health_cost:
			return # too weak to pay for the shot
		health.pay_health(def.health_cost * shot_count)
	# Damage comes from the host's view of the shooter's modifiers, not the request.
	var stats := holder.stats_for(def.id)
	var space := shooter.get_world_2d().direct_space_state
	var exclude := _exclude_for(shooter)
	if stats.melee:
		_resolve_swing(shooter, shooter_id, def.id, holder.is_dual_wield_active(), item.rotations[0], stats, space, exclude, from)
		return
	_shoot(origin, item.rotations, def, stats, exclude, space, shooter_id, from, item.get("shot", -1),
		Rewind.time_for(item.seen, NetClock.now()))
	_copy_to_decoys(shooter, shooter_id, def.id, item.rotations)

## Host: the shooter's decoys that copy shots fire harmless copies (Decoy card).
func _copy_to_decoys(shooter: Node2D, shooter_id: int, def_id: StringName, rotations: PackedFloat32Array) -> void:
	var decoys := CardEffects.decoys_of(get_tree(), shooter_id)
	if decoys.is_empty():
		return
	var aim: float = shooter.get_player_controller().global_rotation
	var offsets := PackedFloat32Array()
	for rot in rotations:
		offsets.append(angle_difference(aim, rot))
	for decoy in decoys:
		decoy.copy_shot(def_id, offsets)

# --- Railshot -----------------------------------------------------------------------

func _predict_rail(item: Dictionary) -> void:
	var shooter: Node2D = item.shooter
	var entry: Dictionary = item.entry
	if not is_instance_valid(shooter):
		return
	var def := PowerupDefs.get_def(entry.def)
	var a := def.ability as RailshotAbility
	var hit := cast_rail(shooter.get_world_2d().direct_space_state, item.origin, item.rotation, a.beam_range,
		_exclude_for(shooter), PowerupRules.rail_breaks_shields(def, entry.stacks))
	_spawn_rail(item.origin, hit.end, hit.impact, a.beam_speed)

## Host: validates against its own view of the shooter, then lands the beam.
func _resolve_rail(item: Dictionary) -> void:
	var shooter_id: int = item.shooter_id
	var shooter := _find_player(shooter_id)
	if shooter == null:
		return
	var holder: WeaponHolder = shooter.get_weapon_holder()
	var health: HealthComponent = shooter.get_health_component()
	var weapon := WeaponDefs.get_def(item.def)
	var entry: Dictionary = item.entry
	if holder == null or health == null or weapon == null or weapon.melee or health.pocketed \
			or not fired_in_time(health.in_play(), health.died_at, item.fired, NetClock.now()):
		return
	if PeaceZone.covers(shooter) or not holder.has_weapon(weapon.id):
		return
	if _rails.get(shooter_id, -1) == entry.expires_at:
		return # one beam per Railshot
	if not _within_budget(shooter_id, 1, Time.get_ticks_msec()):
		return
	_rails[shooter_id] = entry.expires_at
	var origin: Vector2 = item.origin
	if origin.distance_to(shooter.global_position) > MAX_ORIGIN_DISTANCE:
		origin = shooter.global_position
	var card := PowerupDefs.get_def(entry.def)
	var a := card.ability as RailshotAbility
	var stats := holder.stats_for(weapon.id)
	var rounds := clampi(int(item.rounds), 0, weapon.mag_size)
	var damage := PowerupRules.rail_damage(card, entry.stacks, rounds, stats.damage, stats.pellets)
	var hit := cast_rail(shooter.get_world_2d().direct_space_state, origin, item.rotation, a.beam_range,
		_exclude_for(shooter), PowerupRules.rail_breaks_shields(card, entry.stacks))
	# By id: anything hit may be freed before the beam gets there.
	for victim in hit.healths:
		var victim_id: int = victim.get_instance_id()
		_on_arrival(origin, _seen_at(victim), a.beam_speed, func() -> void:
			var struck := instance_from_id(victim_id) as HealthComponent
			if struck:
				struck.apply_damage(damage, stats.armor_penetration, shooter_id))
	for target in hit.targets:
		var target_id: int = target.get_instance_id()
		_on_arrival(origin, target.global_position, a.beam_speed, func() -> void:
			var thing := instance_from_id(target_id)
			if thing:
				thing.take_hit(damage, shooter_id))
	for shield in hit.shields:
		var shield_id: int = shield.get_instance_id()
		_on_arrival(origin, shield.global_position, a.beam_speed, func() -> void:
			var broken := instance_from_id(shield_id) as RiotShield
			if broken:
				broken.take_hit(broken.hp))
	if hit.stopped_by:
		var stopper_id: int = hit.stopped_by.get_instance_id()
		_on_arrival(origin, hit.end, a.beam_speed, func() -> void:
			var stopper := instance_from_id(stopper_id) as RiotShield
			if stopper:
				stopper.take_hit(damage))
	for peer in _peers_in_match():
		if peer != shooter_id:
			_show_rail.rpc_id(peer, origin, hit.end, hit.impact, a.beam_speed)
	if shooter_id != multiplayer.get_unique_id():
		_spawn_rail(origin, hit.end, hit.impact, a.beam_speed)

func _rail_entry(shooter: Node) -> Dictionary:
	var pm := shooter.get_node_or_null("PowerupManager") as PowerupManager
	return PowerupRules.entry_with_ability(pm.active, &"railshot") if pm else {}

@rpc("authority", "call_remote", "unreliable")
func _show_rail(origin: Vector2, end: Vector2, impact: int, speed: float) -> void:
	_spawn_rail(origin, end, impact, speed)

func _spawn_rail(origin: Vector2, end: Vector2, impact: int, speed: float) -> void:
	BulletFx.spawn(get_parent(), origin, end, impact, speed, RAIL_SCENE)
	AudioManager.play_at(AudioManager.BANK.rail, origin, AudioManager.FAR)

## Goes through walls and everything hittable, up to the first riot shield
## (shatters it and continues when break_shields).
## Returns {end, healths, targets, shields, stopped_by, impact}.
static func cast_rail(space: PhysicsDirectSpaceState2D, origin: Vector2, rotation: float, max_range: float,
		exclude: Array[RID], break_shields: bool) -> Dictionary:
	var to := origin + Vector2.RIGHT.rotated(rotation) * max_range
	var skip: Array[RID] = exclude.duplicate()
	var out := {"end": to, "healths": [], "targets": [], "shields": [], "stopped_by": null, "impact": BulletFx.Impact.NONE}
	for i in range(64): # loop guard
		var query := PhysicsRayQueryParameters2D.create(origin, to, HITBOX_LAYER | SHIELD_LAYER | NPC_LAYER, skip)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			break
		skip.append(hit.rid)
		var collider: Object = hit.collider
		if collider is Area2D:
			var health := collider.get_parent() as HealthComponent if collider.is_in_group("hitbox") else null
			if health and not out.healths.has(health):
				out.healths.append(health)
		elif collider is RiotShield:
			if not break_shields:
				out.end = hit.position
				out.stopped_by = collider
				out.impact = BulletFx.Impact.SHIELD
				break
			out.shields.append(collider)
		elif collider.is_in_group(SHOOTABLE) and collider.is_hittable():
			out.targets.append(collider)
	return out

## Host: hits land when the bullets arrive. shooter_id 0 = an NPC.
## `from`: where the shooter stands (see cast_piercing).
func _shoot(origin: Vector2, rotations: PackedFloat32Array, def: WeaponDef, stats: Dictionary,
		exclude: Array[RID], space: PhysicsDirectSpaceState2D, shooter_id: int, from: Vector2 = Vector2.INF, shot: int = -1,
		seen: float = -1.0) -> void:
	var ends := PackedVector2Array()
	var impacts := PackedByteArray()
	var shooter: Node = _find_player(shooter_id) if shooter_id != 0 else null
	var start := from if from.is_finite() else origin
	for pellet in range(rotations.size()):
		var rot := rotations[pellet]
		var dir := Vector2.RIGHT.rotated(rot)
		var hit := cast_piercing(space, origin, rot, stats.max_range, exclude, stats.pierce, from)
		ends.append(hit.end)
		impacts.append(hit.impact)
		var events: Array = []
		var speed := maxf(def.bullet_speed, 1.0)
		for victim in hit.healths:
			# A haze-slowed shot rechecks the line on arrival, so they can dodge it.
			# Where the shooter saw them; only moving after that counts as dodging.
			var fired_at: Vector2 = _seen_at(victim)
			var reach := maxf(start.distance_to(fired_at) - HITBOX_RADIUS, 0.0)
			# Judged on the shooter's screen, the whole body counts; an NPC has no screen.
			var line_reach := HITBOX_RADIUS - (_remote_grace(victim) if seen < 0.0 else 0.0)
			var victim_id: int = victim.get_instance_id() # by id: it may be freed before the shot lands
			# The bullet everyone sees ends in this player: tell them whether it landed.
			var drawn_here: bool = hit.impact == BulletFx.Impact.PLAYER and victim == hit.healths[-1] and shot >= 0
			var end: Vector2 = hit.end
			events.append({"reach": reach, "due": reach / speed, "track": victim,
				"fire": func(at_due: Vector2, at_now: Vector2) -> void:
					var health := instance_from_id(victim_id) as HealthComponent
					var landed := health != null
					# Only a slowed shot can be dodged (at_due is INF otherwise).
					if landed and at_due.is_finite():
						landed = MovementRules.slowed_shot_lands(fired_at, at_due, at_now, start, dir, line_reach)
					if landed:
						var hp := health.current_health
						health.apply_damage(stats.damage, stats.armor_penetration, shooter_id)
						health.apply_burn(stats.burn_damage_per_second, stats.burn_seconds, shooter_id)
						landed = health.current_health < hp # already dead, or in a no-fighting zone: no blood
					if drawn_here:
						_tell_hit.rpc(shooter_id, shot, pellet, landed, end)})
		if hit.shield:
			var shield_id: int = hit.shield.get_instance_id()
			events.append({"reach": start.distance_to(hit.end), "fire": func(_at_due: Vector2, _at_now: Vector2) -> void:
				var shield := instance_from_id(shield_id) as RiotShield
				if shield:
					shield.take_hit(stats.damage)})
		if hit.target:
			var target_id: int = hit.target.get_instance_id()
			events.append({"reach": start.distance_to(hit.end), "fire": func(_at_due: Vector2, _at_now: Vector2) -> void:
				var target := instance_from_id(target_id)
				if target:
					target.take_hit(stats.damage, shooter_id)})
		if not events.is_empty():
			events.sort_custom(func(a, b): return a.reach < b.reach)
			_flights.append({"start": start, "dir": dir, "speed": speed, "shooter": shooter, "seen": seen,
				"travelled": 0.0, "elapsed": 0.0, "events": events})

	for peer in _peers_in_match():
		if peer != shooter_id:
			_show_tracers.rpc_id(peer, origin, ends, impacts, def.id, shooter_id, shot)
	if shooter_id != multiplayer.get_unique_id():
		_spawn_tracers(origin, ends, impacts, def.id, shooter_id, shot)

## Host -> everyone in the match: whether a bullet drawn hitting a player landed.
@rpc("authority", "call_local", "reliable")
func _tell_hit(shooter_id: int, shot: int, pellet: int, landed: bool, at: Vector2) -> void:
	hit_told.emit(shooter_id, landed)
	var show := confirms.confirm(HitConfirms.key(shooter_id, shot, pellet), landed, at, NetClock.now())
	if not show.is_empty():
		ImpactFx.play(get_parent(), show.at, show.dir, BulletFx.Impact.PLAYER)

func _process(_delta: float) -> void:
	confirms.expire(NetClock.now())

## Host: moves every shot on its way along its line, slowed by the hazes it is
## in (never the shooter's own).
func _step_flights(delta: float) -> void:
	if _flights.is_empty():
		return
	for flight in _flights.duplicate():
		var shooter = flight.shooter if is_instance_valid(flight.shooter) else null
		var hazes := HazeComponent.hazes_in(get_tree(), shooter)
		flight.elapsed += delta
		var at: Vector2 = flight.start + flight.dir * flight.travelled
		var slow := MovementRules.slow_at(at, hazes, RULES.haze_radius, HITBOX_RADIUS, RULES.haze_slowest)
		if slow < 0.97: # the same as BulletFx: only a shot that slowed can be dodged
			flight.slowed = true
		flight.travelled += flight.speed * delta * slow
		for event in flight.events:
			# Where each victim was when the shot would have landed without hazes.
			if event.has("track") and not event.has("at_due") and flight.elapsed >= event.due \
					and is_instance_valid(event.track):
				event.at_due = _drawn_at(event.track, flight.seen, flight.elapsed)
		while not flight.events.is_empty() and flight.events[0].reach <= flight.travelled:
			var event: Dictionary = flight.events.pop_front()
			var now := _drawn_at(event.track, flight.seen, flight.elapsed) if event.has("track") and is_instance_valid(event.track) else Vector2.ZERO
			event.fire.call(event.get("at_due", now) if flight.get("slowed", false) else Vector2.INF, now)
		if flight.events.is_empty():
			_flights.erase(flight)

## Where the shooter's screen shows a hit player (its HealthComponent) `elapsed`
## after a shot fired at match time `seen`. Below zero (NPC shots): where it is.
func _drawn_at(victim: Node2D, seen: float, elapsed: float) -> Vector2:
	var player := victim.get_parent() as Player
	if seen < 0.0 or player == null or player.motion.is_empty():
		return victim.global_position
	return victim.global_position + player.motion.position_at(minf(seen + elapsed, NetClock.now())) - player.global_position

## Where the shooter saw a hit player (its HealthComponent) during the shot being checked.
func _seen_at(victim: Node2D) -> Vector2:
	var player := victim.get_parent() as Node2D
	if _rewind == null or player == null:
		return victim.global_position
	return victim.global_position + _rewind.position_of(player) - player.global_position

func _remote_grace(victim: Node) -> float:
	var sync := victim.get_parent().get_node_or_null("MultiplayerSynchronizer") if victim.get_parent() else null
	if sync == null or sync.get_multiplayer_authority() == multiplayer.get_unique_id():
		return 0.0
	return REMOTE_DODGE_GRACE

## Host: NPC melee. Blocked by walls, riot shields and distance.
func npc_swing(attacker: Node2D, target: Node2D, damage: float, reach: float, armor_penetration: float = 0.0) -> void:
	var health = target.get_node_or_null("HealthComponent") if target else null
	if not multiplayer.is_server() or health == null or not health.in_play():
		return
	var origin := attacker.global_position
	if origin.distance_to(target.global_position) > reach:
		return
	var space := attacker.get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(origin, target.global_position, WALL_LAYER | SHIELD_LAYER, [attacker.get_rid()])
	var blocked := space.intersect_ray(query)
	var dir := (target.global_position - origin).normalized()
	if blocked.is_empty():
		health.apply_damage(damage, armor_penetration, 0)
		_show_slash_hit.rpc(target.global_position - dir * 18.0, dir, BulletFx.Impact.PLAYER)
	elif blocked.collider is RiotShield:
		blocked.collider.take_hit(damage)
		_show_slash_hit.rpc(blocked.position, dir, BulletFx.Impact.SHIELD)

## Host: NPC gunfire. `exclude`: the NPC's own body. `changes`: stats that
## differ from the weapon's (see WeaponRules.effective_stats).
func npc_fire(origin: Vector2, rotations: PackedFloat32Array, def_id: StringName, exclude: Array[RID], from: Vector2 = Vector2.INF,
		changes: Dictionary = {}) -> void:
	var def := WeaponDefs.get_def(def_id)
	if not multiplayer.is_server() or def == null:
		return
	var space := get_viewport().world_2d.direct_space_state
	_play_npc_shot.rpc(origin, def_id)
	_npc_shots += 1
	var stats := WeaponRules.effective_stats(def)
	stats.merge(changes, true)
	_shoot(origin, rotations, def, stats, exclude, space, 0, from, _npc_shots)

## Every peer: NPC shot sound (player shots play theirs in WeaponHolder).
@rpc("authority", "call_local", "unreliable")
func _play_npc_shot(origin: Vector2, def_id: StringName) -> void:
	var def := WeaponDefs.get_def(def_id)
	if def:
		AudioManager.play_at(def.fire_sound, origin, AudioManager.FAR)

## Damage lands when the visible bullet does. The target may be gone by then.
func _on_arrival(from: Vector2, to: Vector2, speed: float, effect: Callable) -> void:
	_after(from.distance_to(to) / maxf(speed, 1.0), effect)

func _after(delay: float, effect: Callable) -> void:
	if delay < 0.01:
		effect.call()
		return
	get_tree().create_timer(delay, false, true).timeout.connect(func() -> void:
		if is_inside_tree():
			effect.call())

## Melee hits the closest enemy in the arc (a shield in the way takes it).
## With two blades the second hits the next-closest.
func _resolve_swing(shooter: Node2D, shooter_id: int, def_id: StringName, dual: bool, aim: float,
		stats: Dictionary, space: PhysicsDirectSpaceState2D, exclude: Array[RID], from: Vector2 = Vector2.INF) -> void:
	var now := Time.get_ticks_msec()
	var window := int(WeaponRules.interval_msec(stats.fire_rate) * 0.8)
	var recent: Array = _swings.get(shooter_id, []).filter(func(s): return now - s.t < window)
	# Remember the pair was dual: the first hit can break a blade and end Dual Wield.
	var hands := 2 if dual or recent.any(func(s): return s.dual) else 1
	if recent.size() >= hands:
		return # faster than the blade(s) can swing
	recent.append({"t": now, "dual": dual})
	_swings[shooter_id] = recent
	var origin := from if from.is_finite() else shooter.global_position
	var candidates: Array = []
	for player in get_tree().get_nodes_in_group("Player"):
		var id: int = player.get_multiplayer_authority()
		var health = player.get_node_or_null("HealthComponent")
		if player == shooter or health == null or not health.in_play() or GameManager.are_teammates(shooter_id, id):
			continue
		candidates.append({"id": id, "position": _rewind.position_of(player) if _rewind else player.global_position, "health": health})
	# Practice targets and NPCs can be cut too (ids below zero never clash with peers).
	var targets := get_tree().get_nodes_in_group(SHOOTABLE)
	for i in range(targets.size()):
		if targets[i].is_hittable() and not _is_friendly_decoy(targets[i], shooter_id):
			candidates.append({"id": -1000 - i, "position": targets[i].global_position, "health": null})
	var target_id := WeaponRules.melee_target(origin, aim, stats.max_range, stats.arc_degrees, candidates)
	if target_id == -1:
		return # nobody in reach (NPC ids are -1000 and below, never -1)
	var target: Dictionary = candidates.filter(func(c): return c.id == target_id)[0]
	var query := PhysicsRayQueryParameters2D.create(origin, target.position, WALL_LAYER | SHIELD_LAYER | NPC_LAYER, exclude)
	query.collide_with_bodies = true
	var blocked := space.intersect_ray(query)
	var dir: Vector2 = (target.position - origin).normalized()
	var landed := false
	var one_cut := WeaponDefs.get_def(def_id) != null and WeaponDefs.get_def(def_id).kills_in_one_hit
	if blocked.is_empty() and target.health:
		if one_cut: # all they have left, through any armour (the scoreboard counts what it took)
			target.health.apply_damage(target.health.current_health, 1.0, shooter_id)
		else:
			target.health.apply_damage(stats.damage, stats.armor_penetration, shooter_id)
		_show_slash_hit.rpc(target.position - dir * 18.0, dir, BulletFx.Impact.PLAYER)
		landed = true
	elif not blocked.is_empty() and blocked.collider.is_in_group(SHOOTABLE):
		blocked.collider.take_hit(ONE_CUT_DAMAGE if one_cut else stats.damage, shooter_id)
		_show_slash_hit.rpc(blocked.position, dir, BulletFx.Impact.WALL)
		landed = true
	elif not blocked.is_empty() and blocked.collider is RiotShield:
		blocked.collider.take_hit(stats.damage)
		_show_slash_hit.rpc(blocked.position, dir, BulletFx.Impact.SHIELD)
		landed = true
	if landed:
		shooter.get_weapon_holder().melee_hit_landed.rpc_id(shooter_id, def_id)

@rpc("authority", "call_local", "unreliable")
func _show_slash_hit(at: Vector2, dir: Vector2, impact: int) -> void:
	ImpactFx.play(get_parent(), at, dir, impact)

func _within_budget(shooter_id: int, shot_count: int, now: int) -> bool:
	var result := DamageRules.fire_budget(_recent_shots.get(shooter_id, []), shot_count, now, MAX_SHOTS_PER_SECOND)
	_recent_shots[shooter_id] = result.recent
	return result.allowed

@rpc("authority", "call_remote", "unreliable")
func _show_tracers(origin: Vector2, ends: PackedVector2Array, impacts: PackedByteArray, def_id: StringName,
		shooter_id: int = 0, shot: int = -1) -> void:
	_spawn_tracers(origin, ends, impacts, def_id, shooter_id, shot)

## `shot` below zero: player hits show as drawn, without waiting for the host's word.
func _spawn_tracers(origin: Vector2, ends: PackedVector2Array, impacts: PackedByteArray, def_id: StringName,
		shooter_id: int = 0, shot: int = -1) -> void:
	var def := WeaponDefs.get_def(def_id)
	var speed := def.bullet_speed if def else BulletFx.DEFAULT_SPEED
	var look: PackedScene = def.bullet_scene if def else null
	for i in range(ends.size()):
		BulletFx.spawn(get_parent(), origin, ends[i], impacts[i] if i < impacts.size() else BulletFx.Impact.NONE, speed, look,
			confirms if shot >= 0 else null, HitConfirms.key(shooter_id, shot, i))

## Returns {end: Vector2, health: HealthComponent or null, shield: RiotShield or null}.
static func cast_shot(space: PhysicsDirectSpaceState2D, origin: Vector2, rotation: float, max_range: float, exclude: Array[RID]) -> Dictionary:
	var hit := cast_piercing(space, origin, rotation, max_range, exclude, 0)
	return {"end": hit.end, "health": hit.healths[0] if not hit.healths.is_empty() else null, "shield": hit.shield}

## Passes through `pierce` players, stops at the next one, a wall or a shield.
## Traced from `from` (the shooter's body), not the muzzle, so point-blank
## targets and walls the muzzle pokes through still count.
## Returns {end, healths (nearest first), shield, impact}.
static func cast_piercing(space: PhysicsDirectSpaceState2D, origin: Vector2, rotation: float, max_range: float,
		exclude: Array[RID], pierce: int, from: Vector2 = Vector2.INF) -> Dictionary:
	var dir := Vector2.RIGHT.rotated(rotation)
	var to := origin + dir * max_range
	var start := from if from.is_finite() else origin
	var skip: Array[RID] = exclude.duplicate()
	var healths: Array = []
	while true:
		var query := PhysicsRayQueryParameters2D.create(start, to, HITBOX_LAYER | WALL_LAYER | SHIELD_LAYER | NPC_LAYER, skip)
		query.collide_with_areas = true
		# Player bodies are on layer 1, which isn't in the mask.
		query.collide_with_bodies = true
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return {"end": to, "healths": healths, "shield": null, "target": null, "impact": BulletFx.Impact.NONE}
		var collider: Object = hit.collider
		if collider is Area2D:
			var health := collider.get_parent() as HealthComponent if collider.is_in_group("hitbox") else null
			if health and not healths.has(health):
				healths.append(health)
				if healths.size() > pierce:
					return {"end": _ahead_of(origin, dir, hit.position), "healths": healths, "shield": null, "target": null, "impact": BulletFx.Impact.PLAYER}
			skip.append(hit.rid)
			continue
		var shield := collider as RiotShield
		var target: Node = collider if collider.is_in_group(SHOOTABLE) else null
		return {"end": _ahead_of(origin, dir, hit.position), "healths": healths, "shield": shield, "target": target,
			"impact": BulletFx.Impact.SHIELD if shield else BulletFx.Impact.WALL}
	return {} # unreachable

## Point-blank hits behind the muzzle are drawn at the muzzle.
static func _ahead_of(muzzle: Vector2, dir: Vector2, point: Vector2) -> Vector2:
	return point if (point - muzzle).dot(dir) > 0.0 else muzzle

## A decoy of `shooter_id` or of a teammate: their shots and blades pass it.
static func _is_friendly_decoy(node: Node, shooter_id: int) -> bool:
	return node.is_in_group(CardEffects.DECOYS) and (node.owner_id == shooter_id or GameManager.are_teammates(shooter_id, node.owner_id))

## Shots pass the shooter's own body, shield and decoys, and teammates' in team matches.
func _exclude_for(shooter: Node) -> Array[RID]:
	var exclude: Array[RID] = []
	var shooter_id := shooter.get_multiplayer_authority()
	for decoy in get_tree().get_nodes_in_group(CardEffects.DECOYS):
		if _is_friendly_decoy(decoy, shooter_id):
			exclude.append(decoy.get_rid())
	for player in get_tree().get_nodes_in_group("Player"):
		var player_id: int = player.get_multiplayer_authority()
		if player != shooter and not GameManager.are_teammates(shooter_id, player_id):
			continue
		var hitbox := player.get_node_or_null("HealthComponent/PlayerHitbox") as Area2D
		if hitbox:
			exclude.append(hitbox.get_rid())
		var shield := player.get_node_or_null("PlayerController/RiotShield") as RiotShield
		if shield:
			exclude.append(shield.get_rid())
	return exclude

## Someone waiting in the lobby has no map to show shots on.
func _peers_in_match() -> Array:
	var map := get_parent() as GameMap
	return map.peers_in_match() if map else Array(multiplayer.get_peers())

func _find_player(peer_id: int) -> Node2D:
	return get_parent().get_node_or_null(str(peer_id)) as Node2D
