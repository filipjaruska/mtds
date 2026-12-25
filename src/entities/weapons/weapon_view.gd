extends Node2D
class_name WeaponView
## A weapon's visuals only. WeaponHolder tells it what to play; stats are in WeaponDef.

const MUZZLE_FLASH_SCENE := preload("res://src/entities/weapons/muzzle_flash.tscn")
const SLASH_TRAIL_SCENE := preload("res://src/entities/weapons/fx/slash_trail.tscn")
const CASING_SCENE := preload("res://src/entities/weapons/fx/casing.tscn")

@export var muzzle: Marker2D
@export var sprite: Sprite2D
@export var animation_player: AnimationPlayer
@export var shooting_animation: String = "Shooting"
@export var idle_animation: String = "Idle"
## The shooting frames already have a muzzle flash drawn in: no particles on top.
@export var flash_in_art: bool = false
@export_group("Melee swing")
## Melee swing arc (0 = gun).
@export var swing_degrees: float = 0.0
## Radius of the slash trail around the player.
@export var slash_radius: float = 70.0
@export_group("Shell casing")
## Shell casing size, (0, 0) = none (or drawn into the frames).
@export var casing_size: Vector2 = Vector2(5, 2)
@export var casing_color: Color = Color(0.85, 0.66, 0.25)
## Local position the casing ejects from.
@export var casing_port: Vector2 = Vector2(4, 0)

func _ready() -> void:
	_play_idle()

func play_fire() -> void:
	if swing_degrees > 0.0:
		_swing()
		return
	if animation_player and not shooting_animation.is_empty():
		animation_player.stop()
		animation_player.play(shooting_animation)
	if muzzle and not flash_in_art:
		# Position before adding, particles start emitting on enter. top_level = global coords.
		var flash: Node2D = MUZZLE_FLASH_SCENE.instantiate()
		flash.position = muzzle.global_position
		flash.rotation = global_rotation
		add_child(flash)
	_eject_casing()

func _swing() -> void:
	var half := deg_to_rad(swing_degrees) * 0.5
	var tween := create_tween()
	tween.tween_property(self, "rotation", -half, 0.04)
	tween.tween_property(self, "rotation", half, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "rotation", 0.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_slash_trail(half)

func _slash_trail(half: float) -> void:
	var holder := get_parent() as Node2D
	var center: Vector2 = holder.get_parent().global_position if holder and holder.get_parent() is Node2D else global_position
	var aim := holder.global_rotation if holder else global_rotation
	# Look is in fx/slash_trail.tscn.
	var trail: Line2D = SLASH_TRAIL_SCENE.instantiate()
	trail.top_level = true
	var points := PackedVector2Array()
	for i in range(13):
		var a := aim - half + 2.0 * half * i / 12.0
		points.append(center + Vector2.RIGHT.rotated(a) * slash_radius)
	trail.points = points
	add_child(trail)
	var tween := trail.create_tween().set_parallel()
	tween.tween_property(trail, "modulate:a", 0.0, 0.22).set_delay(0.06)
	tween.tween_property(trail, "width", 3.0, 0.28)
	tween.chain().tween_callback(trail.queue_free)

func _eject_casing() -> void:
	if casing_size == Vector2.ZERO:
		return
	var casing: Node2D = CASING_SCENE.instantiate()
	casing.scale = casing_size
	casing.modulate = casing_color
	casing.top_level = true
	casing.position = to_global(casing_port)
	casing.rotation = global_rotation
	add_child(casing)
	var aim := Vector2.RIGHT.rotated(global_rotation)
	var throw := (aim.orthogonal() * -1.0 * randf_range(28.0, 42.0)) + aim * randf_range(-14.0, -4.0)
	var tween := casing.create_tween().set_parallel()
	tween.tween_property(casing, "position", casing.position + throw, 0.45).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_property(casing, "rotation", casing.rotation + randf_range(6.0, 11.0) * (1 if randf() < 0.5 else -1), 0.45).set_ease(Tween.EASE_OUT)
	tween.chain().tween_interval(1.5)
	tween.chain().tween_property(casing, "modulate:a", 0.0, 0.5)
	tween.chain().tween_callback(casing.queue_free)

func muzzle_position() -> Vector2:
	return muzzle.global_position if muzzle else global_position

## Used to center dual-wielded guns.
func sprite_offset() -> Vector2:
	return sprite.position if sprite else Vector2.ZERO

func _play_idle() -> void:
	if animation_player and not idle_animation.is_empty():
		animation_player.play(idle_animation)

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == shooting_animation:
		_play_idle()
