@tool
extends Node2D
class_name BossLair
## Where a boss sleeps until his event starts. A child named Lid slides off
## when he wakes.

## Must match the BossEvent's lair name.
@export var boss: StringName = &""
## Area he's held in, relative to the lair. Empty = the whole room.
@export var held_rect: Rect2 = Rect2():
	set(value):
		held_rect = value
		queue_redraw()
## Where he steps out, relative to the lair.
@export var wake_offset: Vector2 = Vector2(0, 90):
	set(value):
		wake_offset = value
		queue_redraw()

var opened := false

func wake_position() -> Vector2:
	return to_global(wake_offset)

func open() -> void:
	if opened:
		return
	opened = true
	var lid := get_node_or_null("Lid") as Node2D
	if lid:
		var tween := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(lid, "position", lid.position + Vector2(56, 10), 0.8)
		tween.tween_property(lid, "rotation", 0.35, 0.8)

func _draw() -> void:
	if Engine.is_editor_hint():
		draw_circle(wake_offset, 10.0, Color(1.0, 0.75, 0.2, 0.8), false, 3.0)
		if held_rect.has_area():
			draw_rect(held_rect, Color(1.0, 0.75, 0.2, 0.8), false, 3.0)

func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if boss == &"":
		warnings.append("Set Boss: the name the boss's event looks for (BossEvent > Lair).")
	var room := get_parent()
	while room and not room is MapRoom:
		room = room.get_parent()
	if room == null:
		warnings.append("Put it in a room (MapRoom): that room is his lair.")
	return warnings

func _validate_property(property: Dictionary) -> void:
	InspectorTidy.hide_builtin(property)
