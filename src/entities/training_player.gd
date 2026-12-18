extends StaticBody2D
class_name TrainingPlayer
## Tutorial dummy that only shoots players standing still, to show the haze.
## Single player only (its aim isn't synced).

## WeaponDef id.
@export var weapon: StringName = &"pistol"
## Time between shots.
@export_range(0.5, 10.0, 0.1, "suffix:s") var fire_seconds: float = 2.5
## Only shoots players with at least this much haze.
@export_range(0.0, 1.0, 0.05) var still_haze: float = 0.5

@onready var _look: Node2D = $Look
@onready var _gun: WeaponView = $Look/Hand/Pistol
var _next_shot := 0

func _ready() -> void:
	collision_layer = CombatServer.WALL_LAYER
	collision_mask = 0

func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		return
	var def := WeaponDefs.get_def(weapon)
	var target := _nearest_seen(def.max_range if def else 0.0)
	if target == null:
		return
	var aim := (target.global_position - global_position).angle()
	_look.rotation = aim
	var haze = target.get_node_or_null("Haze")
	var now := Time.get_ticks_msec()
	if haze == null or haze.strength < still_haze or now < _next_shot:
		return
	_next_shot = now + int(fire_seconds * 1000.0)
	var combat := _combat()
	if combat:
		combat.npc_fire(_gun.muzzle_position(), PackedFloat32Array([aim]), weapon, [get_rid()], global_position)
		_gun.play_fire()

func _nearest_seen(reach: float) -> Node2D:
	var space := get_world_2d().direct_space_state
	var best: Node2D = null
	var best_distance := reach
	for player in get_tree().get_nodes_in_group("Player"):
		var health = player.get_node_or_null("HealthComponent")
		if health == null or not health.in_play():
			continue
		var distance := global_position.distance_to(player.global_position)
		if distance > best_distance:
			continue
		var query := PhysicsRayQueryParameters2D.create(global_position, player.global_position, CombatServer.WALL_LAYER, [get_rid()])
		if space.intersect_ray(query).is_empty():
			best = player
			best_distance = distance
	return best

func _combat() -> CombatServer:
	var node: Node = self
	while node and not node is GameMap:
		node = node.get_parent()
	return node.get_node_or_null("Combat") as CombatServer if node else null
