extends Node2D
## Leaky roof: drips on this spot now and then.

@export_range(16.0, 400.0, 4.0, "suffix:px") var drop_height: float = 160.0
## A drop falls after a wait between these two.
@export_range(0.2, 10.0, 0.1, "suffix:s") var min_seconds: float = 0.6
@export_range(0.2, 10.0, 0.1, "suffix:s") var max_seconds: float = 2.2
## Only heard close by.
@export var drop_sound: AudioStream

@onready var _drop: Sprite2D = $Drop
@onready var _ripple: Sprite2D = $Ripple

func _ready() -> void:
	_drop.visible = false
	_ripple.visible = false
	_next()

func _next() -> void:
	get_tree().create_timer(randf_range(min_seconds, max_seconds), false).timeout.connect(_fall)

func _fall() -> void:
	if not is_inside_tree():
		return
	_drop.visible = true
	_drop.position = Vector2(0, -drop_height)
	var tween := create_tween()
	tween.tween_property(_drop, "position:y", 0.0, sqrt(drop_height / 1000.0)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_splash)

func _splash() -> void:
	AudioManager.play_at(drop_sound, global_position, 600.0)
	_drop.visible = false
	_ripple.visible = true
	_ripple.scale = Vector2(0.2, 0.2)
	_ripple.modulate.a = 1.0
	var tween := create_tween().set_parallel()
	tween.tween_property(_ripple, "scale", Vector2(1.2, 1.2), 0.7)
	tween.tween_property(_ripple, "modulate:a", 0.0, 0.7)
	_next()
