extends Node2D
class_name HazeComponent
## Standing still builds a heat haze around the player (everyone's Superhot):
## bullets crossing it slow down, more the deeper they get
## (MovementRules.haze_factor). A player who stood still can see a shot coming
## and slide off its line: the host then counts it as a miss (CombatServer).
## Every peer works it out the same way from the player's synced position;
## turning, aiming and shooting don't break stillness, moving does.
## Its look (Ring) is a placeholder in player.tscn.

const RULES: GameRules = preload("res://src/game_rules.tres")
## Moving less than this (px) still counts as standing still (sync jitter).
const STILL_EPSILON := 4.0

## 0 (none) .. 1 (full).
var strength := 0.0
var _anchor := Vector2.INF
var _still_since := 0

@onready var _ring: Sprite2D = $Ring
@onready var _health: HealthComponent = get_parent().get_node("HealthComponent")

func _physics_process(_delta: float) -> void:
	var player := get_parent() as Node2D
	var now := Time.get_ticks_msec()
	if _health == null or not _health.in_play() or not player.is_inside_tree():
		_anchor = Vector2.INF
		strength = 0.0
	else:
		if _anchor == Vector2.INF or player.global_position.distance_to(_anchor) > STILL_EPSILON:
			_anchor = player.global_position
			_still_since = now
		strength = MovementRules.haze_strength((now - _still_since) / 1000.0, RULES.haze_after_seconds, RULES.haze_build_seconds)
	_ring.visible = strength > 0.0
	if _ring.visible and _ring.texture:
		var size := maxf(_ring.texture.get_width(), 1.0)
		_ring.scale = Vector2.ONE * (RULES.haze_radius * 2.0 / size)
		_ring.modulate.a = 0.07 * strength # placeholder: barely there

## Every haze in the game now: [{center: Vector2, strength: float}].
static func hazes_in(tree: SceneTree) -> Array:
	var out: Array = []
	for player in tree.get_nodes_in_group("Player"):
		var haze := player.get_node_or_null("Haze") as HazeComponent
		if haze and haze.strength > 0.0:
			out.append({"center": player.global_position, "strength": haze.strength})
	return out
