extends Node2D
class_name BulletFx
## The visible bullet, cosmetic only (CombatServer decides hits). Slows in
## hazes the same way the host does (MovementRules.slow_at). One drawn hitting
## a player shows the hit only when the host says it landed (HitConfirms).

enum Impact { NONE, WALL, PLAYER, SHIELD }

const SCENE_PATH := "res://src/entities/weapons/fx/bullet.tscn"
const DEFAULT_SPEED := 2600.0 # px/s
const RULES: GameRules = preload("res://src/game_rules.tres")
## Distance used to find the shooter from the muzzle.
const SHOOTER_REACH := 90.0
## Trail length.
@export var trail_length := 70.0

var _from: Vector2
var _to: Vector2
var _dir: Vector2
var _distance := 0.0
var _travelled := 0.0
var _impact := Impact.NONE
var _speed := DEFAULT_SPEED
var _arrived := false
var _slowed := false
var _shooter: Node = null
## HitConfirms key, "" = shows its impact as drawn (NPC shots).
var _confirm_key := ""
var _confirms: HitConfirms

@onready var _trail: Line2D = $Trail
@onready var _slug: Node2D = $Slug

## `look`: WeaponDef.bullet_scene, or null for the default. `confirms` + `confirm_key`:
## a player hit waits for the host's word there.
static func spawn(parent: Node, from: Vector2, to: Vector2, impact: int, speed: float = DEFAULT_SPEED, look: PackedScene = null,
		confirms: HitConfirms = null, confirm_key: String = "") -> BulletFx:
	var fx: BulletFx = (look if look else load(SCENE_PATH)).instantiate()
	fx._speed = maxf(speed, 1.0)
	fx.top_level = true
	fx._from = from
	fx._to = to
	fx._impact = impact as Impact
	if confirms and confirm_key != "" and impact == Impact.PLAYER:
		fx._confirms = confirms
		fx._confirm_key = confirm_key
		confirms.expect(confirm_key, NetClock.now())
	parent.add_child(fx)
	return fx

func _ready() -> void:
	_distance = _from.distance_to(_to)
	_dir = (_to - _from).normalized() if _distance > 0.0 else Vector2.RIGHT
	_slug.rotation = _dir.angle()
	_shooter = _player_near(_from, SHOOTER_REACH)
	_update(0.0)

func _process(delta: float) -> void:
	if _arrived:
		return
	_update(delta)

func _update(delta: float) -> void:
	var drag := 1.0
	if is_inside_tree():
		var hazes := HazeComponent.hazes_in(get_tree(), _shooter if is_instance_valid(_shooter) else null)
		if not hazes.is_empty():
			drag = MovementRules.slow_at(_from + _dir * _travelled, hazes, RULES.haze_radius, CombatServer.HITBOX_RADIUS, RULES.haze_slowest)
			_slowed = _slowed or drag < 0.97
	_travelled = minf(_travelled + _speed * drag * delta, _distance)
	var head := _from + _dir * _travelled
	var tail := _from + _dir * maxf(_travelled - trail_length, 0.0)
	_slug.position = head
	_trail.points = PackedVector2Array([tail, head])
	if _travelled >= _distance:
		_arrive()

func _arrive() -> void:
	_arrived = true
	if _confirms:
		# The host's word decides; without it yet, CombatServer shows the hit when it comes.
		var said: Variant = _confirms.arrived(_confirm_key, _to, _dir, NetClock.now())
		_impact = Impact.PLAYER if said == true else Impact.NONE
	elif _impact == Impact.PLAYER and _slowed and not _player_at(_to):
		_impact = Impact.NONE # dodged
	_slug.visible = _impact == Impact.NONE
	ImpactFx.play(get_parent(), _to, _dir, _impact)
	var tween := create_tween().set_parallel()
	tween.tween_method(func(t: float) -> void:
		_trail.points = PackedVector2Array([_trail.points[0].lerp(_to, t), _to]), 0.0, 1.0, 0.08)
	tween.tween_property(self, "modulate:a", 0.0, 0.12)
	tween.chain().tween_callback(queue_free)

func _player_at(point: Vector2) -> bool:
	return _player_near(point, CombatServer.HITBOX_RADIUS * 2.0) != null

func _player_near(point: Vector2, reach: float) -> Node:
	var best: Node = null
	for player in get_tree().get_nodes_in_group("Player"):
		var d: float = player.global_position.distance_to(point)
		if player.visible and d <= reach:
			best = player
			reach = d
	return best
