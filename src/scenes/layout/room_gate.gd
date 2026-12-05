extends StaticBody2D
class_name RoomGate
## Barrier in a gated room's doorway. Made for one 64x64 tile; the layout
## stretches it to fit the doorway.

const TILE := 64.0

## `rect` is in the room's own coordinates.
static func create(rect: Rect2) -> RoomGate:
	var gate: RoomGate = load("res://src/scenes/layout/room_gate.tscn").instantiate()
	gate.position = rect.get_center()
	var stretch := rect.size / TILE
	var shape: CollisionShape2D = gate.get_node("Shape")
	shape.shape = shape.shape.duplicate()
	shape.shape.size = rect.size
	gate.get_node("Occluder").scale = stretch
	gate.get_node("Look").scale = stretch
	gate.set_open(false)
	return gate

func set_open(open: bool) -> void:
	collision_layer = 0 if open else CombatServer.WALL_LAYER | CombatServer.SIGHT_LAYER
	visible = not open

func is_open() -> bool:
	return collision_layer == 0
