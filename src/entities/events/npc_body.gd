extends CharacterBody2D
class_name NpcBody
## An event NPC's body (physics layer 5 "npcs"). The parent event decides
## is_hittable() and on_hit().

func _ready() -> void:
	add_to_group(CombatServer.SHOOTABLE)
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING

func is_hittable() -> bool:
	var event := get_parent()
	return visible and event != null and event.has_method("is_hittable") and event.is_hittable()

## Host only.
func take_hit(amount: float, shooter_id: int = 0) -> void:
	if is_hittable():
		get_parent().on_hit(amount, shooter_id)
