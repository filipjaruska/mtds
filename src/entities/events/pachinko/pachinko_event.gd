extends RoomGameEvent
class_name PachinkoEvent
## The pachinko parlor (a room game, see RoomGameEvent), played differently
## from blackjack: nobody is locked in. While the parlor is open there are a
## few machines (the table's seats); walk up to a free one and press interact
## to play it, first come first served. A play is one ball dropping through
## the pins (PachinkoRules); in the middle pocket it wins a random card. Each
## player has three tries. Nobody loses cards. When the time is up the machines
## switch off (balls already dropping land first), everyone in the parlor is
## sent back out to spawn points and the room stays open, its card area on.

@export_group("Pachinko")
## Balls per player.
@export_range(1, 10) var tries_per_player: int = 3
## Chance that a ball lands in the winning pocket.
@export_range(0.0, 1.0, 0.01) var win_chance: float = 0.33
## How long one ball takes to drop.
@export_range(0.3, 5.0, 0.1, "suffix:s") var ball_seconds: float = 1.4
## How close to a machine a player must stand to play it.
@export_range(30.0, 200.0, 5.0, "suffix:px") var reach: float = 90.0
@export var line_win: String = "Lucky~!"
@export var line_close: String = "Thank you for playing, master!"
@export_group("Sounds")
@export var launch_sound: AudioStream
## One per row, the last one repeats.
@export var pin_sounds: Array[AudioStream] = []
@export var win_sound: AudioStream
@export var miss_sound: AudioStream
@export_group("")

const BALL := preload("res://src/entities/events/pachinko/pachinko_ball.tscn")
const PROMPT := preload("res://src/ui/library/prompt_tag.tscn")
const ROW_HEIGHT := 12.0
const STEP_WIDTH := 7.0

## Every peer: peer id per machine (0 = free).
var machine_user: Array[int] = []

# Host only.
var _played := {}
var _sessions := {} # seat -> {peer, balls, started, paid}

var _shows := {} # seat -> {balls, started, nodes: Array}
var _prompt: Label
var _focus_seat := -1
var _my_tries := 0
var _seat_keys: Array[Node2D] = []

func _ready() -> void:
	super._ready()
	if table == null:
		return
	for i in range(table.seats().size()):
		machine_user.append(0)
		_seat_keys.append(table.seats()[i])
	_prompt = PROMPT.instantiate()
	add_child(_prompt)

# --- Host -------------------------------------------------------------------------------

func _open_time_up() -> void:
	# Let dropping balls land, then send everyone out.
	if _sessions.is_empty():
		_say_all.rpc(line_close)
		_inside = players_inside()
		_send_out()

func _accepting() -> bool:
	return phase == Phase.OPEN and Time.get_ticks_msec() < phase_ends_msec

@rpc("any_peer", "call_local", "reliable")
func request_play(seat: int) -> void:
	if not multiplayer.is_server() or table == null:
		return
	var peer := multiplayer.get_remote_sender_id()
	var player := _player(peer)
	if not _accepting() or seat < 0 or seat >= machine_user.size() or machine_user[seat] != 0 \
			or int(_played.get(peer, 0)) >= tries_per_player or player == null or player.get_health_component().is_dead \
			or player.global_position.distance_to(table.seats()[seat].global_position) > reach:
		return
	_played[peer] = int(_played.get(peer, 0)) + 1
	var balls := PachinkoRules.roll_balls(1, win_chance, rng)
	_sessions[seat] = {"peer": peer, "balls": balls, "started": Time.get_ticks_msec(), "paid": 0}
	_start_machine.rpc(seat, peer, balls)

func _pay_out() -> void:
	var now := Time.get_ticks_msec()
	for seat in _sessions.keys():
		var session: Dictionary = _sessions[seat]
		var landed := mini(int((now - session.started) / (ball_seconds * 1000.0)), session.balls.size())
		while session.paid < landed:
			var ball: Dictionary = session.balls[session.paid]
			session.paid += 1
			var player := _player(session.peer)
			if ball.win and player:
				player.get_node("PowerupManager").grant_card.rpc_id(session.peer, PowerupDefs.random_id())
				_say_all.rpc(line_win)
		if landed >= session.balls.size() and now - session.started >= int((session.balls.size() + 0.6) * ball_seconds * 1000.0):
			_sessions.erase(seat)
			_free_machine.rpc(seat)

func _process(delta: float) -> void:
	super._process(delta)
	if table == null:
		return
	if multiplayer.is_server():
		_pay_out()
	_show_balls()
	_local_prompt()

# --- Host -> everyone ------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _start_machine(seat: int, peer: int, balls: Array) -> void:
	machine_user[seat] = peer
	if peer == multiplayer.get_unique_id():
		_my_tries += 1
	_shows[seat] = {"balls": balls, "started": Time.get_ticks_msec(), "nodes": [], "shown": 0}

@rpc("authority", "call_local", "reliable")
func _free_machine(seat: int) -> void:
	machine_user[seat] = 0
	var run: Dictionary = _shows.get(seat, {})
	for node in run.get("nodes", []):
		if is_instance_valid(node):
			node.queue_free()
	_shows.erase(seat)

# --- The machines, on every screen ---------------------------------------------------------

func _show_balls() -> void:
	var now := Time.get_ticks_msec()
	for seat in _shows:
		var run: Dictionary = _shows[seat]
		var due := mini(int((now - run.started) / (ball_seconds * 1000.0)) + 1, run.balls.size())
		while run.shown < due:
			_drop_ball(seat, run, run.balls[run.shown])
			run.shown += 1

func _drop_ball(seat: int, run: Dictionary, ball: Dictionary) -> void:
	var ball_node: Node2D = BALL.instantiate()
	add_child(ball_node)
	run.nodes.append(ball_node)
	var top := table.seat_spot(seat)
	ball_node.global_position = top
	var tween := create_tween()
	var at := top
	var step_time := ball_seconds * 0.8 / (PachinkoRules.ROWS + 1)
	AudioManager.play_at(launch_sound, top)
	var row := 0
	for step in ball.path:
		at += Vector2(step * STEP_WIDTH, ROW_HEIGHT)
		tween.tween_property(ball_node, "global_position", at, step_time).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		if not pin_sounds.is_empty():
			tween.tween_callback(AudioManager.play_at.bind(pin_sounds[mini(row, pin_sounds.size() - 1)], at))
		row += 1
	tween.tween_property(ball_node, "global_position", at + Vector2(0, ROW_HEIGHT), step_time)
	tween.tween_callback(_show_landing.bind(seat, run, bool(ball.win)))
	tween.tween_property(ball_node, "modulate:a", 0.0, 0.3).set_delay(0.3)

func _show_landing(seat: int, run: Dictionary, win: bool) -> void:
	var label := FloatText.pop(self, "WIN!" if win else "miss", table.seat_spot(seat) + Vector2(0, -24),
			UiPalette.GOOD if win else UiPalette.TEXT_DIM, UiPalette.S if win else UiPalette.XS)
	run.nodes.append(label)
	AudioManager.play_at(win_sound if win else miss_sound, table.seat_spot(seat))

# --- The local player: walk up and play ----------------------------------------------------

func _local_prompt() -> void:
	var me := _player(multiplayer.get_unique_id()) if map else null
	var can_play := me != null and phase == Phase.OPEN and _my_tries < tries_per_player
	_focus_seat = -1
	for i in range(_seat_keys.size()):
		var near := can_play and machine_user[i] == 0 and me.global_position.distance_to(_seat_keys[i].global_position) <= reach
		if near:
			Interactables.enter(_seat_keys[i], me)
			if Interactables.focused(_seat_keys[i]):
				_focus_seat = i
		else:
			Interactables.leave(_seat_keys[i])
	_prompt.visible = _focus_seat >= 0
	if _focus_seat < 0:
		return
	_prompt.text = "[%s] Play  %d/%d" % [GameSettings.get_action_binding_text("interact"), _my_tries + 1, tries_per_player]
	_prompt.global_position = _seat_keys[_focus_seat].global_position + Vector2(-70, 34)
	if InputManager.is_interact_pressed():
		request_play.rpc_id(1, _focus_seat)

func _game_cleared() -> void:
	for seat in _shows.keys():
		_free_machine(seat)
	_forget_machines()
	if is_instance_valid(_prompt):
		_prompt.visible = false

func _exit_tree() -> void:
	super._exit_tree()
	_forget_machines()

## The machines may already be freed (the table goes first).
func _forget_machines() -> void:
	for i in range(_seat_keys.size()):
		var key: Variant = _seat_keys[i]
		if is_instance_valid(key):
			Interactables.leave(key)
	_seat_keys.clear()

# --- Strip under the clock -------------------------------------------------------------

func status_text() -> String:
	if phase == Phase.OPEN and machine_user.has(0):
		return ""
	return "machines busy" if phase == Phase.OPEN else super.status_text()
