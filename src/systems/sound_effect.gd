@tool
extends AudioStreamRandomizer
class_name SoundEffect
## A sound: one or more takes, picked at random, and a volume.
## Press play on it in the inspector to tune it.
## New sound: duplicate src/assets/sounds/_template.tres.

## Only templates have notes. Hidden when empty.
@export_multiline var template_notes: String = ""
## Volume change in dB (0 = as recorded).
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var volume_db: float = 0.0

func _validate_property(property: Dictionary) -> void:
	if property.name == "template_notes" and template_notes.is_empty():
		property.usage = PROPERTY_USAGE_NO_EDITOR # saved, not shown
