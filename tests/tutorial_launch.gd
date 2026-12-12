extends SceneTree
## Tutorial from the main menu: one click, no hosting/joining, straight into the
## map; signs show real key bindings; targets take hits; Esc -> Leave tutorial
## returns to the menu.
##   godot --headless --path . -s res://tests/tutorial_launch.gd

var _started := false
var _fails := 0

func _process(_d: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false

func check(ok: bool, msg: String) -> void:
	print(("ok    " if ok else "FAIL  ") + msg)
	if not ok:
		_fails += 1

func frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _run() -> void:
	var gm: Node = root.get_node("GameManager")
	var settings: Node = root.get_node("GameSettings")
	var launcher: GDScript = load("res://src/systems/tutorial_launcher.gd")
	var was_seen: bool = settings.tutorial_seen
	# Seen it before: the game opens on the menu as usual.
	settings.tutorial_seen = true
	check(not launcher.launch_if_first_time(self), "not the first launch: no tutorial")
	# The very first launch plays it by itself (the splash asks).
	settings.tutorial_seen = false
	check(launcher.launch_if_first_time(self), "the first launch plays the tutorial")
	await frames(15)
	check(settings.tutorial_seen, "and it counts as seen from then on")
	settings.tutorial_seen = was_seen
	settings.save_settings() # the real settings file as it was

	var map: Node = root.get_node_or_null("Tutorial")
	check(map != null, "the tutorial map is running")
	check(root.multiplayer.multiplayer_peer is OfflineMultiplayerPeer, "no hosting or joining")
	check(gm.tutorial_mode and gm.is_state(gm.GameState.PLAYING), "tutorial session playing")
	if map == null:
		quit(1)
		return
	var player: Node2D = map.get_node_or_null("1")
	check(player != null and player.global_position == map.get_node("SpawnLocations/0").global_position, "player spawned at the start")
	var sign_text: String = map.get_node("Signs/Sign1").text
	check(not sign_text.contains("{") and sign_text.contains("["), "signs show key bindings: " + sign_text.split("\n")[0])

	# Shoot the first target in the shooting room.
	var target: Node2D = map.get_node("Targets/Target1")
	player.global_position = target.global_position + Vector2(-250, 0)
	await physics_frame
	await physics_frame
	map.get_node("Combat").fire(player, player.global_position, PackedFloat32Array([0.0]), &"pistol", 650.0)
	await create_timer(0.4).timeout # the bullet has to fly there first
	check(target.hp < target.MAX_HP, "a shot damages the target (hp %.0f)" % target.hp)

	# The cards room: cards that work on your own, and a pair to stack.
	check(map.has_node("CardDrops/Stack_1") and map.has_node("CardDrops/Stack_2"), "the cards room has a pair to stack")
	check(map.get_node("Signs/Sign3").text.contains("stack"), "the cards room's sign says how to stack")
	check(not map.has_node("WeaponDrops/Weapon_katana"), "no katana in the tutorial")
	for drop in map.get_node("CardDrops").get_children():
		check(not [&"switcheroo", &"sixth_sense"].has(drop.powerup_def.id), "only cards that work alone: %s" % drop.powerup_def.id)
	check(map.get_node("Signs").get_child_count() == 5, "five rooms, five signs")

	# The events room: Shady Fella turns up while you are in it, and stays in it.
	var director = map.get_node("Events")
	check(director.active.is_empty(), "no event before the events room")
	player.global_position = Vector2(90 * 64, 6 * 64)
	var deadline := Time.get_ticks_msec() + 3000
	while director.active.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not director.active.is_empty(), "Shady Fella turns up in the events room")
	if not director.active.is_empty():
		var fella: Node2D = director.active[0].body
		await create_timer(0.5).timeout
		var room := Rect2(Vector2(map.events_room.position) * 64.0, Vector2(map.events_room.size) * 64.0)
		check(room.has_point(fella.global_position), "and keeps to it: %s" % fella.global_position)
		director.active[0].finish()
		await create_timer(0.3).timeout
		deadline = Time.get_ticks_msec() + 4000
		while director.active.is_empty() and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not director.active.is_empty(), "he comes back while you stay")

	var menu = current_scene.get_children().filter(func(c): return c is CanvasLayer and c.has_method("is_open"))[0]
	menu._set_open(true)
	check(not menu._end_match.visible and menu._leave.text == "Leave tutorial", "Esc menu fits the tutorial")
	menu._on_leave()
	menu._on_leave()
	await frames(10)
	check(current_scene != null and current_scene.scene_file_path.ends_with("main.tscn"), "back in the main menu")
	check(not gm.tutorial_mode and is_equal_approx(gm.get_match_duration(), gm.RULES.match_seconds), "normal match settings restored")

	# Options -> Game has it any time.
	change_scene_to_file("res://src/ui/menus/options.tscn")
	await frames(5)
	var button: Button = current_scene.get_node("%PlayTutorial")
	check(not button.disabled, "Options -> Play tutorial is there outside a lobby")
	button.pressed.emit()
	await frames(15)
	check(root.get_node_or_null("Tutorial") != null and gm.tutorial_mode, "Options -> Play tutorial starts it")
	var menu2 = current_scene.get_children().filter(func(c): return c is CanvasLayer and c.has_method("is_open"))[0]
	menu2._on_leave()
	menu2._on_leave()
	await frames(10)

	print("TUTORIAL CHECK: %d failures" % _fails)
	quit(1 if _fails else 0)
