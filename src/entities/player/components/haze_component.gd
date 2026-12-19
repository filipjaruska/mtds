extends Node2D
class_name HazeComponent
## Heat haze that slows bullets near a player. Grows as the player slows down,
## strongest crouched and still. Moving fast or shooting breaks it; a broken
## haze stays behind and fades. The owner computes and syncs `strength`.

const RULES: GameRules = preload("res://src/game_rules.tres")
## A drop this big in one frame, while moving, leaves the haze behind.
const LEAVE_DROP := 0.15

## 0..1, synced from the owner.
var strength := 0.0
## Owner only (MovementRules.haze_momentum).
var momentum := 0.0
var left_strength := 0.0
var left_center := Vector2.ZERO
var _left_from := 0.0
var _left_started := 0
var _last_pos := Vector2.INF
var _last_strength := 0.0

@onready var _ring: Sprite2D = $Ring
@onready var _player: CharacterBody2D = get_parent()
@onready var _health: HealthComponent = get_parent().get_node("HealthComponent")
@onready var _controller: PlayerController = get_parent().get_node("PlayerController")

func _ready() -> void:
	EventManager.weapon_fired.connect(_on_weapon_fired)

func _exit_tree() -> void:
	if EventManager.weapon_fired.is_connected(_on_weapon_fired):
		EventManager.weapon_fired.disconnect(_on_weapon_fired)

func _is_owner() -> bool:
	var sync := _player.get_node_or_null("MultiplayerSynchronizer")
	return sync == null or sync.get_multiplayer_authority() == multiplayer.get_unique_id()

func _on_weapon_fired(shooter: Node, _ammo: int, _mag: int) -> void:
	if shooter == _player and _is_owner():
		momentum = maxf(momentum, RULES.dash_speed)
		strength = 0.0

## In _process like the movement: in physics, two frames of walking below 60 FPS look like a dash.
func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	var pos := _player.global_position
	var in_play := _health != null and _health.in_play() and _player.is_inside_tree()
	if not in_play:
		momentum = RULES.walk_speed
		strength = 0.0
		left_strength = 0.0
		_left_from = 0.0
	elif _is_owner():
		var speed := 0.0 if _last_pos == Vector2.INF or delta <= 0.0 else pos.distance_to(_last_pos) / delta
		momentum = MovementRules.haze_momentum(momentum, speed, delta, RULES.haze_ebb_seconds)
		var crouched := _controller.get_current_state() == PlayerController.PlayerState.CROUCHING
		strength = MovementRules.haze_strength(momentum, RULES.walk_speed, RULES.haze_fast_speed,
			crouched, RULES.haze_standing, RULES.haze_walking)
	# Broke away fast: leave it behind.
	if in_play and _last_pos != Vector2.INF and _last_strength - strength > LEAVE_DROP \
			and pos.distance_to(_last_pos) > 0.5 and _last_strength > left_strength:
		_left_from = _last_strength
		_left_started = now
		left_center = _last_pos
	if _left_from > 0.0:
		left_strength = MovementRules.haze_fade(_left_from, (now - _left_started) / 1000.0, RULES.haze_fade_seconds)
		if left_strength <= 0.0:
			_left_from = 0.0
	_last_pos = pos if in_play else Vector2.INF
	_last_strength = strength
	_draw_ring()

## Shows the stronger of the two. Hidden in calm zones.
func _draw_ring() -> void:
	var shown := maxf(strength, left_strength)
	_ring.visible = shown > 0.01 and _ring.texture != null and not PeaceZone.covers(_player)
	if not _ring.visible:
		return
	_ring.global_position = _player.global_position if strength >= left_strength else left_center
	var size := maxf(_ring.texture.get_width(), 1.0)
	_ring.scale = Vector2.ONE * (RULES.haze_radius * 2.0 / size)
	_ring.set_instance_shader_parameter(&"strength", shown)

## [{center, strength, owner}], left-behind ones included. `except`: skip this player.
static func hazes_in(tree: SceneTree, except: Node = null) -> Array:
	var out: Array = []
	for player in tree.get_nodes_in_group("Player"):
		if player == except:
			continue
		var haze := player.get_node_or_null("Haze") as HazeComponent
		if haze == null:
			continue
		if haze.strength > 0.0:
			out.append({"center": player.global_position, "strength": haze.strength, "owner": player})
		if haze.left_strength > 0.0:
			out.append({"center": haze.left_center, "strength": haze.left_strength, "owner": player})
	return out
