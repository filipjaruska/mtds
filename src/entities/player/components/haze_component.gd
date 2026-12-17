extends Node2D
class_name HazeComponent
## Every player has a heat haze around them (everyone's Superhot): bullets
## crossing it slow down, more the deeper they get (MovementRules.haze_factor).
## How strong it is comes from the player's momentum: none at walking speed or
## faster, growing as they slow down; strongest crouched and still. Moving or
## shooting lifts the momentum at once (the haze is gone), slowing down lets
## it ebb (the haze comes back), so a dash costs more of it than a step.
## Breaking away fast, the haze stays where the player was and fades out
## (haze_fade_seconds). A player's own bullets never slow in it.
## The owner works it out and syncs `strength` (player.tscn); every peer places
## it and its left-behind part from the synced position. Its look (Ring) is a
## placeholder in player.tscn.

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

## Shooting breaks your haze: as if you had just walked.
func _on_weapon_fired(shooter: Node, _ammo: int, _mag: int) -> void:
	if shooter == _player and _is_owner():
		momentum = maxf(momentum, RULES.walk_speed)
		strength = 0.0

func _physics_process(delta: float) -> void:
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
		strength = MovementRules.haze_strength(momentum, RULES.walk_speed, crouched, RULES.haze_standing)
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

## Placeholder look: one ring, on the stronger of the two.
func _draw_ring() -> void:
	var shown := maxf(strength, left_strength)
	_ring.visible = shown > 0.01 and _ring.texture != null
	if not _ring.visible:
		return
	_ring.global_position = _player.global_position if strength >= left_strength else left_center
	var size := maxf(_ring.texture.get_width(), 1.0)
	_ring.scale = Vector2.ONE * (RULES.haze_radius * 2.0 / size)
	_ring.modulate.a = 0.07 * shown # barely there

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
