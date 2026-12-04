extends StaticBody2D
class_name EventGate
## A door inside a room, shut until an event opens it (GameMap.set_gate_open).
## Needs a CollisionShape2D; its sprites hide when open.
## Closed it also blocks sight: a shadow is cast from each rectangle shape.

## Name events use to open it.
@export var gate: StringName = &""

func _ready() -> void:
	collision_mask = 0
	for child in get_children():
		if child is CollisionShape2D and child.shape is RectangleShape2D:
			var half: Vector2 = child.shape.size * 0.5
			var occluder := LightOccluder2D.new()
			occluder.occluder = OccluderPolygon2D.new()
			occluder.occluder.polygon = PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])
			occluder.transform = child.transform
			add_child(occluder)
	set_open(false)

func set_open(open: bool) -> void:
	collision_layer = 0 if open else CombatServer.WALL_LAYER | CombatServer.SIGHT_LAYER
	for child in get_children():
		if child is CanvasItem:
			child.visible = not open

func is_open() -> bool:
	return collision_layer == 0
