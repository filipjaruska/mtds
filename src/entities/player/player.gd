extends CharacterBody2D
class_name Player
## Player root. Tuning lives in game_rules.tres.

@onready var player_controller: Node2D = $PlayerController
@onready var camera_component: Node2D = $CameraComponent
@onready var name_label: Label = $PlayerNameLabel

var player_name: String = "Player":
	set(value):
		player_name = value
		if name_label:
			name_label.text = value

## Where it has been lately, on the match clock (drawn by VisualSmoother, rewound by Rewind).
var motion := NetMotion.new()
## Match time of the synced position and aim. Synced after them, so they are
## already set when it arrives.
var net_stamp := 0.0:
	set(value):
		net_stamp = value
		_record_motion()

func _ready() -> void:
	name_label.text = player_name

## Owner, every frame after moving: stamps where it is now.
func stamp_motion() -> void:
	net_stamp = NetClock.now()

func _record_motion() -> void:
	var before := motion.latest_time()
	if not motion.add(net_stamp, global_position, player_controller.rotation if player_controller else 0.0):
		return
	if not is_multiplayer_authority() and before > -INF:
		NetClock.note_update(net_stamp, net_stamp - before)

func get_weapon_holder() -> WeaponHolder:
	if player_controller:
		return player_controller.weapon_holder
	return null

func get_camera_component():
	return camera_component

func get_player_controller():
	return player_controller

func get_health_component():
	return get_node_or_null("HealthComponent")

func set_player_name(player_name_value: String):
	player_name = player_name_value

func get_player_name() -> String:
	return player_name

func set_player_color(color: Color) -> void:
	var tint := color
	tint.a = 1.0
	var sprite := get_node_or_null("PlayerSprite") as Sprite2D
	if sprite:
		sprite.modulate = tint

func get_player_color() -> Color:
	var sprite := get_node_or_null("PlayerSprite") as Sprite2D
	if sprite:
		return sprite.modulate
	return Color.WHITE
