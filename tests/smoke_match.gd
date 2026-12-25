extends SceneTree
## Headless smoke test: hosts a match on the test arena (tests/maps/) and
## drives the local player through real input actions. The arena belongs to
## the tests, so editing game maps cannot break this.
##   godot --headless --path . -s res://tests/smoke_match.gd

var STANDING_HAZE: float = load("res://src/game_rules.tres").haze_standing
var _failures: Array[String] = []
var _started := false

func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false

func check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		printerr("FAIL ", message)

func frames(count: int) -> void:
	for i in range(count):
		await physics_frame
		await process_frame

func tap(action: String) -> void:
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)
	await frames(1)

## Fire, press Q, trigger held: the other gun has to be drawn first. The card keys never switch.
func _quick_switch(holder) -> void:
	var gun: WeaponDef = load("res://src/entities/weapons/defs/m1903.tres")
	var two: Dictionary = LoadoutRules.with_weapon(gun)
	two = LoadoutRules.add(two, WeaponRules.new_state(gun)).loadout
	holder._commit(two, true)
	await create_timer(0.35).timeout
	await frames(1) # a key pressed right after a timer misses its frame
	var fired := func() -> int: return 2 * gun.mag_size - int(holder.loadout.slots[0].ammo) - int(holder.loadout.slots[1].ammo)
	for key in ["powerup_slot_1", "powerup_slot_2"]:
		await tap(key)
		check(holder.loadout.active == 1, "%s is for cards, not weapons" % key)
	Input.action_press("shoot")
	await wait_until(func(): return fired.call() == 1, 1.0)
	await process_frame
	var at := Time.get_ticks_msec()
	await tap("switch_weapon")
	check(holder.loadout.active == 0, "the other gun is out")
	check(fired.call() == 1, "it can't shoot at once (%d shots)" % fired.call())
	await tap("switch_weapon")
	check(holder.loadout.active == 0, "switching straight back waits too")
	await wait_until(func(): return fired.call() == 2, 1.5)
	var took := Time.get_ticks_msec() - at
	check(took >= 280 and took < 1000, "the next shot waits for the draw (%d ms)" % took)
	Input.action_release("shoot")
	# Out of ammo: half a second, then it reloads itself.
	holder._commit(LoadoutRules.with_weapon(WeaponDefs.default_def()), true)
	var last: Dictionary = LoadoutRules.active(holder.loadout).duplicate()
	last.ammo = 1
	holder.loadout = LoadoutRules.with_active_state(holder.loadout, last)
	await create_timer(0.35).timeout
	await frames(1)
	await tap("shoot")
	var empty_at := Time.get_ticks_msec()
	var reloading := func() -> bool: return WeaponRules.is_reloading(LoadoutRules.active(holder.loadout), Time.get_ticks_msec())
	check(LoadoutRules.active(holder.loadout).ammo == 0 and not reloading.call(), "the last shot doesn't reload at once")
	await wait_until(reloading, 2.0)
	var waited := Time.get_ticks_msec() - empty_at
	check(waited > 350 and waited < 650, "it reloads itself half a second later (%d ms)" % waited)
	await wait_until(func(): return LoadoutRules.active(holder.loadout).ammo == WeaponDefs.default_def().mag_size, 4.0)
	check(LoadoutRules.active(holder.loadout).ammo == WeaponDefs.default_def().mag_size, "and is full again")

## Dropping and taking a gun back: no free reload, no skipped wait, no second M1903.
func _drop_keeps_state(map: Node, player: Node2D, holder) -> void:
	var gun: WeaponDef = load("res://src/entities/weapons/defs/m1903.tres")
	holder._commit(LoadoutRules.add(holder.loadout, WeaponRules.new_state(gun, 3)).loadout, true)
	await create_timer(1.1).timeout # the drop cooldown
	await frames(1)
	await tap("shoot")
	var fired_at := Time.get_ticks_msec()
	await tap("ui_drop_weapon")
	check(not holder.has_weapon(&"m1903"), "dropped it")
	await frames(2)
	await tap("interact")
	await frames(2)
	var state := LoadoutRules.active(holder.loadout)
	check(state.def == &"m1903" and state.ammo == 2, "taken back with the 2 rounds it had: %s" % state)
	var wait: int = state.next_shot_at - fired_at
	check(wait > 1800 and wait < 2300, "and the wait for its next shot (%d of 2000 ms)" % wait)
	map.spawn_weapon_pickup(&"m1903", player.global_position)
	await frames(4)
	var second: Node = map.get_node("DroppedWeapon_%d" % map._dropped_pickup_count)
	await tap("interact")
	await frames(2)
	check(is_instance_valid(second) and holder.loadout.slots.size() == 2, "a second M1903 stays on the ground")
	check(second.label.text == "Already have one", "and says why: %s" % second.label.text)
	second.despawn()
	await frames(2)
	# Dying: the hand is kept, cards already played end.
	var pm = player.get_node("PowerupManager")
	pm.add_to_inventory(&"armor")
	pm._sync_activate.rpc(&"sixth_sense", 1)
	player.get_health_component()._on_died.rpc()
	await frames(3)
	check(pm.get_used_inventory_slots() == 1 and pm.hand_ids == ([&"armor"] as Array[StringName]), "dying keeps the cards in hand: %s" % [pm.hand_ids])
	check(pm.active.is_empty(), "but ends the ones in play")
	player.get_health_component()._on_respawned.rpc(player.global_position, 100.0, 100.0)
	pm.take_all_cards.rpc_id(1)
	await create_timer(0.35).timeout

func _run() -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_server(18733, 4)
	root.multiplayer.multiplayer_peer = peer

	var game_manager = root.get_node("GameManager")
	game_manager.add_player(1, {"id": 1, "name": "Host", "color": Color.WHITE})
	var map: Node = load("res://tests/maps/test_arena.tscn").instantiate()
	root.add_child(map)
	await frames(5)

	var player: Node2D = map.get_node("1")
	var holder = player.get_weapon_holder()
	var primary := LoadoutRules.active(holder.loadout)
	check(primary.get("def") == &"pistol", "starts with pistol, got %s" % primary)
	check(primary.get("ammo") == 16, "pistol full")

	# Fire one shot.
	await tap("shoot")
	check(LoadoutRules.active(holder.loadout).ammo == 15, "one shot fired, ammo=%s" % LoadoutRules.active(holder.loadout).ammo)
	check(player.get_player_controller().slowness_factor < 1.0, "firing slows movement")

	# Reload.
	await tap("reload")
	check(WeaponRules.is_reloading(LoadoutRules.active(holder.loadout), Time.get_ticks_msec()), "reload started")

	# Walk onto the shotgun pickup and take it.
	var pickup: Node2D = map.get_node("ShotgunPickup")
	player.global_position = pickup.global_position
	await frames(4)
	await tap("interact")
	await frames(3)
	check(LoadoutRules.active(holder.loadout).def == &"shotgun", "picked up shotgun, loadout=%s" % [holder.loadout.slots])
	check(holder.loadout.slots.size() == 2, "two weapons carried")
	check(not is_instance_valid(pickup) or pickup.is_queued_for_deletion(), "pickup despawned")

	# Drop it again: a named pickup appears under the map.
	await tap("ui_drop_weapon")
	await frames(3)
	check(holder.loadout.slots.size() == 1, "shotgun dropped")
	check(map.has_node("DroppedWeapon_1"), "dropped pickup spawned under map")

	# Death resets to the default weapon and drops the extra one.
	player.global_position = map.get_node("DroppedWeapon_1").global_position
	await frames(4)
	await tap("interact")
	await frames(3)
	check(holder.has_weapon(&"shotgun"), "picked shotgun back up")
	holder.reset_on_death()
	await frames(3)
	check(holder.loadout.slots.size() == 1 and LoadoutRules.active(holder.loadout).def == &"pistol", "reset to pistol on death")
	check(map.has_node("DroppedWeapon_2"), "death dropped the shotgun")
	# Dropped weapons disappear after a while; boss weapons stay.
	map.spawn_weapon_pickup(&"mp5", player.global_position + Vector2(300, 0))
	map.spawn_weapon_pickup(&"pharaoh_staff", player.global_position + Vector2(-300, 0))
	await frames(2)
	var clocks := {}
	for n in [2, 3, 4]:
		var timers: Array = map.get_node("DroppedWeapon_%d" % n).get_children().filter(func(c): return c is Timer)
		clocks[n] = timers[0] if not timers.is_empty() else null
	check(clocks[2] != null and is_equal_approx(clocks[2].wait_time, 30.0), "a weapon dropped on death lies there 30 s")
	check(clocks[3] != null and is_equal_approx(clocks[3].wait_time, 30.0), "so does any dropped weapon")
	check(clocks[4] == null, "the boss's staff has no clock")
	clocks[3].start(0.2) # its 30 s are nearly up
	await create_timer(0.5).timeout
	check(not map.has_node("DroppedWeapon_3"), "the MP5 is gone after its time")
	check(map.has_node("DroppedWeapon_4") and map.has_node("DroppedWeapon_2"), "the others still lie there")
	map.get_node("DroppedWeapon_4").despawn()
	map.get_node("DroppedWeapon_2").despawn()
	await _quick_switch(holder)
	await _drop_keeps_state(map, player, holder)
	await _powerups(map, player, holder)
	await _event_blocks(map, player, holder)
	await _movement(map, player)
	await _haze(map, player)
	await _point_blank(map, player)
	await _shady_fella(map, player)
	await _maid(map, player)
	map.free()
	await frames(2)
	await _blackjack(game_manager)
	await _tutankhamun(game_manager)
	await _weeb(game_manager)
	await _pachinko(game_manager)

	print("SMOKE: %d failures" % _failures.size())
	quit(1 if not _failures.is_empty() else 0)

## Waits until `thing` has been freed (no lambda holding on to the freed object).
func wait_freed(thing: Object, timeout_sec: float) -> bool:
	var ref: WeakRef = weakref(thing)
	return await wait_until(func(): return ref.get_ref() == null, timeout_sec)

func wait_until(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	return false

func _collect(map: Node, player: Node2D, spawner_name: String) -> bool:
	var found := await wait_until(func(): return _pickup_of(map, spawner_name) != null, 5.0)
	if not found:
		return false
	player.global_position = _pickup_of(map, spawner_name).global_position
	await frames(4)
	await tap("interact")
	await frames(3)
	return true

func _pickup_of(map: Node, spawner_name: String) -> Node2D:
	for child in map.get_children():
		if String(child.name).begins_with("Powerup_%s_" % spawner_name):
			return child
	return null

func _powerups(map: Node, player: Node2D, holder) -> void:
	var pm = player.get_node("PowerupManager")
	
	# Dual Wield: collect, use, empty both magazines.
	check(await _collect(map, player, "DualSpawner"), "dual wield pickup spawned")
	check(pm.inventory[0].def == &"dual_wield", "dual wield in slot 1, inventory=%s" % [pm.inventory])
	await wait_until(func(): return not WeaponRules.is_reloading(LoadoutRules.active(holder.loadout), Time.get_ticks_msec()), 3.0)
	await tap("powerup_slot_1")
	check(LoadoutRules.is_dual(holder.loadout), "dual wield enabled by the powerup")
	check(holder.loadout.offhand.get("def") == &"pistol", "off hand mirrors the pistol")
	Input.action_press("shoot")
	await wait_until(func(): return not LoadoutRules.is_dual(holder.loadout), 25.0)
	Input.action_release("shoot")
	check(not LoadoutRules.is_dual(holder.loadout), "dual ends when both magazines are empty")
	check(PowerupRules.entry_with_ability(pm.active, &"dual_wield").is_empty(), "dual powerup expired with it")
	
	# Burst: one trigger pull empties the magazine.
	await tap("reload")
	await wait_until(func(): return LoadoutRules.active(holder.loadout).ammo == 16, 3.0)
	check(await _collect(map, player, "BurstSpawner"), "burst pickup spawned")
	await tap("powerup_slot_1")
	check(not PowerupRules.entry_with_ability(pm.active, &"burst").is_empty(), "burst active")
	await tap("shoot")
	check(await wait_until(func(): return LoadoutRules.active(holder.loadout).ammo == 0, 3.0), "burst emptied the magazine, ammo=%s" % LoadoutRules.active(holder.loadout).ammo)
	check(await wait_until(func(): return PowerupRules.entry_with_ability(pm.active, &"burst").is_empty(), 1.0), "burst used up")
	
	# Railshot: one trigger pull empties the magazine into a single beam and spends the card.
	await tap("reload")
	await wait_until(func(): return LoadoutRules.active(holder.loadout).ammo == 16, 4.0)
	pm._sync_activate.rpc(&"railshot", 1)
	await wait_until(func(): return WeaponRules.can_fire(LoadoutRules.active(holder.loadout), Time.get_ticks_msec()), 2.0)
	await tap("shoot")
	check(LoadoutRules.active(holder.loadout).ammo == 0, "the beam took the whole magazine, ammo=%s" % LoadoutRules.active(holder.loadout).ammo)
	check(await wait_until(func(): return PowerupRules.entry_with_ability(pm.active, &"railshot").is_empty(), 1.0), "Railshot spent")
	
	# Decoy: one fake per card played, fanned out, running off; any hit pops it.
	var start: Vector2 = player.global_position
	pm._sync_activate.rpc(&"decoy", 3)
	await frames(3)
	# (By group: naming CardEffects here would compile it before the autoloads exist.)
	var decoys := get_nodes_in_group(&"decoy")
	check(decoys.size() == 3, "three decoys for three cards, got %d" % decoys.size())
	check(decoys.all(func(d): return d.mimic), "three cards: the decoys copy shots")
	var combat = map.get_node("Combat")
	var exclude: Array[RID] = combat._exclude_for(player)
	check(decoys.all(func(d): return exclude.has(d.get_rid())), "your own shots pass through your decoys")
	await create_timer(0.5).timeout
	check(decoys.all(func(d): return is_instance_valid(d) and d.global_position.distance_to(start) > 30.0), "the decoys run off")
	decoys[0].take_hit(5.0, 0)
	await frames(3)
	check(not is_instance_valid(decoys[0]), "a hit pops a decoy")
	check(await wait_until(func(): return get_nodes_in_group(&"decoy").is_empty(), 6.0), "the rest pop when their time is up")
	# Switcheroo with nobody to swap with: the card stays in the hand.
	pm.inventory = PowerupRules.empty_inventory(4)
	pm.add_to_inventory(&"switcheroo")
	await tap("powerup_slot_1")
	check(pm.inventory[0].def == &"switcheroo", "no target: Switcheroo stays in the hand, inventory=%s" % [pm.inventory])
	check(PowerupRules.find(pm.active, &"switcheroo").is_empty(), "no target: Switcheroo not played")
	pm.inventory = PowerupRules.empty_inventory(4)
	print("powerup scenarios done, dual/burst/railshot/decoy/switcheroo checked")

## What events are built from: cards the host gives and takes, cards dropped
## on the map, and no-fighting zones.
func _event_blocks(map: Node, player: Node2D, holder) -> void:
	var pm = player.get_node("PowerupManager")
	pm.take_all_cards.rpc_id(1)
	await frames(2)
	check(pm.hand_ids.is_empty(), "host sees the empty hand: %s" % [pm.hand_ids])
	pm.grant_card.rpc_id(1, &"armor")
	await frames(2)
	check(pm.inventory[0].def == &"armor", "the host gave a card, inventory=%s" % [pm.inventory])
	check(pm.hand_ids == ([&"armor"] as Array[StringName]), "the host knows the hand: %s" % [pm.hand_ids])
	# A stack of cards takes one slot: the host sees room for more.
	pm.inventory = PowerupRules.with_slot(pm.inventory, 0, &"armor", 4)
	pm._report_hand()
	check(pm.hand_slots_used == 1 and pm.host_has_free_slot(), "four cards in one stack leave room (slots used %d)" % pm.hand_slots_used)
	pm.take_all_cards.rpc_id(1)
	await frames(2)
	check(pm.get_used_inventory_slots() == 0 and pm.hand_ids.is_empty(), "the host took the cards")

	map.spawn_card_pickup(&"railshot", player.global_position + Vector2(300, 0))
	await frames(2)
	check(map.has_node("DroppedCard_1"), "a dropped card lies on the map")

	# A no-fighting zone round the player: the trigger does nothing, cards stay in hand.
	var zone := PeaceZone.new()
	var shape := CollisionShape2D.new()
	shape.shape = CircleShape2D.new()
	shape.shape.radius = 200.0
	zone.add_child(shape)
	zone.position = player.global_position
	map.add_child(zone)
	await frames(4)
	check(PeaceZone.covers(player), "the player stands in the zone")
	# Weapon away, a cigarette, a closer camera, no Ctrl or dash.
	var controller = player.get_node("PlayerController")
	var States = controller.PlayerState
	check(not holder.visible and controller.get_node("Cigarette").visible, "the weapon is put away for a cigarette")
	await create_timer(0.6).timeout # standing still: a haze builds, but none shows
	check(player.get_node("Haze").strength > 0.3 and not player.get_node("Haze/Ring").visible, "no haze shows in the zone")
	controller.last_dash_time = -100000.0
	await press_now("dash")
	check(controller.current_state == States.NORMAL, "no dash in the zone")
	Input.action_press("ui_crouch")
	await frames(4)
	check(controller.current_state == States.NORMAL, "no crouch in the zone")
	Input.action_release("ui_crouch")
	var camera: Camera2D = player.get_node("CameraComponent/PlayerCamera")
	await wait_until(func(): return camera.zoom.x > 1.1, 3.0)
	check(camera.zoom.x > 1.1, "the camera comes closer: %s" % camera.zoom)
	await wait_until(func(): return not WeaponRules.is_reloading(LoadoutRules.active(holder.loadout), Time.get_ticks_msec()), 3.0)
	await tap("reload")
	var full := await wait_until(func(): return LoadoutRules.active(holder.loadout).ammo == 16, 4.0)
	check(full, "reloading works in the zone")
	await tap("shoot")
	check(LoadoutRules.active(holder.loadout).ammo == 16, "no shooting in the zone, ammo=%s" % LoadoutRules.active(holder.loadout).ammo)
	pm.grant_card.rpc_id(1, &"armor")
	await frames(2)
	await tap("powerup_slot_1")
	check(pm.inventory[0].def == &"armor", "no cards played in the zone")
	var health = player.get_health_component()
	var before: float = health.current_health
	health.apply_damage(30.0, 0.0, 99)
	check(health.current_health == before, "nobody gets hurt by players in the zone")
	zone.active = false
	await frames(2)
	check(holder.visible and not controller.get_node("Cigarette").visible, "the weapon is back once the zone is off")
	await tap("shoot")
	check(LoadoutRules.active(holder.loadout).ammo == 15, "shooting again once the zone is off")
	zone.queue_free()

# --- Movement, driven like a gamepad player ------------------------------------------

func _stick(axis: int, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)

## Pressed at the start of a frame, so the frame's _process sees it "just pressed".
func press_now(action: String) -> void:
	await physics_frame
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)

## The base: a dash with no movement key goes toward the aim; a dash starts
## straight out of a crouch.
func _movement(map: Node, player: Node2D) -> void:
	var input = root.get_node("InputManager")
	var controller = player.get_node("PlayerController")
	var States = controller.PlayerState
	var device_before: int = input.current_device
	input.current_device = 1 # gamepad: the sticks below
	_stick(JOY_AXIS_LEFT_X, 0.0)
	_stick(JOY_AXIS_LEFT_Y, 0.0)
	_stick(JOY_AXIS_RIGHT_X, 0.0)
	_stick(JOY_AXIS_RIGHT_Y, 1.0) # aim down
	await frames(3)
	controller.last_dash_time = -100000.0
	var at: Vector2 = player.global_position
	await press_now("dash")
	check(controller.current_state == States.DASHING, "a dash with no movement key starts")
	check(controller.dash_direction.is_equal_approx(Vector2(0, 1)), "and goes toward the aim: %s" % controller.dash_direction)
	await create_timer(0.4).timeout
	check(player.global_position.y > at.y + 20.0, "it moved toward the aim: %s -> %s" % [at, player.global_position])
	# Straight out of a crouch.
	Input.action_press("ui_crouch")
	await frames(4)
	check(controller.current_state == States.CROUCHING, "crouching")
	controller.last_dash_time = -100000.0
	await press_now("dash")
	check(controller.current_state == States.DASHING, "a dash starts straight out of a crouch")
	Input.action_release("ui_crouch")
	await create_timer(0.4).timeout
	# The slide: dash + Ctrl carries on farther, on a committed line, with the
	# wide view and no firing slowdown, and ends in a crouch.
	var camera: Camera2D = player.get_node("CameraComponent/PlayerCamera")
	var room := await _open_direction(player)
	player.global_position = room.origin
	_stick(JOY_AXIS_RIGHT_X, room.dir.x)
	_stick(JOY_AXIS_RIGHT_Y, room.dir.y)
	await frames(3)
	controller.last_dash_time = -100000.0
	await press_now("dash")
	await create_timer(1.2).timeout
	var plain: float = player.global_position.distance_to(room.origin)
	player.global_position = room.origin
	await frames(3)
	controller.last_dash_time = -100000.0
	Input.action_press("ui_crouch")
	await press_now("dash")
	check(await wait_until(func(): return controller.current_state == States.SLIDING, 1.0), "dash + Ctrl: a slide")
	_stick(JOY_AXIS_LEFT_X, -room.dir.y) # try to steer sideways
	_stick(JOY_AXIS_LEFT_Y, room.dir.x)
	Input.action_press("shoot")
	await physics_frame
	var expected: float = MovementRules.slide_speed(controller.dash_speed, (Time.get_ticks_msec() - controller._slide_started) / 1000.0, controller.RULES.slide_seconds)
	check(absf(player.velocity.length() - expected) < 40.0, "no firing slowdown while sliding (%s vs %s)" % [player.velocity.length(), expected])
	check(player.velocity.normalized().dot(room.dir) > 0.99, "no steering: the line holds (%s)" % player.velocity.normalized())
	Input.action_release("shoot")
	_stick(JOY_AXIS_LEFT_X, 0.0)
	_stick(JOY_AXIS_LEFT_Y, 0.0)
	check(await wait_until(func(): return controller.current_state == States.CROUCHING, 2.0), "the slide ends in a crouch")
	check(camera.zoom.x < 0.95, "the wide view opened during it (zoom %s)" % camera.zoom.x)
	var slid: float = player.global_position.distance_to(room.origin)
	check(slid > plain + 100.0, "a slide goes clearly farther than a plain dash (%d vs %d px)" % [slid, plain])
	Input.action_release("ui_crouch")
	await frames(3)
	# Letting go of Ctrl ends a slide at once.
	player.global_position = room.origin
	await frames(3)
	controller.last_dash_time = -100000.0
	Input.action_press("ui_crouch")
	await press_now("dash")
	await wait_until(func(): return controller.current_state == States.SLIDING, 1.0)
	Input.action_release("ui_crouch")
	await frames(3)
	check(controller.current_state == States.NORMAL, "letting go of Ctrl ends the slide at once")
	await create_timer(0.3).timeout
	# Letting go while walking its way: eased down like after a dash, never faster.
	player.global_position = room.origin
	_stick(JOY_AXIS_LEFT_X, room.dir.x)
	_stick(JOY_AXIS_LEFT_Y, room.dir.y)
	await frames(3)
	controller.last_dash_time = -100000.0
	Input.action_press("ui_crouch")
	await press_now("dash")
	await wait_until(func(): return controller.current_state == States.SLIDING, 1.0)
	Input.action_release("ui_crouch")
	await frames(2)
	var walk_cap: float = controller.RULES.walk_speed_max * (1.0 + controller._move_bonus)
	var carry_cap: float = controller.RULES.dash_carry_speed * (1.0 + controller._move_bonus)
	check(controller.current_state == States.NORMAL and controller.current_speed > walk_cap + 50.0
		and controller.current_speed <= carry_cap + 1.0,
		"letting go mid-slide, walking on: a dash's carry (%s)" % controller.current_speed)
	_stick(JOY_AXIS_LEFT_X, 0.0)
	_stick(JOY_AXIS_LEFT_Y, 0.0)
	await create_timer(0.3).timeout
	# Walking on after a dash carries extra speed; turning away loses it.
	player.global_position = room.origin
	_stick(JOY_AXIS_LEFT_X, room.dir.x)
	_stick(JOY_AXIS_LEFT_Y, room.dir.y)
	await frames(3)
	controller.last_dash_time = -100000.0
	await press_now("dash")
	check(await wait_until(func(): return controller.current_state == States.NORMAL, 1.0), "the dash ends")
	await physics_frame
	var walk_top: float = controller.RULES.walk_speed_max * (1.0 + controller._move_bonus)
	check(controller.current_speed > walk_top + 50.0, "walking on its way: extra speed (%s)" % controller.current_speed)
	_stick(JOY_AXIS_LEFT_X, -room.dir.y) # turn 90 degrees
	_stick(JOY_AXIS_LEFT_Y, room.dir.x)
	await frames(3)
	check(controller.current_speed <= walk_top + 1.0, "turning away loses it (%s)" % controller.current_speed)
	check(controller.current_speed >= walk_top - 1.0, "but keeps the full walk build-up (%s)" % controller.current_speed)
	_stick(JOY_AXIS_LEFT_X, 0.0)
	_stick(JOY_AXIS_LEFT_Y, 0.0)
	await create_timer(0.3).timeout
	_stick(JOY_AXIS_RIGHT_X, 0.0)
	# Walking without a stop builds up a little speed; stopping starts it over.
	_stick(JOY_AXIS_LEFT_X, 1.0)
	await frames(3)
	var start_speed: float = controller.current_speed
	await create_timer(3.3).timeout
	var built: float = controller.current_speed
	check(built > start_speed * 1.08, "3 s of walking builds up speed: %s -> %s" % [start_speed, built])
	_stick(JOY_AXIS_LEFT_X, 0.0)
	await frames(3)
	_stick(JOY_AXIS_LEFT_X, 1.0)
	await frames(3)
	check(controller.current_speed < built - 10.0, "a stop starts it over: %s" % controller.current_speed)
	_stick(JOY_AXIS_LEFT_X, 0.0)
	_stick(JOY_AXIS_RIGHT_Y, 0.0)
	input.current_device = device_before
	await frames(2)

## Haze: builds when slowing down, breaks on moving or shooting, slows shots
## so they can be dodged.
func _haze(map: Node, player: Node2D) -> void:
	var combat = map.get_node("Combat")
	var haze = player.get_node("Haze")
	var health = player.get_node("HealthComponent")
	var events = root.get_node("EventManager")
	var room := await _open_direction(player)
	var spot: Vector2 = room.origin
	var gun: Vector2 = spot + room.dir * 600.0
	var aim: float = (-room.dir).angle()
	var side: Vector2 = room.dir.orthogonal() * 90.0
	var no_one: Array[RID] = []
	health.heal(1000.0)
	player.global_position = spot
	check(await wait_until(func(): return haze.strength >= STANDING_HAZE - 0.05, 2.0), "standing still: a haze (%s)" % haze.strength)
	player.global_position = spot + side * 0.5
	await physics_frame
	await physics_frame
	check(haze.strength < 0.05, "moving breaks it (%s)" % haze.strength)
	check(haze.left_strength > STANDING_HAZE * 0.55 and haze.left_center.distance_to(spot) < 6.0, "and it stays where you were (%s at %s)" % [haze.left_strength, haze.left_center])
	await create_timer(0.3).timeout
	check(haze.left_strength == 0.0, "and fades out")
	# Shooting breaks it too, and leaves nothing behind.
	await wait_until(func(): return haze.strength >= STANDING_HAZE - 0.05, 2.0)
	events.weapon_fired.emit(player, 0, 0)
	check(haze.strength == 0.0, "shooting breaks it")
	await physics_frame
	check(haze.left_strength == 0.0, "standing where you shot: nothing left behind")
	# Into a haze: the bullet drags; stepping off its line in time, it misses.
	player.global_position = spot
	await wait_until(func(): return haze.strength >= STANDING_HAZE - 0.01, 3.0)
	var hp: float = health.current_health
	combat.npc_fire(gun, PackedFloat32Array([aim]), &"pistol", no_one, gun)
	await create_timer(0.3).timeout
	check(is_equal_approx(health.current_health, hp), "the bullet is still dragging through the haze after 0.3 s")
	player.global_position = spot + side
	await create_timer(1.0).timeout
	check(is_equal_approx(health.current_health, hp), "stepped off its line in time: a miss (hp %s -> %s)" % [hp, health.current_health])
	# No haze (just moved): the shot lands as decided when fired.
	health.heal(1000.0)
	await create_timer(1.1).timeout # the regen/heal settles
	player.global_position = spot
	await physics_frame
	await physics_frame
	check(haze.strength < 0.05, "no haze yet")
	hp = health.current_health
	combat.npc_fire(gun, PackedFloat32Array([aim]), &"pistol", no_one, gun)
	await physics_frame
	player.global_position = spot + side
	await create_timer(0.6).timeout
	check(health.current_health < hp, "no haze: stepping away after the shot doesn't save you (hp %s -> %s)" % [hp, health.current_health])
	health.heal(1000.0)

## A spot and a direction with room for a dash and a slide (about 600 px).
func _open_direction(player: Node2D) -> Dictionary:
	var space := player.get_world_2d().direct_space_state
	var from: Vector2 = player.global_position
	for dir in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		var query := PhysicsRayQueryParameters2D.create(from, from + dir * 650.0, 4 | 32)
		query.exclude = [player.get_rid()]
		if space.intersect_ray(query).is_empty():
			return {"origin": from, "dir": dir}
	return {"origin": from, "dir": Vector2.RIGHT}

## Hits are traced from the player, not the muzzle: point-blank targets are
## hit, and a wall the muzzle pokes through still blocks.
func _point_blank(map: Node, player: Node2D) -> void:
	var combat = map.get_node("Combat")
	var target: Node2D = load("res://src/entities/training_target.tscn").instantiate()
	map.add_child(target)
	target.global_position = player.global_position + Vector2(40, 0)
	await physics_frame
	await physics_frame
	var muzzle: Vector2 = player.global_position + Vector2(50, 0)
	combat.fire(player, muzzle, PackedFloat32Array([0.0]), &"pistol", 650.0)
	check(await wait_until(func(): return target.hp < target.MAX_HP, 2.0), "a target 40 px away is hit (the muzzle is past it)")
	# A thin wall between the player and the muzzle stops the shot.
	var wall := StaticBody2D.new()
	wall.collision_layer = 4
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(8, 200)
	shape.shape = box
	wall.add_child(shape)
	map.add_child(wall)
	wall.global_position = player.global_position + Vector2(30, 0)
	target.global_position = player.global_position + Vector2(120, 0)
	target.hp = target.MAX_HP
	await physics_frame
	await physics_frame
	await create_timer(0.6).timeout
	combat.fire(player, muzzle, PackedFloat32Array([0.0]), &"pistol", 650.0)
	await create_timer(0.6).timeout
	check(is_equal_approx(target.hp, target.MAX_HP), "no shooting through a wall the muzzle pokes past (hp %s)" % target.hp)
	wall.queue_free()
	target.queue_free()
	await frames(2)

## Shady Fella: trade with him, one card each, shoot him and he drops a card and runs.
func _shady_fella(map: Node, player: Node2D) -> void:
	var pm = player.get_node("PowerupManager")
	var input_manager = root.get_node("InputManager")
	pm.take_all_cards.rpc_id(1)
	var director = map.get_node("Events") # untyped: the script loads before the autoloads
	director.start_now(0)
	await frames(3)
	var event = director.get_node_or_null("Event_1")
	check(event != null, "Shady Fella appeared")
	if event == null:
		return
	check(event.offer.size() == 3, "he offers 3 cards: %s" % [event.offer])
	var fella: Node2D = event.body
	player.global_position = fella.global_position + Vector2(70, 0)
	await frames(5)
	await tap("interact")
	await frames(3)
	check(input_manager.choosing_card, "the trade opened")
	check(event.state == RoamingNpcRules.State.BUSY, "he waits while you choose")
	var first: StringName = event.offer[0]
	await tap("powerup_slot_1")
	await frames(4)
	check(pm.inventory[0].def == first, "got the card I picked: %s, hand %s" % [first, pm.inventory])
	check(event.offer.size() == 2 and not event.offer.has(first), "he has the other two left")
	check(not input_manager.choosing_card, "the trade closed")
	await tap("interact")
	await frames(3)
	check(not input_manager.choosing_card, "one card each")

	# Shoot him: a card drops where he stands, he runs off and is gone.
	player.global_position = fella.global_position + Vector2(-250, 0)
	await frames(3)
	var dropped_before := map.get_children().filter(func(c): return String(c.name).begins_with("DroppedCard_")).size()
	map.get_node("Combat").fire(player, player.global_position, PackedFloat32Array([0.0]), &"pistol", 600.0)
	check(await wait_until(func(): return event.state == RoamingNpcRules.State.FLEEING, 2.0), "shot: he runs")
	var dropped_after := map.get_children().filter(func(c): return String(c.name).begins_with("DroppedCard_")).size()
	check(dropped_after == dropped_before + 1, "one of his cards dropped")
	check(await wait_freed(event, 6.0), "and he is gone")
	check(director.active.is_empty(), "no event running")

## The maid: win, lose, and shooting her.
func _maid(map: Node, player: Node2D) -> void:
	var pm = player.get_node("PowerupManager")
	var health = player.get_node("HealthComponent")
	var holder = player.get_node("PlayerController/WeaponHolder")
	var director = map.get_node("Events")
	pm.take_all_cards.rpc_id(1)
	pm.grant_card.rpc_id(1, &"railshot")
	await frames(2)

	# Win: step in, click fast.
	var event = await _start_maid(director)
	if event == null:
		return
	check(event.spec.display_name == "Maid", "she is Shady Fella's alternative: %s" % event.spec.display_name)
	check(event.is_hittable(), "she can be shot while she waits")
	player.global_position = event.portal.global_position
	check(await wait_until(func(): return event.state == MaidRules.State.FIGHT, 2.0), "stepping into the portal starts the fight")
	check(health.pocketed and not player.visible, "the fighter vanishes from the match")
	check(not event.is_hittable(), "she is in there too")
	check(event.get_node_or_null("PocketOverlay") != null, "the pocket dimension shows on the fighter's screen")
	var hp: float = health.current_health
	health.apply_damage(40.0, 0.0, 0)
	check(health.current_health == hp, "nobody hurts a pocketed player")
	var ammo: int = LoadoutRules.active(holder.loadout).ammo
	Input.action_press("shoot")
	await frames(4)
	Input.action_release("shoot")
	check(LoadoutRules.active(holder.loadout).ammo == ammo, "and they can't shoot from there")
	await _mash(event, 6.0)
	check(event.state == MaidRules.State.LEAVING, "the fight is over")
	check(_card_count(pm) == 3, "won: two more cards, hand %s" % [pm.inventory])
	check(await wait_until(func(): return not health.pocketed and player.visible, 2.0), "back in the match")
	check(player.global_position.distance_to(event.portal.global_position) < 200.0, "thrown out next to the portal")
	check(await wait_freed(event, 6.0), "and she leaves")

	# Lose: step in, don't click.
	event = await _start_maid(director)
	if event == null:
		return
	player.global_position = event.portal.global_position
	check(await wait_until(func(): return event.state == MaidRules.State.FIGHT, 2.0), "in again")
	check(await wait_until(func(): return event.state != MaidRules.State.FIGHT, 6.0), "no clicks: she wins")
	check(_card_count(pm) == 0, "lost: every card is gone, hand %s" % [pm.inventory])
	check(await wait_until(func(): return not health.pocketed and player.visible, 2.0), "back in the match")
	check(map.spawn_points().any(func(spawn): return spawn.global_position.distance_to(player.global_position) < 5.0),
		"sent to a spawn point")
	check(await wait_freed(event, 6.0), "and she leaves")

	# Shoot her: she runs and the portal closes.
	event = await _start_maid(director)
	if event == null:
		return
	var away: Vector2 = (event.body.global_position - event.portal.global_position).normalized()
	player.global_position = event.body.global_position + away * 220.0
	await frames(2)
	var aim: float = (event.body.global_position - player.global_position).angle()
	map.get_node("Combat").fire(player, player.global_position, PackedFloat32Array([aim]), &"pistol", 600.0)
	check(await wait_until(func(): return event.state == MaidRules.State.FLEEING, 2.0), "shot: she runs")
	check(not health.pocketed, "nobody was pulled in")
	check(await wait_freed(event, 6.0), "and she is gone")
	check(director.active.is_empty(), "no event running")

## Starts the maid (Shady Fella's alternative, spec 0) and returns her event.
func _start_maid(director) -> Node:
	var before: int = director.active.size()
	director.start_now(0, true)
	await frames(3)
	var event = director.active.back() if director.active.size() > before else null
	check(event != null and "fighter" in event, "the maid appeared")
	return event

## Clicks (interact) as fast as the frames go, while the fight lasts.
func _mash(event, timeout_sec: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while event.state == MaidRules.State.FIGHT and Time.get_ticks_msec() < deadline:
		for pressed in [true, false]:
			var click := InputEventAction.new()
			click.action = &"interact"
			click.pressed = pressed
			Input.parse_input_event(click)
			await process_frame

func _card_count(pm) -> int:
	var count := 0
	for slot in pm.inventory:
		count += int(slot.count)
	return count

## Blackjack room: lock-in, deal, payout, send out, stays open.
func _blackjack(game_manager) -> void:
	game_manager.map_seed = 3
	var map: Node = load("res://tests/maps/events_test.tscn").instantiate()
	root.add_child(map)
	await frames(5)
	var player: Node2D = map.get_node("1")
	var director = map.get_node("Events")
	var room = map.get_node("Rooms/BlackjackRoom")
	check(room.is_closed(), "the blackjack room starts closed")
	check(not room.gates.is_empty(), "with gates in its doorways")
	director.start_now(0)
	await frames(3)
	var event = director.get_node_or_null("Event_1")
	check(event != null and event.table != null, "the blackjack event found its room and table")
	if event == null or event.table == null:
		return
	check(not room.is_closed(), "the doors open")
	var area: Rect2 = event.room_area()
	player.global_position = area.get_center() + Vector2(0, 220)
	var pm = player.get_node("PowerupManager")
	check(pm.get_used_inventory_slots() == 0, "the player comes with no cards")
	check(not map.get_node("CardDrops/CardsBlackjack").enabled, "no cards in the room before the game")
	await frames(4)
	check(PeaceZone.covers(player), "no fighting in the room")
	event.lock_now()
	check(await wait_until(func(): return event.phase == event.Phase.PLAYING, 2.0), "the doors shut and the game starts")
	check(room.is_closed(), "locked in")
	check(event.seated == ([1] as Array[int]), "the player sits at the table: %s" % [event.seated])
	await frames(3)
	var seat: Vector2 = event.table.seats()[event.seats[0]].global_position
	check(player.global_position.distance_to(seat) < 2.0, "moved to the seat")
	check(pm.get_used_inventory_slots() > 0, "given a stake: %s" % [pm.inventory])
	check(await wait_until(func(): return event.phase == event.Phase.RESULT, 20.0), "the result is in")
	await frames(3)
	var won: bool = event.results[0] != event.LOSE_ALL
	var held := 0
	for slot in pm.inventory:
		held += slot.count
	if won:
		check(held == 2 + event.results[0], "a win pays as many cards as the hand held (stake 2 + %d, holds %d)" % [event.results[0], held])
	else:
		check(held == 0, "a loss takes every card: %s" % [pm.inventory])
	var table = event.table
	check(await wait_freed(event, 10.0), "the event ends")
	await frames(3)
	check(not area.has_point(player.global_position), "sent back out: %s" % player.global_position)
	check(not is_instance_valid(table), "the table is gone")
	check(not room.is_closed() and room.gates.all(func(g): return g.is_open()), "the room stays open")
	var cards = map.get_node("CardDrops")
	check(await wait_until(func(): return cards.get_children().any(func(c): return String(c.name).begins_with("Powerup_CardsBlackjack_")), 4.0), "a card turns up in the room afterwards")
	check(not director._can_run(0), "once per match")
	map.free()

## Tutankhamun: wakes, burns, stays in his tomb, drops his staff (health cost, no ammo).
func _tutankhamun(game_manager) -> void:
	game_manager.map_seed = 3
	var map: Node = load("res://tests/maps/events_test.tscn").instantiate()
	root.add_child(map)
	await frames(5)
	var player: Node2D = map.get_node("1")
	var health = player.get_health_component()
	var director = map.get_node("Events")
	director.start_now(1)
	await frames(3)
	var event = director.get_node_or_null("Event_1")
	check(event != null and event.home != null, "Tutankhamun found his sarcophagus")
	if event == null or event.home == null:
		map.free()
		return
	check(event.body.visible and event.home.opened, "he wakes and the lid comes off")
	check(event.state == BossRules.State.BOUND, "held in his tomb")
	player.global_position = event.body.global_position + Vector2(-260, 0)
	check(await wait_until(func(): return health.current_health < 100.0, 4.0), "his fireball hit the player")
	check(health.is_burning(), "and set them burning")
	# Out of his sight: the burn keeps hurting for a while.
	player.global_position = Vector2(-2000, -2000)
	var after_hit: float = health.current_health
	await wait_until(func(): return false, 1.2)
	check(health.current_health < after_hit, "burning keeps hurting (%s -> %s)" % [after_hit, health.current_health])
	check(event.held_area.has_point(event.body.global_position), "still in his tomb")
	event.free_at_msec = 0
	check(await wait_until(func(): return event.state == BossRules.State.ROAMING, 2.0), "free after his time in the tomb")
	var where: Vector2 = event.body.global_position
	event.body.take_hit(10000.0, 1)
	await frames(3)
	check(event.state == BossRules.State.DEAD, "killed")
	var staff_pickup: Node2D = null
	var card_pickup: Node2D = null
	for child in map.get_children():
		if String(child.name).begins_with("DroppedWeapon_") and child.weapon_def.id == &"pharaoh_staff":
			staff_pickup = child
		if String(child.name).begins_with("DroppedCard_"):
			card_pickup = child
	check(staff_pickup != null and staff_pickup.global_position.distance_to(where) < 80.0, "he dropped his staff")
	check(card_pickup != null, "and a card")
	check(await wait_freed(event, 5.0), "and he is gone")
	if staff_pickup == null:
		map.free()
		return
	# The staff: fire costs health, there is no ammo.
	await wait_until(func(): return not health.is_burning() and not health.is_dead, 6.0)
	player.global_position = staff_pickup.global_position
	await frames(4)
	await tap("interact")
	await frames(3)
	var holder = player.get_weapon_holder()
	check(LoadoutRules.active(holder.loadout).def == &"pharaoh_staff", "picked up the staff: %s" % [holder.loadout.slots])
	var before: float = health.current_health
	var ammo_before: int = LoadoutRules.active(holder.loadout).ammo
	await create_timer(0.35).timeout # drawing it
	await tap("shoot")
	check(await wait_until(func(): return health.current_health < before, 2.0), "a fireball costs health (%s -> %s)" % [before, health.current_health])
	check(LoadoutRules.active(holder.loadout).ammo == ammo_before, "and no ammo")
	map.free()


## The Weeb: melee guard, never leaves his room, drops Dual Wield.
func _weeb(game_manager) -> void:
	game_manager.map_seed = 3
	var map: Node = load("res://tests/maps/events_test.tscn").instantiate()
	root.add_child(map)
	await frames(5)
	var player: Node2D = map.get_node("1")
	var health = player.get_health_component()
	var director = map.get_node("Events")
	director.start_now(2)
	await frames(3)
	var event = director.get_node_or_null("Event_1")
	check(event != null and event.home != null, "the Weeb found his altar")
	if event == null or event.home == null:
		map.free()
		return
	check(event.body.visible and event.state == BossRules.State.ROAMING, "he wakes and comes out after you: no hiding outside his room")
	check(is_equal_approx(event.hp, 300.0), "300 HP: %s" % event.hp)
	player.global_position = event.body.global_position + Vector2(-200, 60)
	check(await wait_until(func(): return health.current_health < 100.0, 5.0), "he dashed in and hit (hp %s)" % health.current_health)
	check(not event.holds_small_events(), "he holds no small events up")
	# One katana cut kills him, whatever his health.
	var holder = player.get_weapon_holder()
	holder._commit(LoadoutRules.with_weapon(load("res://src/entities/weapons/defs/katana.tres")), true)
	await frames(2)
	player.global_position = event.body.global_position + Vector2(-60, 0)
	await physics_frame
	var aim: float = (event.body.global_position - player.global_position).angle()
	map.get_node("Combat").fire(player, player.global_position, PackedFloat32Array([aim]), &"katana", 100.0)
	check(await wait_until(func(): return event.state == BossRules.State.DEAD, 2.0), "one katana cut kills him (hp %s)" % event.hp)
	var dual := false
	var weapon := false
	for child in map.get_children():
		if String(child.name).begins_with("DroppedCard_") and child.get("powerup_def") and child.powerup_def.id == &"dual_wield":
			dual = true
		if String(child.name).begins_with("DroppedWeapon_"):
			weapon = true
	check(dual, "he dropped Dual Wield")
	check(not weapon, "and no weapon")
	map.free()

## Pachinko on Tokyo Ruins: three balls max, sent out at the end, room stays open.
func _pachinko(game_manager) -> void:
	game_manager.map_seed = 4
	var map: Node = load("res://src/scenes/maps/tokyo_ruins.tscn").instantiate()
	root.add_child(map)
	await frames(5)
	var player: Node2D = map.get_node("1")
	var pm = player.get_node("PowerupManager")
	pm.take_all_cards.rpc_id(1)
	var director = map.get_node("Events")
	var index := -1
	for i in range(director.specs.size()):
		if director.specs[i].display_name == "Pachinko":
			index = i
	director.start_now(index)
	await frames(3)
	var event = director.get_node_or_null("Event_1")
	check(event != null and event.table != null, "pachinko found its parlor and machines")
	if event == null or event.table == null:
		map.free()
		return
	var room = event.room
	check(not room.is_closed(), "the parlor opens")
	var wins := 0
	for play in range(3):
		player.global_position = event.table.seats()[play].global_position
		await frames(4)
		await tap("interact")
		check(await wait_until(func(): return event.machine_user[play] == 1, 2.0), "play %d started" % (play + 1))
		var balls: Array = event._sessions[play].balls if event._sessions.has(play) else []
		check(balls.size() == 1, "one ball a play")
		wins += balls.filter(func(b): return b.win).size()
		check(await wait_until(func(): return event.machine_user[play] == 0, 6.0), "the machine is free again")
	var held := 0
	for slot in pm.inventory:
		held += slot.count
	check(held == wins, "a card per winning ball (%d won, holds %d)" % [wins, held])
	player.global_position = event.table.seats()[3].global_position
	await frames(4)
	await tap("interact")
	await frames(5)
	check(event.machine_user[3] == 0, "three tries, no more")
	var table = event.table
	var area: Rect2 = event.room_area()
	event.phase_ends_msec = 0 # time is up
	check(await wait_freed(event, 3.0), "the parlor's time ends")
	await frames(3)
	check(not area.has_point(player.global_position), "sent back out: %s" % player.global_position)
	check(not is_instance_valid(table), "the machines are gone")
	check(not room.is_closed(), "the parlor stays open")
	check(map.get_node("CardDrops/CardsParlor").enabled, "its card area is on")
	map.free()
