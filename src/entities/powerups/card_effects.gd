extends Node
class_name CardEffects
## The behaviour of card abilities that are more than stat modifiers.
## Runs on every peer and, like WeaponHolder, derives its state from the
## player's active powerups (PowerupManager.active_changed), so nothing has to be
## undone when a card ends.
##
##   riot_shield      every peer shows the shield; the host owns its HP
##   kill_reload      host side: notify_kill() refills the killer's magazines
## Burst Fire, Dual Wield and Piercing Rounds live in WeaponHolder / CombatServer.

@onready var player: Node2D = get_parent()
@onready var powerup_manager: PowerupManager = player.get_node_or_null("PowerupManager")
@onready var controller: Node2D = player.get_node_or_null("PlayerController")

## Swapped players pass through each other this long.
const SWAP_GHOST_SECONDS := 0.6
## Each decoy has `owner_id`.
const DECOYS := &"decoy"
const SENSE_RING_SCENE := preload("res://src/entities/powerups/sense_ring.tscn")
## Not preloaded: decoy.gd uses an autoload, which would break tests that mention CardEffects.
const DECOY_SCENE_PATH := "res://src/entities/powerups/decoy.tscn"

var _shield: RiotShield = null
var _sense_ring: SenseRing = null
var _decoys_made := 0 # host, for unique names
var _shield_key := -1 # expires_at of the shield's activation

func _ready() -> void:
	if powerup_manager:
		powerup_manager.active_changed.connect(_on_powerups_changed)
		powerup_manager.card_played.connect(_on_card_played)

func _on_powerups_changed(active: Array) -> void:
	_update_shield(active)
	_update_sense_ring(active)

## The host decides from its own view of the player.
func _on_card_played(def_id: StringName, stacks: int) -> void:
	var def := PowerupDefs.get_def(def_id)
	if def == null or not multiplayer.is_server():
		return
	var health: HealthComponent = player.get_health_component()
	if health == null or health.is_dead:
		return
	match def.ability_kind():
		&"decoy":
			_host_spawn_decoys(def.ability as DecoyAbility, stacks)
		&"switcheroo":
			_host_swap(def, stacks)

# --- Switcheroo ------------------------------------------------------------------

## Living enemies outside calm zones, and every decoy.
func swap_candidates() -> Array:
	var out: Array = []
	var me := player.get_multiplayer_authority()
	for other in get_tree().get_nodes_in_group("Player"):
		if other == player or GameManager.are_teammates(me, other.get_multiplayer_authority()):
			continue
		var health = other.get_node_or_null("HealthComponent")
		if health and not health.is_dead and not PeaceZone.covers(other):
			out.append(other)
	for decoy in get_tree().get_nodes_in_group(DECOYS):
		if decoy.is_hittable():
			out.append(decoy)
	return out

## Or null. Checked by the owner before playing and again by the host.
func find_swap_target(def: PowerupDef, stacks: int) -> Node2D:
	var a := def.ability as SwitcherooAbility
	var candidates := swap_candidates()
	var positions := candidates.map(func(c: Node2D) -> Vector2: return c.global_position)
	var index := PowerupRules.swap_target(player.global_position, controller.global_rotation, positions,
		PowerupRules.per_stack(a.reach, stacks), PowerupRules.per_stack(a.cone_degrees, stacks))
	return candidates[index] if index >= 0 else null

func _host_swap(def: PowerupDef, stacks: int) -> void:
	var target := find_swap_target(def, stacks)
	if target == null:
		return
	var a := def.ability as SwitcherooAbility
	var from := player.global_position
	var to := target.global_position
	controller.teleport.rpc_id(player.get_multiplayer_authority(), to)
	var dazed := false
	var target_id := 0
	if target.is_in_group(DECOYS):
		target.pop()
	else:
		target_id = target.get_multiplayer_authority()
		var target_controller = target.get_player_controller()
		target_controller.teleport.rpc_id(target_id, from)
		if stacks >= a.daze_from_stacks:
			target_controller.daze.rpc_id(target_id, a.daze_seconds, a.daze_speed)
			dazed = true
	_show_swap.rpc(from, to, target_id, dazed)

## Host -> everyone. target_id 0 = a decoy.
@rpc("any_peer", "call_local", "reliable")
func _show_swap(from: Vector2, to: Vector2, target_id: int, dazed: bool) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	# Until both positions sync, the two would shove each other apart.
	var target := player.get_parent().get_node_or_null(str(target_id)) as PhysicsBody2D if target_id > 0 else null
	if target:
		player.add_collision_exception_with(target)
		get_tree().create_timer(SWAP_GHOST_SECONDS).timeout.connect(func() -> void:
			if is_instance_valid(player) and is_instance_valid(target):
				player.remove_collision_exception_with(target))
	for at in [from, to]:
		ImpactFx.play(player.get_parent(), at, Vector2.UP, BulletFx.Impact.SHIELD)
		AudioManager.play_at(AudioManager.BANK.swap, at)
	if dazed:
		FloatText.pop(player.get_parent(), "Dazed!", from + Vector2(0, -60), UiPalette.WARN, 18)

# --- Decoy -----------------------------------------------------------------------

func _host_spawn_decoys(a: DecoyAbility, stacks: int) -> void:
	var speed := a.speed if a.speed > 0.0 else PlayerController.RULES.walk_speed
	var mimic := stacks >= a.mimic_from_stacks
	for angle in PowerupRules.decoy_directions(controller.global_rotation, stacks, a.fan_degrees):
		_decoys_made += 1
		var node_name := "Decoy_%d_%d" % [player.get_multiplayer_authority(), _decoys_made]
		_spawn_decoy.rpc(node_name, player.global_position, angle, speed, a.lifetime, mimic)

## Host -> everyone.
@rpc("any_peer", "call_local", "reliable")
func _spawn_decoy(node_name: String, at: Vector2, angle: float, speed: float, lifetime: float, mimic: bool) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	var decoy: Node2D = load(DECOY_SCENE_PATH).instantiate()
	decoy.name = node_name
	decoy.setup(player, player.get_multiplayer_authority(), at, angle, speed, lifetime, mimic)
	player.get_parent().add_child(decoy)
	decoy.add_collision_exception_with(player) # starts inside its owner

static func decoys_of(tree: SceneTree, owner_id: int) -> Array:
	return tree.get_nodes_in_group(DECOYS).filter(func(d): return d.owner_id == owner_id and d.is_hittable())

# --- Sixth Sense -----------------------------------------------------------------

## Living enemy players and enemy decoys.
static func sensed_positions(viewer: Node2D) -> Array:
	var out: Array = []
	var me := viewer.get_multiplayer_authority()
	for other in viewer.get_tree().get_nodes_in_group("Player"):
		if other == viewer or GameManager.are_teammates(me, other.get_multiplayer_authority()):
			continue
		var health = other.get_node_or_null("HealthComponent")
		if health and not health.is_dead:
			out.append(other.global_position)
	for decoy in viewer.get_tree().get_nodes_in_group(DECOYS):
		var owner_id: int = decoy.owner_id
		if owner_id != me and not GameManager.are_teammates(me, owner_id):
			out.append(decoy.global_position)
	return out

## Only the card's owner sees the ring.
func _update_sense_ring(active: Array) -> void:
	var entry := PowerupRules.entry_with_ability(active, &"sixth_sense")
	if entry.is_empty() or not player.is_multiplayer_authority():
		if is_instance_valid(_sense_ring):
			_sense_ring.queue_free()
		_sense_ring = null
		return
	if is_instance_valid(_sense_ring):
		return
	_sense_ring = SENSE_RING_SCENE.instantiate()
	_sense_ring.player = player
	_sense_ring.ability = PowerupDefs.get_def(entry.def).ability
	player.add_child(_sense_ring)

# --- Riot Shield ---------------------------------------------------------------

func get_shield() -> RiotShield:
	return _shield if is_instance_valid(_shield) else null

## A shattered shield stays gone until the card is played again.
func _update_shield(active: Array) -> void:
	var entry := PowerupRules.entry_with_ability(active, &"riot_shield")
	if entry.is_empty():
		_remove_shield()
		_shield_key = -1
		return
	if entry.expires_at == _shield_key:
		return
	_remove_shield()
	_shield_key = entry.expires_at
	var def := PowerupDefs.get_def(entry.def)
	var params := PowerupRules.shield_params(def, entry.stacks)
	_shield = RiotShield.create(params.width, params.distance, params.hp, def.rarity_color)
	controller.add_child(_shield)

func _remove_shield() -> void:
	if is_instance_valid(_shield):
		# Free the name so a new shield can use it this frame.
		_shield.name = "RiotShieldOld"
		_shield.queue_free()
	_shield = null

# --- Kill Reload -----------------------------------------------------------------

## Host: this player just killed someone.
func notify_kill() -> void:
	if not multiplayer.is_server() or powerup_manager == null:
		return
	if PowerupRules.entry_with_ability(powerup_manager.active, &"kill_reload").is_empty():
		return
	var holder: WeaponHolder = player.get_weapon_holder()
	if holder:
		holder.refill_magazines.rpc_id(player.get_multiplayer_authority())
