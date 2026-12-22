@tool
extends Node2D
class_name RoomGameTable
## A room game's table. Goes in the game's gated room; removed after the game.
## Needs Seats (a Marker2D per seat, each with a Spot child). Optional: Host
## (the dealer NPC) and HostSpot.

func seats() -> Array[Node2D]:
	var out: Array[Node2D] = []
	for child in get_node("Seats").get_children():
		if child is Node2D:
			out.append(child)
	return out

func seat_spot(index: int) -> Vector2:
	var seat: Node2D = seats()[index]
	var spot := seat.get_node_or_null("Spot") as Node2D
	return spot.global_position if spot else seat.global_position.lerp(global_position, 0.5)

func host_spot() -> Vector2:
	var spot := get_node_or_null("HostSpot") as Node2D
	return spot.global_position if spot else global_position

## Or null.
func host() -> Node2D:
	return get_node_or_null("Host") as Node2D

func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not has_node("Seats") or get_node("Seats").get_child_count() == 0:
		warnings.append("Needs a Seats node with a Marker2D per seat (each with a Spot child).")
	if has_node("Host") != has_node("HostSpot"):
		warnings.append("A host needs both the Host and HostSpot nodes.")
	var room := get_parent()
	while room and not room is MapRoom:
		room = room.get_parent()
	if room == null or not room.gated:
		warnings.append("Put it in a semi-permanent room (a MapRoom with Gated on and the gate its event opens).")
	return warnings

func _validate_property(property: Dictionary) -> void:
	InspectorTidy.hide_builtin(property)
