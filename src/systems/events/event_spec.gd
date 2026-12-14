@tool
extends Resource
class_name EventSpec
## An event a map can have (the map root's Events list): which scene, when, and
## how it shows under the clock. Alternative = another event that sometimes
## comes instead.

enum Size {
	## Uses its own timing (When).
	SMALL,
	## Once per match, around a third or two thirds in.
	BIG,
}

## Only templates have notes. Hidden when empty.
@export_multiline var template_notes: String = ""
## The event's scene (root extends GameEvent).
@export var scene: PackedScene
@export var size: Size = Size.SMALL:
	set(value):
		size = value
		notify_property_list_changed()
## Name shown under the clock.
@export var display_name: String = ""
@export var icon: Texture2D
@export_group("When")
## First one starts somewhere between these two times.
@export_range(0.0, 1800.0, 1.0, "suffix:s") var first_after_min: float = 60.0
@export_range(0.0, 1800.0, 1.0, "suffix:s") var first_after_max: float = 120.0
## Time between them, counted from when the last one started.
@export_range(1.0, 1800.0, 1.0, "suffix:s") var every_min: float = 120.0
@export_range(1.0, 1800.0, 1.0, "suffix:s") var every_max: float = 180.0
## Chance it happens when its time comes.
@export_range(0.0, 1.0, 0.05) var chance: float = 1.0
## How many may run at once.
@export_range(1, 8) var max_active: int = 1
## Per match. 0 = no limit.
@export_range(0, 50) var max_runs: int = 0
@export_group("Alternative")
## Sometimes comes instead of this event, using this spec's timing.
@export var alternative: EventSpec
## Chance per turn that the alternative comes instead.
@export_range(0.0, 1.0, 0.05) var alternative_chance: float = 0.5
@export_group("Strip")
## Length of the bar under the clock. 0 = show the event's status text instead.
@export_range(0.0, 600.0, 1.0, "suffix:s") var lasts_seconds: float = 0.0

# big events are timed by the match, so their timing fields are hidden
func _validate_property(property: Dictionary) -> void:
	if property.name == "template_notes" and template_notes.is_empty():
		property.usage = PROPERTY_USAGE_NO_EDITOR
	if size == Size.BIG and property.name in ["first_after_min", "first_after_max", "every_min", "every_max", "max_active", "max_runs"]:
		property.usage = PROPERTY_USAGE_NO_EDITOR
