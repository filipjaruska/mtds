extends CharacterBody2D
class_name Decoy
## Decoy card's fake player. Copies its owner's look, runs where they aimed,
## pops on the first hit. The host moves it and decides hits.

## Opacity for its owner and their team.
const FRIENDLY_ALPHA := 0.5
## Turns along a wall when slowed below this share of its speed.
const STUCK_SPEED := 0.3

## The peer that played it.
var owner_id := 0
## Copies its owner's shots (harmless).
var mimic := false
var direction := Vector2.RIGHT
var speed := 200.0

var _source: Node2D
var _spawn_at := Vector2.ZERO
var _expires_at := 0
var _popped := false
var _view: WeaponView

@onready var _look: Node2D = $Look
@onready var _sprite: Sprite2D = $Look/Sprite
@onready var _hand: Node2D = $Look/Hand
@onready var _name: Label = $NameLabel
@onready var _bar: ProgressBar = $HealthBar

## Every peer, before it enters the tree.
func setup(source: Node2D, peer_id: int, at: Vector2, angle: float, run_speed: float, lifetime: float, copies_shots: bool) -> void:
	_source = source
	owner_id = peer_id
	_spawn_at = at
	direction = Vector2.RIGHT.rotated(angle)
	speed = run_speed
	mimic = copies_shots
	_expires_at = Time.get_ticks_msec() + int(lifetime * 1000.0)

func _ready() -> void:
	collision_layer = CombatServer.NPC_LAYER
	collision_mask = CombatServer.WALL_LAYER | CombatServer.WATER_LAYER
	add_to_group(CombatServer.SHOOTABLE)
	add_to_group(CardEffects.DECOYS)
	global_position = _spawn_at
	_look.rotation = direction.angle()
	if is_instance_valid(_source):
		_dress_as(_source)
	var me := multiplayer.get_unique_id()
	if me == owner_id or GameManager.are_teammates(me, owner_id):
		modulate.a = FRIENDLY_ALPHA
	# Smooth the visuals.
	VisualSmoother.attach(self, [_look, _name, _bar], null if multiplayer.is_server() else _look)

func _dress_as(source: Node2D) -> void:
	var player_sprite := source.get_node_or_null("PlayerSprite") as Sprite2D
	if player_sprite:
		_sprite.texture = player_sprite.texture
		_sprite.scale = player_sprite.scale
		_sprite.modulate = player_sprite.modulate
	if source.has_method("get_player_name"):
		_name.text = source.get_player_name()
	var bar := source.get_node_or_null("PlayerHealthBar") as ProgressBar
	if bar:
		_bar.max_value = bar.max_value
		_bar.value = bar.value
	var holder: WeaponHolder = source.get_weapon_holder() if source.has_method("get_weapon_holder") else null
	var held := LoadoutRules.active(holder.loadout) if holder else {}
	var def := WeaponDefs.get_def(held.def) if not held.is_empty() else null
	if def and def.view_scene:
		_view = def.view_scene.instantiate() as WeaponView
		_hand.add_child(_view)

func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server() or _popped:
		return
	if Time.get_ticks_msec() >= _expires_at:
		pop()
		return
	velocity = direction * speed
	move_and_slide()
	if is_on_wall() and get_real_velocity().length() < speed * STUCK_SPEED:
		var along := get_wall_normal().orthogonal()
		direction = along if along.dot(direction) >= 0.0 else -along
	_look.rotation = direction.angle()

# --- Shootable (CombatServer) -----------------------------------------------------

func is_hittable() -> bool:
	return not _popped

## Host only.
func take_hit(_amount: float, _shooter_id: int = 0) -> void:
	if multiplayer.is_server():
		pop()

## Host only.
func pop() -> void:
	if _popped or not multiplayer.is_server():
		return
	_popped = true
	_pop.rpc()

@rpc("authority", "call_local", "reliable")
func _pop() -> void:
	_popped = true
	collision_layer = 0
	ImpactFx.shatter(get_parent(), global_position, direction)
	AudioManager.play_at(AudioManager.BANK.decoy_pop, global_position)
	queue_free()

# --- Mimic --------------------------------------------------------------------------

## Host: a harmless copy of the owner's shot.
func copy_shot(def_id: StringName, offsets: PackedFloat32Array) -> void:
	var def := WeaponDefs.get_def(def_id)
	if not multiplayer.is_server() or _popped or not mimic or def == null or def.melee:
		return
	var origin := _view.muzzle_position() if _view else global_position
	var space := get_world_2d().direct_space_state
	var ends := PackedVector2Array()
	var impacts := PackedByteArray()
	for offset in offsets:
		var to := origin + Vector2.RIGHT.rotated(_look.rotation + offset) * def.max_range
		var query := PhysicsRayQueryParameters2D.create(origin, to, CombatServer.WALL_LAYER | CombatServer.SHIELD_LAYER)
		var hit := space.intersect_ray(query)
		ends.append(hit.position if not hit.is_empty() else to)
		var impact := BulletFx.Impact.NONE
		if not hit.is_empty():
			impact = BulletFx.Impact.SHIELD if hit.collider is RiotShield else BulletFx.Impact.WALL
		impacts.append(impact)
	_fake_fire.rpc(origin, ends, impacts, def_id)

@rpc("authority", "call_local", "unreliable")
func _fake_fire(origin: Vector2, ends: PackedVector2Array, impacts: PackedByteArray, def_id: StringName) -> void:
	var def := WeaponDefs.get_def(def_id)
	if def == null:
		return
	if _view:
		_view.play_fire()
	AudioManager.play_at(def.fire_sound, origin, AudioManager.FAR)
	for i in range(ends.size()):
		BulletFx.spawn(get_parent(), origin, ends[i], impacts[i] if i < impacts.size() else BulletFx.Impact.NONE, def.bullet_speed, def.bullet_scene)
