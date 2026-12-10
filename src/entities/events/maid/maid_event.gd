extends GameEvent
class_name MaidEvent
## The maid: a small event that sometimes comes in Shady Fella's turn (his
## EventSpec's Alternative). She turns up out of the way, opens a portal to her
## pocket dimension and walks round it, inviting players in.
##   - Shoot her: she runs off and the portal closes.
##   - Walk into the portal: you are pulled into her pocket dimension (the
##     first player only). You vanish from the match (HealthComponent.pocket)
##     and fight her on your screen (PocketOverlay): click as fast as you can
##     to fill the meter while she pulls it back (MaidRules).
##       win:  thrown back out of the portal with `cards_won` cards;
##       lose: every card is gone and you are sent to a spawn point.
##     Then she leaves.
##   - Nobody comes in `stay_seconds`: she leaves.
## The scene (maid.tscn) needs: Body (NpcBody) with Look and Name, Portal with
## Look and Area (Area2D, players' layer), and a MultiplayerSynchronizer on
## Body:position. The host runs her; everything but her position is synced by
## the RPCs below.

const State := MaidRules.State
const OVERLAY := preload("res://src/entities/events/maid/pocket_overlay.tscn")
## Delay before the fighter reappears, so the old position isn't seen.
const UNPOCKET_DELAY_MSEC := 250
const SEND_MSEC := 100

@export var npc_name: String = "Maid"
@export_group("Numbers")
## Players walk at about 200.
@export_range(20.0, 400.0, 5.0, "suffix:px/s") var speed: float = 110.0
## How far from the portal she walks round it.
@export_range(40.0, 300.0, 5.0, "suffix:px") var orbit_radius: float = 90.0
## How long she stays when nobody shoots her or steps in.
@export_range(10.0, 600.0, 5.0, "suffix:s") var stay_seconds: float = 60.0
## How long she runs (or walks off) before she is gone.
@export_range(0.5, 15.0, 0.5, "suffix:s") var flee_seconds: float = 3.0
## How often she calls out while waiting.
@export_range(2.0, 60.0, 1.0, "suffix:s") var call_every_seconds: float = 10.0
@export_group("Fight")
## With these numbers: about 10 clicks a second wins in 3 s, 8 a second in 5 s,
## 7 or fewer and she wins (tests/test_maid_rules.gd checks this).
## How long the fight may last; time up and she wins.
@export_range(2.0, 30.0, 0.5, "suffix:s") var fight_seconds: float = 8.0
## Seconds before she starts pulling.
@export_range(0.0, 3.0, 0.1, "suffix:s") var grace_seconds: float = 0.4
## The meter starts half full.
@export_range(0.01, 0.3, 0.005) var push_per_click: float = 0.035
## Her starting pull,
@export_range(0.0, 2.0, 0.01, "suffix:/s") var pull_per_second: float = 0.18
## plus this much per second.
@export_range(0.0, 1.0, 0.005, "suffix:/s²") var pull_ramp: float = 0.005
## Click cap per second (anti-autoclicker).
@export_range(5.0, 40.0, 1.0) var max_clicks_per_second: float = 15.0
## Cards the winner gets.
@export_range(1, 6) var cards_won: int = 2
## How far from the portal the winner lands.
@export_range(40.0, 300.0, 5.0, "suffix:px") var throw_distance: float = 110.0
@export_group("Lines")
@export var lines_hello: Array[String] = ["Welcome home, master~", "Come play with me, master~", "Just one little game?"]
@export var lines_hit: Array[String] = ["Kyaa! How rude!", "Master is so mean!", "I'm telling!"]
@export var lines_bye: Array[String] = ["Bye-bye, master~", "Come home soon~"]
@export var line_pulled: String = "Gotcha~"
@export var line_fight: String = "Stay with me forever, master~"
@export var line_won: String = "Master is too strong~"
@export var line_lost: String = "Your cards are mine now~"
@export_group("Sounds")
@export var appear_sound: AudioStream
## Running off or walking away.
@export var leave_sound: AudioStream
@export var portal_sound: AudioStream
## Only the fighter hears it.
@export var click_sound: AudioStream
@export var win_sound: AudioStream
@export var lose_sound: AudioStream
@export_group("")

## Every peer. fighter 0 = nobody.
var state: State = State.CIRCLING
var fighter := 0

@onready var body: CharacterBody2D = $Body
@onready var portal: Node2D = $Portal
@onready var _portal_look: Node2D = $Portal/Look
@onready var _portal_area: Area2D = $Portal/Area
@onready var _portal_hint: Label = $Portal/Hint
@onready var _look_scale: Vector2 = _portal_look.scale
@onready var _name: Label = $Body/Name

# Host only.
var _walker: NpcWalker
var _angle := 0.0
var _leave_at := 0
var _next_call_at := 0
var _flee_from := Vector2.ZERO
var _flee_until := 0
var _meter := MaidRules.START
var _fight_started := 0
var _accepted := 0
var _pending := 0
var _next_meter_at := 0
var _unpocket_peer := 0
var _unpocket_at := 0

var _overlay: PocketOverlay
var _unsent := 0
var _next_send_at := 0

var _bubble: ChatBubbleView

func _ready() -> void:
	_walker = NpcWalker.new(body, map, rng)
	_name.text = npc_name
	_bubble = ChatBubbleView.create(14, 200.0, ChatBubbleView.Align.CENTER, true)
	var anchor := Node2D.new()
	anchor.position = Vector2(0, -34)
	body.add_child(anchor)
	anchor.add_child(_bubble)
	_portal_look.scale = Vector2.ZERO
	_portal_hint.visible = false
	create_tween().set_loops().tween_property(_portal_look, "rotation", TAU, 3.0).as_relative()
	super._ready()

# --- Host: running her ----------------------------------------------------------

func begin() -> void:
	var at := NpcWalker.spot_away_from_players(map, rng)
	_angle = rng.randf() * TAU
	var now := Time.get_ticks_msec()
	_leave_at = now + int(stay_seconds * 1000.0)
	_next_call_at = now + int(call_every_seconds * 1000.0)
	_appear.rpc(at, MaidRules.orbit_point(at, orbit_radius, _angle), _pick(lines_hello))

## Host: only while circling.
func is_hittable() -> bool:
	return state == State.CIRCLING

## Host: a shot or a blade hit her. She runs, the portal closes.
func on_hit(_amount: float, shooter_id: int) -> void:
	if not multiplayer.is_server() or state != State.CIRCLING:
		return
	var shooter := _player(shooter_id)
	_flee_from = shooter.global_position if shooter else body.position
	_flee_until = Time.get_ticks_msec() + int(flee_seconds * 1000.0)
	_walker.stop()
	_set_state.rpc(State.FLEEING, 0, _pick(lines_hit))

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or map == null:
		return
	var now := Time.get_ticks_msec()
	if _unpocket_peer != 0 and now >= _unpocket_at:
		_unpocket()
	match state:
		State.CIRCLING:
			if now >= _leave_at:
				_leave(_pick(lines_bye))
				return
			if now >= _next_call_at:
				_next_call_at = now + int(call_every_seconds * 1000.0)
				_say_all.rpc(_pick(lines_hello))
			_circle(delta)
			_check_portal()
		State.FIGHT:
			_fight(now, delta)
		State.FLEEING, State.LEAVING:
			if now >= _flee_until and _unpocket_peer == 0:
				finish()
				return
			_walker.flee(_flee_from, delta, speed * (1.8 if state == State.FLEEING else 1.0))

func _circle(delta: float) -> void:
	_angle = wrapf(_angle + speed / orbit_radius * delta, 0.0, TAU)
	var target := MaidRules.orbit_point(portal.position, orbit_radius, _angle)
	body.velocity = ((target - body.position) / delta).limit_length(speed * 2.0)
	body.move_and_slide()

func _check_portal() -> void:
	for other in _portal_area.get_overlapping_bodies():
		if not other.is_in_group("Player"):
			continue
		var health: HealthComponent = other.get_health_component()
		if MaidRules.can_enter(state, fighter, health != null and health.in_play(), PeaceZone.covers(other)):
			_start_fight(other.get_multiplayer_authority())
			return

func _start_fight(peer: int) -> void:
	var player := _player(peer)
	_meter = MaidRules.START
	_fight_started = Time.get_ticks_msec()
	_accepted = 0
	_pending = 0
	_next_meter_at = 0
	_walker.stop()
	player.get_health_component().pocket.rpc(true)
	_set_state.rpc(State.FIGHT, peer, line_pulled)
	_open_fight.rpc_id(peer)

## Host only.
func _fight(now: int, delta: float) -> void:
	var player := _player(fighter)
	if player == null:
		_leave("") # fighter disconnected
		return
	var elapsed := (now - _fight_started) / 1000.0
	_meter = MaidRules.fight_step(_meter, _pending, elapsed, delta, push_per_click, grace_seconds, pull_per_second, pull_ramp)
	_pending = 0
	var result := MaidRules.fight_result(_meter, elapsed, fight_seconds)
	if result != MaidRules.GOING:
		_settle(player, result == MaidRules.WIN)
		return
	if now >= _next_meter_at:
		_next_meter_at = now + SEND_MSEC
		_fight_meter.rpc_id(fighter, _meter, elapsed)

## Fighter -> host.
@rpc("any_peer", "call_local", "reliable")
func request_clicks(count: int) -> void:
	if not multiplayer.is_server() or state != State.FIGHT or multiplayer.get_remote_sender_id() != fighter:
		return
	var elapsed := (Time.get_ticks_msec() - _fight_started) / 1000.0
	var counted := MaidRules.allowed_clicks(count, _accepted, elapsed, max_clicks_per_second)
	_accepted += counted
	_pending += counted

## Host only.
func _settle(player: Node2D, win: bool) -> void:
	var peer := fighter
	var hand = player.get_node("PowerupManager")
	var out: Vector2
	if win:
		for i in range(cards_won):
			hand.grant_card.rpc_id(peer, PowerupDefs.random_id())
		out = _landing_spot()
	else:
		hand.take_all_cards.rpc_id(peer)
		out = map.random_spawn_position(peer)
	player.get_player_controller().teleport.rpc_id(peer, out)
	_close_fight.rpc_id(peer, win)
	_unpocket_peer = peer
	_unpocket_at = Time.get_ticks_msec() + UNPOCKET_DELAY_MSEC
	body.position = portal.position
	_fight_over.rpc(win)
	_leave(line_won if win else line_lost)

## Next to the portal, not inside a wall.
func _landing_spot() -> Vector2:
	var space := body.get_world_2d().direct_space_state
	var from := portal.global_position
	var first := rng.randf() * TAU
	for i in range(8):
		var to := from + Vector2.RIGHT.rotated(first + i * TAU / 8.0) * throw_distance
		var query := PhysicsRayQueryParameters2D.create(from, to, CombatServer.WALL_LAYER | CombatServer.WATER_LAYER)
		if space.intersect_ray(query).is_empty():
			return to
	return from

func _unpocket() -> void:
	var player := _player(_unpocket_peer)
	_unpocket_peer = 0
	if player:
		player.get_health_component().pocket.rpc(false)

func _leave(line: String) -> void:
	_flee_from = portal.position
	_flee_until = Time.get_ticks_msec() + int(flee_seconds * 1000.0)
	_walker.stop()
	_set_state.rpc(State.LEAVING, fighter, line)

func _player(peer: int) -> Node2D:
	return map.get_node_or_null(str(peer)) as Node2D if peer > 0 else null

func _pick(lines: Array[String]) -> String:
	return lines[rng.randi_range(0, lines.size() - 1)] if not lines.is_empty() else ""

## Event removed mid-fight: put the fighter back.
func _exit_tree() -> void:
	_close_overlay()
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server() or map == null or map.is_queued_for_deletion():
		return
	var peer := fighter if state == State.FIGHT else _unpocket_peer
	var player := _player(peer)
	if player and player.is_inside_tree():
		player.get_health_component().pocket.rpc(false)

# --- Host -> everyone -----------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _appear(at: Vector2, start: Vector2, line: String) -> void:
	portal.position = at
	body.position = start
	_say(line)
	AudioManager.play_at(appear_sound, at)
	_portal_hint.visible = true
	create_tween().tween_property(_portal_look, "scale", _look_scale, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	body.modulate.a = 0.0
	create_tween().tween_property(body, "modulate:a", 1.0, 0.4)

@rpc("authority", "call_local", "reliable")
func _set_state(new_state: State, who: int, line: String) -> void:
	var was := state
	state = new_state
	fighter = who
	_say(line)
	match state:
		State.FIGHT:
			AudioManager.play_at(portal_sound, portal.global_position)
			_portal_hint.visible = false
			body.collision_layer = 0
			create_tween().tween_property(body, "modulate:a", 0.0, 0.2)
		State.FLEEING, State.LEAVING:
			if was == State.FIGHT:
				body.position = portal.position # out of the portal again
				body.modulate.a = 1.0
			body.collision_layer = CombatServer.NPC_LAYER
			AudioManager.play_at(leave_sound, body.global_position)
			create_tween().tween_property(body, "modulate:a", 0.0, flee_seconds).set_ease(Tween.EASE_IN)
			_portal_hint.visible = false
			create_tween().tween_property(_portal_look, "scale", Vector2.ZERO, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)

@rpc("authority", "call_local", "reliable")
func _fight_over(win: bool) -> void:
	if multiplayer.get_unique_id() != fighter:
		AudioManager.play_at(win_sound if win else lose_sound, portal.global_position)

@rpc("authority", "call_local", "reliable")
func _say_all(line: String) -> void:
	_say(line)

func _say(line: String) -> void:
	if line != "" and is_instance_valid(_bubble):
		_bubble.push(line)

# --- Host -> the fighter ----------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func _open_fight() -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	_close_overlay()
	_overlay = OVERLAY.instantiate()
	_overlay.event = self
	_overlay.clicked.connect(_on_clicked)
	add_child(_overlay)
	_unsent = 0
	_next_send_at = 0

@rpc("any_peer", "call_local", "unreliable_ordered")
func _fight_meter(meter: float, elapsed: float) -> void:
	if multiplayer.get_remote_sender_id() == 1 and is_instance_valid(_overlay):
		_overlay.host_update(meter, elapsed)

@rpc("any_peer", "call_local", "reliable")
func _close_fight(win: bool) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	_unsent = 0
	AudioManager.play_flat(win_sound if win else lose_sound)
	if is_instance_valid(_overlay):
		_overlay.show_result(win, cards_won)
		_overlay = null # frees itself

func _close_overlay() -> void:
	if is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null

# --- The fighter: clicks go to the host in small batches ----------------------------------

func _on_clicked() -> void:
	_unsent += 1
	AudioManager.play_flat(click_sound, &"UI")

func _process(_delta: float) -> void:
	if _unsent <= 0 or not is_instance_valid(_overlay):
		return
	var now := Time.get_ticks_msec()
	if now >= _next_send_at:
		_next_send_at = now + SEND_MSEC
		request_clicks.rpc_id(1, _unsent)
		_unsent = 0

# --- Strip under the clock ----------------------------------------------------------------

func status_text() -> String:
	match state:
		State.FIGHT:
			return "pocket dimension"
		State.FLEEING:
			return "running off"
		State.LEAVING:
			return "leaving"
	return ""

func time_left() -> float:
	match state:
		State.CIRCLING:
			return maxf((started_msec + stay_seconds * 1000.0 - Time.get_ticks_msec()) / 1000.0, 0.0)
		State.FIGHT:
			return -1.0
	return 0.0
