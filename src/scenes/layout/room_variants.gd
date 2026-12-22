@tool
extends Node2D
class_name RoomVariants
## Alternative interiors: each child is one variant, one is kept per match.
## Change only what's inside the room, never its outline or doorways.

func pick(seed_value: int) -> int:
	var count := get_child_count()
	if count == 0:
		return -1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d|%s" % [seed_value, _path_in_map()])
	return rng.randi_range(0, count - 1)

func keep(index: int) -> void:
	var children := get_children()
	for i in range(children.size()):
		if i != index:
			remove_child(children[i])
			children[i].queue_free()
		else:
			children[i].visible = true

func _path_in_map() -> String:
	var path := String(name)
	var node := get_parent()
	while node and not node is GameMap:
		path = String(node.name) + "/" + path
		node = node.get_parent()
	return path

func _get_configuration_warnings() -> PackedStringArray:
	if get_child_count() < 2:
		return ["Add at least two variants (children); one is kept each match."]
	return []

func _validate_property(property: Dictionary) -> void:
	InspectorTidy.hide_builtin(property)
