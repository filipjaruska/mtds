extends Area2D
class_name PeaceZone
## No-fighting area: no shooting or cards inside, and nobody inside takes damage.
## Needs a CollisionShape2D child.

const GROUP := &"peace_zone"

@export var active: bool = true

func _ready() -> void:
	add_to_group(GROUP)
	collision_layer = 0
	collision_mask = 1 # player bodies
	monitorable = false

static func covers(player: Node) -> bool:
	if not player is Node2D or not player.is_inside_tree():
		return false
	for zone in player.get_tree().get_nodes_in_group(GROUP):
		if zone.active and zone.overlaps_body(player):
			return true
	return false
