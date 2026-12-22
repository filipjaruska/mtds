@tool
extends Node
class_name MusicStem
## One layer of a map's music. Put it under a MapMusic node, drag in the .ogg
## and set its volume per mood.

## All stems of a map should be the same length. They always loop.
@export var stream: AudioStream:
	set(value):
		stream = value
		_changed(true)

@export_group("Volume in each mood")
## Match start or dead. 0 = silent, 1 = as recorded.
@export_range(0.0, 1.0, 0.05) var spawn: float = 0.0:
	set(value):
		spawn = value
		_changed()
## Walking around.
@export_range(0.0, 1.0, 0.05) var normal: float = 0.0:
	set(value):
		normal = value
		_changed()
## Just hit someone or got hit.
@export_range(0.0, 1.0, 0.05) var fight: float = 0.0:
	set(value):
		fight = value
		_changed()
## Kill streak.
@export_range(0.0, 1.0, 0.05) var streak: float = 0.0:
	set(value):
		streak = value
		_changed()
## Last minute of the match.
@export_range(0.0, 1.0, 0.05) var final_minute: float = 0.0:
	set(value):
		final_minute = value
		_changed()
## The results screen.
@export_range(0.0, 1.0, 0.05) var results: float = 0.0:
	set(value):
		results = value
		_changed()

@export_group("Comes in late (bars after the others)")
@export_range(0, 16) var spawn_late: int = 0:
	set(value):
		spawn_late = value
		_changed()
@export_range(0, 16) var normal_late: int = 0:
	set(value):
		normal_late = value
		_changed()
@export_range(0, 16) var fight_late: int = 0:
	set(value):
		fight_late = value
		_changed()
@export_range(0, 16) var streak_late: int = 0:
	set(value):
		streak_late = value
		_changed()
@export_range(0, 16) var final_minute_late: int = 0:
	set(value):
		final_minute_late = value
		_changed()
@export_range(0, 16) var results_late: int = 0:
	set(value):
		results_late = value
		_changed()

func level(mood: StringName) -> float:
	return float(get(String(mood)))

func late(mood: StringName) -> int:
	return int(get(String(mood) + "_late"))

func _changed(new_recording: bool = false) -> void:
	var music := get_parent() as MapMusic
	if music:
		music.stem_changed(new_recording)
	update_configuration_warnings()

func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if stream == null:
		warnings.append("Drag a recording (.ogg) into Stream.")
	if not get_parent() is MapMusic:
		warnings.append("Put it under a MapMusic node.")
	return warnings

func _validate_property(property: Dictionary) -> void:
	InspectorTidy.hide_builtin(property)
