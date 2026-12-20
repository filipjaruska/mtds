extends Resource
class_name ColorUnlock
## One player color and the level that unlocks it (1 = there from the start).

@export var name: String = "White"
@export var color: Color = Color.WHITE
@export_range(1, 100) var level: int = 1
