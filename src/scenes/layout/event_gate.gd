extends StaticBody2D
class_name EventGate
## A door inside a room, shut until an event opens it (GameMap.set_gate_open).
## Needs a CollisionShape2D; its sprites hide when open.

## Name events use to open it.
@export var gate: StringName = &""

func _ready() -> void:
	collision_mask = 0
	set_open(false)

func set_open(open: bool) -> void:
	collision_layer = 0 if open else CombatServer.WALL_LAYER
	for child in get_children():
		if child is CanvasItem:
			child.visible = not open

func is_open() -> bool:
	return collision_layer == 0
