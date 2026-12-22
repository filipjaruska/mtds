extends RefCounted
class_name InspectorTidy
## Hides Godot's built-in inspector sections (Visibility, Process...) on our editor nodes,
## so they only show their own settings. Values are still saved.
## Call hide_builtin() from a @tool script's _validate_property.
## Add the project setting editor/show_godot_sections = true to see them again.

const SETTING := "editor/show_godot_sections"

## Sections hidden whole.
const SECTIONS: Array[String] = ["CanvasItem", "Visibility", "Ordering", "Texture", "Material",
	"Process", "Thread Group", "Physics Interpolation", "Auto Translate", "Marker2D"]
const PROPERTIES: Array[String] = [
	"visible", "modulate", "self_modulate", "show_behind_parent", "top_level", "clip_children", "oversampling_with_scale",
	"light_mask", "visibility_layer", "z_index", "z_as_relative", "y_sort_enabled",
	"texture_filter", "texture_repeat", "material", "use_parent_material",
	"process_mode", "process_priority", "process_physics_priority", "process_thread_group",
	"process_thread_group_order", "process_thread_messages", "physics_interpolation_mode",
	"auto_translate_mode", "gizmo_extents"]

static func hide_builtin(property: Dictionary) -> void:
	if ProjectSettings.get_setting(SETTING, false):
		return
	var name: String = property.name
	var section: int = PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP
	if property.usage & section:
		if name in SECTIONS:
			property.usage = PROPERTY_USAGE_NONE
	elif name in PROPERTIES:
		property.usage &= ~PROPERTY_USAGE_EDITOR

static func shown(object: Object, property_name: String) -> bool:
	for property in object.get_property_list():
		if property.name == property_name:
			return property.usage & PROPERTY_USAGE_EDITOR != 0
	return false
