extends Node2D
class_name SenseRing
## Sixth Sense ring. Moves the points of the Ring line in sense_ring.tscn.

const POINTS := 96

var player: Node2D
var ability: SixthSenseAbility

var _angles := PackedFloat32Array()

@onready var _ring: Line2D = $Ring

func _ready() -> void:
	for i in range(POINTS):
		_angles.append(TAU * i / POINTS)
	_update()

func _process(_delta: float) -> void:
	_update()

func _update() -> void:
	if not is_instance_valid(player) or ability == null:
		return
	var radii := PowerupRules.sense_radii(_angles, player.global_position, CardEffects.sensed_positions(player), ability)
	var points := PackedVector2Array()
	points.resize(POINTS)
	for i in range(POINTS):
		points[i] = Vector2.RIGHT.rotated(_angles[i]) * radii[i]
	_ring.points = points
