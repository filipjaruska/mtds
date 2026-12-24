extends SceneTree
## Two-process network test through the real lobby flow, in two parts that
## run side by side (tests/run.sh net), each a host and a client:
##   core    lobby settings, shooting, cards, respawn, riot shield, chat, Shady Fella
##   events  the blackjack room and Tutankhamun (on the events test map)
##   godot --headless --path . -s res://tests/net_match.gd -- --role=host --part=core
##   godot --headless --path . -s res://tests/net_match.gd -- --role=client --part=core
## Each process exits 0 when all of its checks passed.

const PORT := 18734 # core; events uses the next port
var PISTOL: float = load("res://src/entities/weapons/defs/pistol.tres").damage
const MAP_PATH := "res://tests/maps/test_arena.tscn"
const MAP_NAME := "TestArena"
const EVENTS_MAP := "res://tests/maps/events_test.tscn"

var _failures: Array[String] = []
var _started := false
var _role := "host"
var _chat_log: Array = [] # [peer id, text] as received
var _map_name := MAP_NAME
var _part := "core"

func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--role="):
				_role = arg.trim_prefix("--role=")
			elif arg.begins_with("--part="):
				_part = arg.trim_prefix("--part=")
		if _part == "events":
			_map_name = "EventsTest"
		if _role == "host":
			_run_host()
		else:
			_run_client()
	return false

func check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		printerr("[%s %s] FAIL %s" % [_part, _role, message])

## Waits until `thing` has been freed (no lambda holding on to the freed object).
func wait_freed(thing: Object, timeout_sec: float) -> bool:
	var ref: WeakRef = weakref(thing)
	return await wait_until(func(): return ref.get_ref() == null, timeout_sec)

func _port() -> int:
	return PORT + (1 if _part == "events" else 0)

func wait_until(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await process_frame
	return false

func seconds(sec: float) -> void:
	await create_timer(sec).timeout

func finish() -> void:
	print("[%s %s] NET: %d failures" % [_part, _role, _failures.size()])
	await seconds(0.5)
	quit(1 if not _failures.is_empty() else 0)

func _map() -> Node:
	return root.get_node_or_null(_map_name)

## Client: when the host kills it, asks for one shot pulled just before dying
## (a trade: it lands) and one pulled after (refused).
func _trade_on_death(me: Node2D, host: Node2D) -> void:
	var clock = root.get_node("NetClock")
	var health = me.get_health_component()
	var alive_at: float = clock.now()
	var start := Time.get_ticks_msec()
	while not health.is_dead and Time.get_ticks_msec() - start < 30000:
		alive_at = clock.now()
		await process_frame
	if not health.is_dead:
		return
	# At the host where it's drawn (it may still be sliding back from _dodge).
	var seen: float = clock.render_time()
	var direction: Vector2 = (host.motion.position_at(seen) - me.global_position).normalized()
	var origin: Vector2 = me.global_position + direction * 40.0
	var combat = _map().get_node("Combat")
	var aim := PackedFloat32Array([direction.angle()])
	combat.request_fire.rpc_id(1, origin, aim, &"pistol", seen, alive_at - 0.1)
	combat.request_fire.rpc_id(1, origin, aim, &"pistol", seen, clock.now())

## Host: moves `me` side to side across `shooter`'s line (up to 1500 px/s) until `done`.
func _dodge(me: Node2D, shooter: Node2D, done: Callable) -> void:
	var center := me.global_position
	var side := (center - shooter.global_position).orthogonal().normalized()
	var start := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - start < 8000 and is_instance_valid(me):
		me.global_position = center + side * 60.0 * sin(TAU * 4.0 * (Time.get_ticks_msec() - start) / 1000.0)
		await process_frame
	if is_instance_valid(me):
		me.global_position = center

func _player(id: int) -> Node:
	var map := _map()
	return map.get_node_or_null(str(id)) if map else null

func _listen_to_chat() -> void:
	root.get_node("ChatManager").message_received.connect(func(id: int, text: String) -> void:
		_chat_log.append([id, text]))

func _chat_from(peer_id: int) -> Array:
	return _chat_log.filter(func(entry): return entry[0] == peer_id)

func _run_host() -> void:
	_listen_to_chat()
	var peer := ENetMultiplayerPeer.new()
	peer.create_server(_port(), 4)
	root.multiplayer.multiplayer_peer = peer
	root.get_node("GameManager").local_player_name = "Host"
	change_scene_to_file("res://src/ui/menus/lobby.tscn")

	var gm = root.get_node("GameManager")
	check(await wait_until(func(): return gm.players.size() == 2, 15.0), "client registered in lobby")
	var client_id: int = 0
	for id in gm.players:
		if id != 1:
			client_id = id
	check(await wait_until(func(): return gm.get_player(client_id).get("color", Color.WHITE).is_equal_approx(Color(1, 0, 0)), 5.0), "the client's new colour reached the lobby")
	var lobby = current_scene
	if _part == "events":
		await _host_events(lobby, gm, client_id)
		finish()
		return
	# Host picks the lobby settings; the client must see all of them (see _run_client).
	gm.set_map(MAP_PATH)
	lobby._on_gametype_dropdown_item_selected(1) # teams
	check(gm.get_team(1) != gm.get_team(client_id), "host and client on different teams")
	await seconds(0.5)
	lobby._on_start_pressed()
	check(await wait_until(func(): return _player(1) != null and _player(client_id) != null, 5.0), "players spawned")
	var host_health = _player(1).get_health_component()
	var lag: float = root.get_node("NetClock").host_lag()
	check(lag > 0.0 and lag < 0.05, "the host's own shots wait about as long as the client's take to arrive (%.1f ms)" % (lag * 1000.0))
	# Lag compensation: the host dodges side to side while the client shoots at where it sees it.
	_dodge(_player(1), _player(client_id), func() -> bool: return host_health.current_health < 100.0)
	await seconds(1.0)

	var client_holder = _player(client_id).get_weapon_holder()
	check(LoadoutRules.active(client_holder.loadout).get("def") == &"pistol", "host mirrors client loadout")

	# The client shoots the host once (see _run_client).
	check(await wait_until(func(): return host_health.current_health < 100.0, 6.0), "client shot the dodging host where it saw it")
	check(is_equal_approx(host_health.current_health, 100.0 - PISTOL), "host took a pistol shot (%s), has %s" % [PISTOL, host_health.current_health])
	check(is_equal_approx(gm.match_stats.get(client_id, {}).get("damage_dealt", 0.0), PISTOL), "damage stat recorded for client")

	# The client activates Armor and Dual Wield; the host must mirror both.
	var client_pm = _player(client_id).get_node("PowerupManager")
	check(await wait_until(func(): return not PowerupRules.find(client_pm.active, &"armor").is_empty(), 6.0), "host mirrors client's armor")
	check(await wait_until(func(): return LoadoutRules.is_dual(client_holder.loadout), 6.0), "host mirrors client's dual wield loadout")
	var client_health = _player(client_id).get_health_component()
	client_health.apply_damage(20.0, 0.0, 1)
	check(is_equal_approx(client_health.current_health, 83.0), "armor reduced damage on the host, hp=%s" % client_health.current_health)
	
	# Host kills the client; the host decides the respawn.
	client_health.apply_damage(500.0, 0.0, 1)
	check(client_health.is_dead, "client dead on host")
	check(gm.match_stats.get(1, {}).get("kills", 0) == 1, "kill recorded for host")
	# Trades (see _trade_on_death): pulled before dying lands, pulled after doesn't.
	var dealt_by_client := func() -> float: return gm.match_stats.get(client_id, {}).get("damage_dealt", 0.0)
	check(await wait_until(func(): return dealt_by_client.call() >= 2.0 * PISTOL, 4.0), "a shot the client fired just before dying still lands")
	await seconds(0.5)
	check(is_equal_approx(dealt_by_client.call(), 2.0 * PISTOL), "one fired after dying is refused (dealt %s)" % dealt_by_client.call())
	check(await wait_until(func(): return not client_health.is_dead, 4.0), "client respawned")
	check(is_equal_approx(client_health.current_health, 100.0), "client respawned with full health")

	# Riot Shield across the network: the client must see it appear and shatter.
	_player(1).get_node("PowerupManager")._sync_activate.rpc(&"armor", 1)
	await seconds(1.5)
	var shield = _player(1).get_node_or_null("PlayerController/RiotShield")
	check(shield != null, "host raised its riot shield")
	if shield:
		shield.take_hit(9999.0)
	_player(1).get_node("PowerupManager").expire(&"armor") # its damage resist would skew the Railshot check

	# Chat: the client said hello and then spammed (see _run_client).
	check(await wait_until(func(): return _chat_from(client_id).size() > 0, 6.0), "host received the client's chat")
	var from_client := _chat_from(client_id)
	check(not from_client.is_empty() and from_client[0][1] == "hello host", "chat text intact: %s" % [from_client])
	check(from_client.size() == 3, "spam cut to the rate limit (got %d)" % from_client.size())

	# Shady Fella: the host starts him, the client trades (see _run_client),
	# then the host shoots him.
	var director = _map().get_node("Events")
	director.start_now(0)
	check(await wait_until(func(): return director.has_node("Event_1"), 2.0), "Shady Fella started on the host")
	var fella_event = director.get_node_or_null("Event_1")
	if fella_event:
		check(await wait_until(func(): return fella_event.offer.size() == 2, 15.0), "the client took one of his 3 cards")
		check(await wait_until(func(): return client_pm.hand_ids.size() == 1, 4.0), "the host knows the client holds it: %s" % [client_pm.hand_ids])
		fella_event.body.take_hit(10.0, 1)
		check(fella_event.state == RoamingNpcRules.State.FLEEING, "shot: he runs")

	# Cards (see _client_cards): the client's Railshot lands once, the second beam is refused.
	var dealt := func() -> float: return gm.match_stats.get(client_id, {}).get("damage_dealt", 0.0)
	var beam := PowerupRules.rail_damage(PowerupDefs.get_def(&"railshot"), 1, 16, PISTOL, 1)
	check(await wait_until(func(): return dealt.call() > 2.0 * PISTOL, 25.0), "the client's Railshot hit the host")
	await seconds(1.0)
	check(is_equal_approx(dealt.call(), 2.0 * PISTOL + beam), "one beam of 16 pistol rounds (%s damage), the second refused (dealt %s)" % [beam, dealt.call()])

	# Switcheroo: the client stands in the host's aim; three cards swap them and daze it.
	var host_player := _player(1)
	var client_player := _player(client_id)
	var swap_def := PowerupDefs.get_def(&"switcheroo")
	var effects = host_player.get_node("CardEffects")
	check(await wait_until(func(): return effects.find_swap_target(swap_def, 3) == client_player, 10.0), "the client stands in the host's aim")
	var host_was: Vector2 = host_player.global_position
	var client_was: Vector2 = client_player.global_position
	host_player.get_node("PowerupManager")._sync_activate.rpc(&"switcheroo", 3)
	check(await wait_until(func(): return host_player.global_position.distance_to(client_was) < 30.0 \
		and client_player.global_position.distance_to(host_was) < 30.0, 3.0),
		"host and client swapped places: host %s -> %s (client was %s), client %s -> %s" % [host_was, host_player.global_position, client_was, client_was, client_player.global_position])

	# The maid: the client steps into her portal and clicks her off (see _client_maid).
	await seconds(3.5) # the client finishes its Switcheroo checks
	var hand_before: int = client_pm.hand_ids.size()
	director.start_now(0, true)
	check(await wait_until(func(): return director.has_node("Event_2"), 2.0), "the maid started on the host")
	var maid = director.get_node_or_null("Event_2")
	if maid:
		var pocket_health = client_player.get_health_component()
		check(await wait_until(func(): return maid.state == MaidRules.State.FIGHT and maid.fighter == client_id, 15.0), "the client stepped into her portal")
		check(pocket_health.pocketed and not client_player.visible, "the host sees the client vanish")
		check(await wait_until(func(): return maid.state != MaidRules.State.FIGHT, 10.0), "the fight ended")
		# A card the client walks over may come on top of the two.
		check(await wait_until(func(): return client_pm.hand_ids.size() >= hand_before + 2, 4.0),
			"the client won two cards: %d -> %s" % [hand_before, client_pm.hand_ids])
		check(await wait_until(func(): return not pocket_health.pocketed and client_player.visible, 3.0), "the host sees the client back")
		check(await wait_freed(maid, 6.0), "she left")

	await seconds(6.0) # let the client finish its checks

	# Results: Continue takes only the host back to the lobby; its new match
	# takes the client, still looking at its results, straight in.
	gm.finish_match_now()
	var host_lobby = current_scene
	check(await wait_until(func(): return is_instance_valid(host_lobby._match_results_overlay), 3.0), "the host sees the results")
	await seconds(1.0)
	if is_instance_valid(host_lobby._match_results_overlay):
		host_lobby._match_results_overlay.continue_button.pressed.emit()
	check(await wait_until(func(): return _map() == null and host_lobby.visible, 3.0), "Continue takes the host back to the lobby")
	await seconds(3.0) # the client checks its results stayed
	host_lobby.start_game.rpc(MAP_PATH, 5)
	check(await wait_until(func(): return _player(client_id) != null, 8.0), "the new match has the client in it")
	await seconds(3.0) # let the client finish its checks
	finish()

## Host, events part: a match on the events test map; blackjack, then Tutankhamun.
func _host_events(lobby, gm, client_id: int) -> void:
	# Blackjack: a new match on a map with the room. Both players go in, the
	# host shuts the doors, the cards are dealt (see _run_client).
	lobby.start_game.rpc(EVENTS_MAP, 3)
	check(await wait_until(func(): return _player(1) != null and _player(client_id) != null, 5.0), "blackjack map started")
	check(await wait_until(func(): return _map().layout_agreed.has(client_id), 5.0), "the client built the same map layout: differs=%s" % [_map().layout_differs])
	await seconds(1.0)
	var director = _map().get_node("Events")
	director.start_now(0)
	check(await wait_until(func(): return director.has_node("Event_1"), 2.0), "blackjack started on the host")
	var table_event = director.get_node_or_null("Event_1")
	if table_event:
		var area: Rect2 = table_event.room_area()
		_player(1).global_position = area.get_center() + Vector2(-100, 220)
		check(await wait_until(func(): return table_event.players_inside().size() == 2, 10.0), "both players in the room: %s" % [table_event.players_inside()])
		table_event.lock_now()
		check(await wait_until(func(): return table_event.phase == table_event.Phase.RESULT, 25.0), "the game was played")
		var client_seat: int = table_event.seated.find(client_id)
		check(client_seat >= 0 and table_event.seated.has(1), "both at the table: %s" % [table_event.seated])
		var client_hand = _player(client_id).get_node("PowerupManager")
		if client_seat >= 0:
			var won: bool = table_event.results[client_seat] != table_event.LOSE_ALL
			check(await wait_until(func(): return client_hand.hand_ids.is_empty() != won, 4.0), "the host knows what the client kept (won=%s, %s)" % [won, client_hand.hand_ids])
		check(await wait_freed(table_event, 10.0), "the blackjack event ended")
		check(await wait_until(func(): return not area.has_point(_player(client_id).global_position), 3.0), "the client went back out")
	await seconds(4.0) # let the client finish its blackjack checks

	# Tutankhamun: wakes, the client sees him; the host kills him, the client
	# sees his staff on the floor.
	director.start_now(1)
	check(await wait_until(func(): return director.has_node("Event_2"), 2.0), "Tutankhamun woke on the host")
	var tut = director.get_node_or_null("Event_2")
	await seconds(2.0)
	if tut:
		tut.body.take_hit(10000.0, 1)
		check(tut.state == BossRules.State.DEAD, "the host killed him")
	await seconds(4.0) # let the client finish its checks

func _run_client() -> void:
	# Retry until the host is listening, so the client may start first.
	var connected := false
	var deadline := Time.get_ticks_msec() + 20000
	while not connected and Time.get_ticks_msec() < deadline:
		var peer := ENetMultiplayerPeer.new()
		peer.create_client("127.0.0.1", _port())
		root.multiplayer.multiplayer_peer = peer
		connected = await wait_until(func(): return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, 3.0)
		if not connected:
			peer.close()
	check(connected, "connected")
	root.get_node("GameManager").local_player_name = "Client"
	change_scene_to_file("res://src/ui/menus/lobby.tscn")

	var my_id := root.multiplayer.get_unique_id()
	# Customize opened over the lobby: a new colour reaches the host (see _run_host).
	# Set directly, not saved: tests must not touch the real settings file.
	check(await wait_until(func(): return root.get_node("GameManager").players.has(my_id), 10.0), "client registered")
	var settings = root.get_node("GameSettings")
	settings.player_name = "Client"
	settings.player_color = Color(1, 0, 0)
	settings.profile_changed.emit()
	if _part == "events":
		await _client_events(my_id)
		finish()
		return
	check(await wait_until(func(): return _player(1) != null and _player(my_id) != null, 20.0), "match started on client")
	_listen_to_chat()
	var chat = root.get_node("ChatManager")
	chat.send("  hello   host ")
	for i in range(4):
		chat.send("spam %d" % i)
	check(await wait_until(func(): return _chat_from(my_id).size() > 0, 6.0), "client sees its own message come back")
	check(_chat_from(my_id)[0][1] == "hello host" if not _chat_from(my_id).is_empty() else false, "message was cleaned by the host")
	var gm = root.get_node("GameManager")
	check(gm.get_game_type() == "teams", "client sees host's game type, got %s" % gm.get_game_type())
	check(gm.get_map() == MAP_PATH, "client sees host's map, got %s" % gm.get_map())
	var lobby = current_scene
	check(lobby.map_dropdown.get_item_text(lobby.map_dropdown.selected) == "test_arena", "client map dropdown shows the host's map")
	check(lobby.game_type_dropdown.selected == 1, "client dropdown shows the host's game type")
	await seconds(1.5)

	var me: Node2D = _player(my_id)
	var host: Node2D = _player(1)
	check(LoadoutRules.active(host.get_weapon_holder().loadout).get("def") == &"pistol", "client mirrors host loadout")

	# Shoot at the host where it's drawn: it is dodging fast (see _dodge), so
	# only checking where the client saw it (lag compensation) hits.
	var seen: Vector2 = host.motion.position_at(root.get_node("NetClock").render_time())
	check(seen.distance_to(host.global_position) > 1.0, "the host is dodging when the client shoots")
	var direction := (seen - me.global_position).normalized()
	var origin := me.global_position + direction * 40.0
	var combat = _map().get_node("Combat")
	var told: Array = []
	combat.hit_told.connect(func(shooter_id: int, landed: bool) -> void: told.append([shooter_id, landed]))
	combat.fire(me, origin, PackedFloat32Array([direction.angle()]), &"pistol", 2000.0)
	check(await wait_until(func(): return not told.is_empty(), 6.0), "the host told the client whether its bullet landed")
	check(told.size() > 0 and told[0] == [my_id, true], "it landed, so the client shows the hit: %s" % [told])

	var host_health = host.get_health_component()
	check(await wait_until(func(): return host_health.current_health < 100.0, 6.0), "client sees host damaged")
	check(is_equal_approx(host_health.current_health, 100.0 - PISTOL), "client sees host at %s, got %s" % [100.0 - PISTOL, host_health.current_health])
	_trade_on_death(me, host)
	
	var my_pm = me.get_node("PowerupManager")
	my_pm._sync_activate.rpc(&"armor", 1)
	my_pm._sync_activate.rpc(&"dual_wield", 1)
	check(LoadoutRules.is_dual(me.get_weapon_holder().loadout), "client dual wields")

	var my_health = me.get_health_component()
	check(await wait_until(func(): return my_health.is_dead, 6.0), "client sees own death")
	check(not me.visible, "dead player hidden")
	check(await wait_until(func(): return not my_health.is_dead, 4.0), "client sees own respawn")
	check(is_equal_approx(my_health.current_health, 100.0), "client full health after respawn")
	check(me.visible, "respawned player visible")

	check(await wait_until(func(): return host.has_node("PlayerController/RiotShield"), 8.0), "client sees the host's riot shield")
	check(await wait_until(func(): return not host.has_node("PlayerController/RiotShield"), 8.0), "client sees the shield shatter")

	# Shady Fella: walk up to him, open the trade, take his first card.
	var director = _map().get_node("Events")
	check(await wait_until(func(): return director.has_node("Event_1"), 15.0), "client sees Shady Fella")
	var fella_event = director.get_node_or_null("Event_1")
	if fella_event:
		var fella: Node2D = fella_event.body
		check(await wait_until(func(): return fella_event.offer.size() == 3 and fella.position != Vector2.ZERO, 3.0), "his place and cards reached the client")
		me.global_position = fella.global_position + Vector2(60, 0)
		await seconds(0.5) # the host sees me arrive
		var input_manager = root.get_node("InputManager")
		fella_event.request_open.rpc_id(1)
		check(await wait_until(func(): return input_manager.choosing_card, 3.0), "the trade opened on the client")
		var first: StringName = fella_event.offer[0]
		fella_event.request_pick.rpc_id(1, 0)
		check(await wait_until(func(): return my_pm.inventory[0].def == first, 3.0), "client got %s: %s" % [first, my_pm.inventory])
		check(await wait_until(func(): return not input_manager.choosing_card, 3.0), "the trade closed")
		check(await wait_until(func(): return fella_event.state == RoamingNpcRules.State.FLEEING, 8.0), "client sees him run when shot")
		check(_map().get_children().any(func(c): return String(c.name).begins_with("DroppedCard_")), "client sees the card he dropped")
		check(await wait_freed(fella_event, 6.0), "client sees him go")

	await _client_cards(me, host)
	finish()

## Client, core part: the new cards across the network (see the end of _run_host).
func _client_cards(me: Node2D, host: Node2D) -> void:
	var my_pm = me.get_node("PowerupManager")
	var combat = _map().get_node("Combat")
	# Railshot: a full pistol magazine at one stack (PowerupRules.rail_damage). The
	# host takes the card from its own view, so a second beam on the same card is refused.
	my_pm._sync_activate.rpc(&"railshot", 1)
	await seconds(0.3)
	var aim := (host.global_position - me.global_position).angle()
	combat.fire_rail(me, me.global_position, aim, &"pistol", 16)
	await seconds(0.3)
	combat.request_rail.rpc_id(1, me.global_position, aim, &"pistol", 16)
	await seconds(1.5)

	# Switcheroo (see _run_host): stand in the host's aim, get swapped and dazed.
	var host_aim: float = host.get_player_controller().global_rotation
	var host_spot: Vector2 = host.global_position
	me.global_position = host_spot + Vector2.RIGHT.rotated(host_aim) * 400.0
	check(await wait_until(func(): return me.global_position.distance_to(host_spot) < 30.0, 15.0), "client swapped to where the host stood")
	check(me.get_player_controller().is_dazed(), "three cards: the client is dazed")
	await seconds(3.0) # stay connected while the host checks the swap
	await _client_maid(me)
	await _client_results()

## Client: the host ends the match and goes back to the lobby; my results stay
## until its new match takes me in (see _run_host).
func _client_results() -> void:
	var lobby = current_scene
	var gm = root.get_node("GameManager")
	var audio = root.get_node("AudioManager")
	var my_id := root.multiplayer.get_unique_id()
	check(await wait_until(func(): return is_instance_valid(lobby._match_results_overlay), 15.0), "client sees the results")
	check(gm.is_state(gm.GameState.GAME_OVER), "client entered GAME_OVER state")
	var match_over_stream = audio._playable(audio.BANK.match_over)
	check(audio._flat.any(func(v): return v.stream == match_over_stream), "client played match_over sound")
	var old_map_id := _map().get_instance_id() if _map() else 0
	await seconds(3.0) # the host has pressed Continue by now
	check(is_instance_valid(lobby._match_results_overlay), "the host's Continue left the client's results alone")
	check(await wait_until(func(): return not is_instance_valid(lobby._match_results_overlay) \
		and _map() != null and _map().get_instance_id() != old_map_id and _player(my_id) != null, 10.0), "the host's new match took the client straight in")

## Client: the maid (see _run_host): step into her portal, click as fast as the
## frames go, win.
func _client_maid(me: Node2D) -> void:
	var director = _map().get_node("Events")
	check(await wait_until(func(): return director.has_node("Event_2"), 15.0), "client sees the maid")
	var maid = director.get_node_or_null("Event_2")
	if maid == null:
		return
	check(await wait_until(func(): return maid.portal.position != Vector2.ZERO, 3.0), "her portal reached the client")
	var hand = me.get_node("PowerupManager")
	var cards_before := _card_count(hand)
	me.global_position = maid.portal.global_position
	check(await wait_until(func(): return maid.has_node("PocketOverlay"), 5.0), "the pocket dimension opened on the client")
	var overlay = maid.get_node_or_null("PocketOverlay")
	var health = me.get_health_component()
	check(health.pocketed and not me.visible, "the client is pocketed")
	var deadline := Time.get_ticks_msec() + 8000
	while maid.state == MaidRules.State.FIGHT and Time.get_ticks_msec() < deadline:
		for pressed in [true, false]:
			var click := InputEventAction.new()
			click.action = &"interact"
			click.pressed = pressed
			Input.parse_input_event(click)
			await process_frame
	# A card lying where the client lands may come on top of the two.
	check(await wait_until(func(): return _card_count(hand) >= cards_before + 2, 3.0),
		"the client won two cards: %d -> %d" % [cards_before, _card_count(hand)])
	check(await wait_until(func(): return not health.pocketed and me.visible, 3.0), "the client is back in the match")
	if overlay:
		check(await wait_freed(overlay, 3.0), "the pocket dimension closed")
	await seconds(4.0) # stay connected while the host checks

func _card_count(hand) -> int:
	var count := 0
	for slot in hand.inventory:
		count += int(slot.count)
	return count

## Client, events part (see _host_events): walk into the blackjack room, play,
## get sent out; then see Tutankhamun wake and drop his staff.
func _client_events(my_id: int) -> void:
	# Blackjack (see _host_events): walk in, play, get sent out.
	check(await wait_until(func(): return _player(my_id) != null and _map().has_node("Events/Event_1"), 20.0), "client sees the blackjack room open")
	var table_event = _map().get_node_or_null("Events/Event_1")
	if table_event:
		var me: Node2D = _player(my_id)
		var room = _map().get_node("Rooms/BlackjackRoom")
		check(await wait_until(func(): return not room.is_closed(), 3.0), "the doors open on the client")
		var area: Rect2 = table_event.room_area()
		me.global_position = area.get_center() + Vector2(100, 220)
		check(await wait_until(func(): return table_event.phase == table_event.Phase.PLAYING, 15.0), "client sees the game start")
		check(room.is_closed(), "locked in on the client")
		check(table_event.seated.has(my_id), "client sits at the table")
		var seat_index: int = table_event.seated.find(my_id)
		if seat_index >= 0:
			var seat: Vector2 = table_event.table.seats()[table_event.seats[seat_index]].global_position
			check(await wait_until(func(): return me.global_position.distance_to(seat) < 2.0, 3.0), "client moved to its seat")
		var hand = me.get_node("PowerupManager")
		check(await wait_until(func(): return hand.get_used_inventory_slots() > 0, 3.0), "client was given a stake")
		check(await wait_until(func(): return table_event.phase == table_event.Phase.RESULT, 25.0), "client sees the result")
		if seat_index >= 0:
			var won: bool = table_event.results[seat_index] != table_event.LOSE_ALL
			check(await wait_until(func(): return (hand.get_used_inventory_slots() > 0) == won, 3.0), "client kept its cards only if it won (won=%s)" % won)
		var table = table_event.table
		check(await wait_freed(table_event, 10.0), "client sees the event end")
		check(not area.has_point(me.global_position), "client sent back out: %s" % me.global_position)
		check(not is_instance_valid(table), "client sees the table gone")
		check(not room.is_closed(), "the room stays open on the client")

	# Tutankhamun (see _run_host).
	var director = _map().get_node("Events")
	check(await wait_until(func(): return director.has_node("Event_2"), 10.0), "client sees Tutankhamun wake")
	var tut = director.get_node_or_null("Event_2")
	if tut:
		check(await wait_until(func(): return tut.body.visible and tut.home.opened, 3.0), "client sees him step out of his sarcophagus")
		check(await wait_until(func(): return _map().get_children().any(func(c): return String(c.name).begins_with("DroppedWeapon_") and c.weapon_def.id == &"pharaoh_staff"), 8.0), "client sees the staff he dropped")
