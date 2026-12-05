extends Label
class_name FloatText
## Text that rises and fades over the map. Use pop().

const SCENE := "res://src/ui/library/float_text.tscn"

@export_range(0.0, 120.0, 1.0, "suffix:px") var rise: float = 20.0
@export_range(0.1, 5.0, 0.05, "suffix:s") var seconds: float = 0.9

## Font size 0 keeps the scene's.
static func pop(parent: Node, text_: String, at: Vector2, color: Color = Color.WHITE, font_size: int = 0) -> FloatText:
	var label: FloatText = load(SCENE).instantiate()
	label.text = text_
	label.add_theme_color_override("font_color", color)
	if font_size > 0:
		label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	label.global_position = at - label.size * 0.5
	return label

func _ready() -> void:
	var tween := create_tween().set_parallel()
	tween.tween_property(self, "position:y", -rise, seconds).as_relative()
	tween.tween_property(self, "modulate:a", 0.0, seconds * 0.6).set_delay(seconds * 0.4)
	tween.chain().tween_callback(queue_free)
