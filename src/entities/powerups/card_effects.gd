extends Node
class_name CardEffects
## The behaviour of card abilities that are more than stat modifiers.
## Runs on every peer and, like WeaponHolder, derives its state from the
## player's active powerups (PowerupManager.active_changed), so nothing has to be
## undone when a card ends.
##
##   riot_shield      every peer shows the shield; the host owns its HP
##   shoulder_charge  the dashing owner reports a body hit; the host validates,
##                    damages and knocks the target back
##   kill_reload      host side: notify_kill() refills the killer's magazines
## Burst Fire, Dual Wield and Piercing Rounds live in WeaponHolder / CombatServer.

## How close (px) a charge target may be when the host checks the hit.
const CHARGE_RANGE := 110.0
## Each target can be charged once per dash.
const CHARGE_REPEAT_MSEC := 400

@onready var player: Node2D = get_parent()
@onready var powerup_manager: PowerupManager = player.get_node_or_null("PowerupManager")
@onready var controller: Node2D = player.get_node_or_null("PlayerController")

## Each decoy has `owner_id`.
const DECOYS := &"decoy"
const SENSE_RING_SCENE := preload("res://src/entities/powerups/sense_ring.tscn")
## Not preloaded: decoy.gd uses an autoload, which would break tests that mention CardEffects.
const DECOY_SCENE_PATH := "res://src/entities/powerups/decoy.tscn"

var _shield: RiotShield = null
var _sense_ring: SenseRing = null
var _decoys_made := 0 # host, for unique names
var _shield_key := -1 # expires_at of the shield's activation
var _charge_hits := {} # host: target id -> msec of the last charge hit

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

# --- Shoulder Charge -------------------------------------------------------------

## Owner: is a charge active? (checked while dashing)
func can_charge() -> bool:
	return powerup_manager != null and not PowerupRules.entry_with_ability(powerup_manager.active, &"shoulder_charge").is_empty()

## Owner -> host: "my dash ran into this player".
@rpc("any_peer", "call_local", "reliable")
func request_charge_hit(target_id: int) -> void:
	if not multiplayer.is_server():
		return
	var attacker_id := multiplayer.get_remote_sender_id()
	if attacker_id != player.get_multiplayer_authority():
		return
	var entry := PowerupRules.entry_with_ability(powerup_manager.active, &"shoulder_charge")
	var target := player.get_parent().get_node_or_null(str(target_id)) as Node2D
	if entry.is_empty() or target == null or target == player or GameManager.are_teammates(attacker_id, target_id):
		return
	var target_health: HealthComponent = target.get_health_component()
	var my_health: HealthComponent = player.get_health_component()
	if target_health == null or target_health.is_dead or my_health.is_dead:
		return
	if PeaceZone.covers(player) or PeaceZone.covers(target):
		return
	if target.global_position.distance_to(player.global_position) > CHARGE_RANGE:
		return
	var now := Time.get_ticks_msec()
	if now - int(_charge_hits.get(target_id, -CHARGE_REPEAT_MSEC)) < CHARGE_REPEAT_MSEC:
		return
	_charge_hits[target_id] = now
	var params := PowerupRules.charge_params(PowerupDefs.get_def(entry.def), entry.stacks)
	var direction := (target.global_position - player.global_position).normalized()
	target_health.apply_damage(params.damage, 0.0, attacker_id)
	target.get_player_controller().apply_knockback.rpc_id(target_id, direction * params.knockback)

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
