extends CharacterBody2D
class_name NpcBody
## An event NPC's body (physics layer 5 "npcs"). The parent event decides
## is_hittable() and on_hit().

func _ready() -> void:
	add_to_group(CombatServer.SHOOTABLE)
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	# Smooth the visuals between physics ticks / network updates.
	VisualSmoother.attach(self, VisualSmoother.drawn_children(self), _synced_turn())

## Node whose synced rotation gets smoothed on clients.
func _synced_turn() -> Node2D:
	var sync := get_parent().get_node_or_null("Sync") as MultiplayerSynchronizer
	if sync == null or sync.replication_config == null or multiplayer.is_server():
		return null
	for path in sync.replication_config.get_properties():
		if path.get_concatenated_subnames() == "rotation":
			return sync.get_node(sync.root_path).get_node_or_null(NodePath(path.get_concatenated_names())) as Node2D
	return null

func is_hittable() -> bool:
	var event := get_parent()
	return visible and event != null and event.has_method("is_hittable") and event.is_hittable()

## Host only.
func take_hit(amount: float, shooter_id: int = 0) -> void:
	if is_hittable():
		get_parent().on_hit(amount, shooter_id)
